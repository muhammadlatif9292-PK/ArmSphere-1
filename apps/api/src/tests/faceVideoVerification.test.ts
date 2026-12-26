import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { v4 as uuidv4 } from "uuid";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { generateAccessToken } from "@armsphere/cryptography";
import {
  IdentityReviewDecision,
  IdentityVerificationStatus,
  PhoneVerificationStatus,
  UserRole,
} from "@armsphere/types";
import env from "../config/env.js";
import {
  IdentityVerificationService,
  resetIdentityRateLimitersForTest,
} from "../services/identityVerification.js";
import {
  StorageService,
  testStorageTracker,
} from "../services/storage.js";

function authHeader(userId: string, role: UserRole = UserRole.ATHLETE) {
  const token = generateAccessToken(
    userId,
    `${userId}@armsphere.pk`,
    role,
    env.JWT_ACCESS_SECRET
  );
  return `Bearer ${token}`;
}

describe("Face Video Verification Pivot (Default FACE_VIDEO_ONLY Mode)", () => {
  const athleteId = uuidv4();
  const otherAthleteId = uuidv4();
  const sysAdminId = uuidv4();
  const directorId = uuidv4();
  const athleteProfileId = uuidv4();
  const eventId = uuidv4();

  beforeEach(() => {
    delete process.env.VERIFICATION_REQUIRE_PHONE_OTP;
    delete process.env.VERIFICATION_REQUIRE_CNIC;
    delete process.env.FACE_VIDEO_VERIFICATION_ENABLED;
    resetIdentityRateLimitersForTest();
    testStorageTracker.reset();

    testDbStore.users = [
      {
        id: athleteId,
        email: "tariq@armsphere.pk",
        username: "tariq_grip",
        fullName: "Tariq Mahmood",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: PhoneVerificationStatus.UNVERIFIED,
      },
      {
        id: otherAthleteId,
        email: "other@armsphere.pk",
        username: "other_puller",
        fullName: "Other Puller",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: PhoneVerificationStatus.UNVERIFIED,
      },
      {
        id: directorId,
        email: "director@armsphere.pk",
        username: "punjab_director",
        fullName: "Punjab Director",
        role: UserRole.PROVINCIAL_DIRECTOR,
        province: "Punjab",
        regionalCoverage: "Punjab",
        isActive: true,
      },
      {
        id: sysAdminId,
        email: "sysadmin@armsphere.pk",
        username: "sys_admin",
        fullName: "System Administrator",
        role: UserRole.SYSTEM_ADMIN,
        isActive: true,
      },
    ];

    testDbStore.athleteProfiles = [
      {
        id: athleteProfileId,
        userId: athleteId,
        displayName: "Iron Grip Tariq",
        province: "Punjab",
        city: "Lahore",
        gender: "MALE",
        weightClass: "80kg",
        dateOfBirth: new Date("1997-04-12T00:00:00Z"),
        isSearchable: true,
        isDeleted: false,
      },
    ];

    const now = new Date();
    testDbStore.events = [
      {
        id: eventId,
        name: "Lahore Open Championship",
        organizerId: sysAdminId,
        status: "REGISTRATION_OPEN",
        registrationStart: new Date(now.getTime() - 86400000),
        registrationEnd: new Date(now.getTime() + 10 * 86400000),
        startDate: new Date(now.getTime() + 14 * 86400000),
        endDate: new Date(now.getTime() + 15 * 86400000),
        capacity: 64,
        province: "Punjab",
        city: "Lahore",
        isDeleted: false,
      },
    ];
  });

  it("reports FACE_VIDEO_ONLY mode by default with phone OTP and CNIC disabled", async () => {
    const res = await request(app)
      .get("/api/v1/verification/status")
      .set("Authorization", authHeader(athleteId));

    expect(res.status).toBe(200);
    expect(res.body.data.verificationMode).toBe("FACE_VIDEO_ONLY");
    expect(res.body.data.phoneVerificationRequired).toBe(false);
    expect(res.body.data.cnicRequired).toBe(false);
    expect(res.body.data.faceVideoVerificationEnabled).toBe(true);
    expect(res.body.data.officialEventEligible).toBe(false);
  });

  it("builds ASCII-safe human-readable video keys without shell-injection characters", () => {
    const built = StorageService.buildReadableFaceVideoKey({
      athleteName: "Ali's $(rm -rf) Hamza!!",
      userId: athleteId,
      documentId: "12345678-aaaa-4bbb-8ccc-1234567890ab",
      mimeType: "video/mp4",
      now: new Date("2026-12-26T08:30:45Z"),
    });

    expect(built.fileKey).toContain("private/verification/face-video/");
    expect(built.filename).toMatch(/^[a-zA-Z0-9_-]+\.mp4$/);
    expect(built.filename).not.toContain("'");
    expect(built.filename).not.toContain("$");
    expect(built.filename).not.toContain(" ");
    expect(built.filename).toContain("20261226T083045Z");
    expect(built.filename).toContain("12345678");
  });

  it("blocks cross-account upload keys and missing privacy consent", async () => {
    const slotRes = await request(app)
      .post("/api/v1/verification/face-video/upload-slot")
      .set("Authorization", authHeader(athleteId))
      .send({ mimeType: "video/mp4", sizeBytes: 1_500_000 });
    expect(slotRes.status).toBe(200);
    const { documentId, fileKey } = slotRes.body.data;

    // Missing consent
    const noConsent = await request(app)
      .post("/api/v1/verification/face-video/submit")
      .set("Authorization", authHeader(athleteId))
      .send({
        documentId,
        fileKey,
        mimeType: "video/mp4",
        sizeBytes: 1_500_000,
        privacyConsentAccepted: false,
      });
    expect(noConsent.status).toBe(400);

    // Other athlete tries to steal athleteId's fileKey
    const hijack = await request(app)
      .post("/api/v1/verification/face-video/submit")
      .set("Authorization", authHeader(otherAthleteId))
      .send({
        documentId,
        fileKey,
        mimeType: "video/mp4",
        sizeBytes: 1_500_000,
        privacyConsentAccepted: true,
      });
    expect(hijack.status).toBe(400);
    expect(hijack.body.code).toBe("INVALID_FACE_VIDEO_KEY");
  });

  it("completes end-to-end flow: upload slot -> submit -> approve (retains video!) -> export ZIP script -> confirmed purge (keeps VERIFIED badge!) -> override RBAC", async () => {
    // 1. Unverified athlete blocked from official events & referee certification WITHOUT demanding phone OTP
    const preReg = await request(app)
      .post("/api/v1/tournaments/registrations")
      .set("Authorization", authHeader(athleteId))
      .send({
        eventId,
        athleteId: athleteProfileId,
        division: "SENIOR",
        weightClass: "80kg",
        arm: "RIGHT",
      });
    expect(preReg.status).toBe(403);
    expect(preReg.body.code).toBe("IDENTITY_VERIFICATION_REQUIRED");

    const preRef = await IdentityVerificationService.checkRefereeCertificationEligibility(athleteId);
    expect(preRef.eligible).toBe(false);
    expect(preRef.specificCode).toBe("IDENTITY_VERIFICATION_REQUIRED");

    // 2. Request presigned upload slot + submit face video
    const slotRes = await request(app)
      .post("/api/v1/verification/face-video/upload-slot")
      .set("Authorization", authHeader(athleteId))
      .send({ mimeType: "video/mp4", sizeBytes: 2_048_000 });
    expect(slotRes.status).toBe(200);
    const slot = slotRes.body.data;
    expect(slot.uploadUrl).toBeTruthy();

    const submitRes = await request(app)
      .post("/api/v1/verification/face-video/submit")
      .set("Authorization", authHeader(athleteId))
      .send({
        documentId: slot.documentId,
        fileKey: slot.fileKey,
        mimeType: "video/mp4",
        sizeBytes: 2_048_000,
        sha256Hash: "a".repeat(64),
        privacyConsentAccepted: true,
      });
    expect(submitRes.status).toBe(201);
    const submissionId = submitRes.body.data.submissionId;

    // 3. Admin approves -> MUST NOT auto-purge FACE_VIDEO before backup
    const approveRes = await request(app)
      .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({ decision: IdentityReviewDecision.APPROVE });
    expect(approveRes.status).toBe(200);
    expect(approveRes.body.data.identityVerificationStatus).toBe(IdentityVerificationStatus.VERIFIED);
    expect(testStorageTracker.deletedObjects.length).toBe(0);

    // 4. Verified athlete is now eligible for official tournament & referee certification even with UNVERIFIED phone!
    const postReg = await request(app)
      .post("/api/v1/tournaments/registrations")
      .set("Authorization", authHeader(athleteId))
      .send({
        eventId,
        athleteId: athleteProfileId,
        division: "SENIOR",
        weightClass: "80kg",
        arm: "RIGHT",
      });
    expect(postReg.status).toBe(201);

    const postRef = await IdentityVerificationService.checkRefereeCertificationEligibility(athleteId);
    expect(postRef.eligible).toBe(true);

    // 5. Provincial Director BLOCKED from SYSTEM_ADMIN export & purge
    const dirExport = await request(app)
      .get("/api/v1/verification/admin/approved-videos/export-manifest")
      .set("Authorization", authHeader(directorId, UserRole.PROVINCIAL_DIRECTOR));
    expect(dirExport.status).toBe(403);

    const dirPurge = await request(app)
      .post("/api/v1/verification/admin/approved-videos/purge")
      .set("Authorization", authHeader(directorId, UserRole.PROVINCIAL_DIRECTOR))
      .send({ submissionIds: [submissionId], confirmDownloaded: true });
    expect(dirPurge.status).toBe(403);

    // 6. SYSTEM_ADMIN exports backup manifest & PowerShell ZIP script
    const manifestRes = await request(app)
      .get("/api/v1/verification/admin/approved-videos/export-manifest")
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN));
    expect(manifestRes.status).toBe(200);
    expect(manifestRes.body.data.count).toBe(1);
    expect(manifestRes.body.data.powershellBackupScript).toContain("Invoke-WebRequest");
    expect(manifestRes.body.data.powershellBackupScript).toContain("Compress-Archive");
    expect(manifestRes.body.data.items[0].recommendedFilename).toContain("iron-grip-tariq");

    // 7. Purge without confirmDownloaded rejected
    const badPurge = await request(app)
      .post("/api/v1/verification/admin/approved-videos/purge")
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({ submissionIds: [submissionId], confirmDownloaded: false });
    expect(badPurge.status).toBe(400);

    // 8. Confirmed purge deletes B2 object while preserving VERIFIED badge forever!
    const purgeRes = await request(app)
      .post("/api/v1/verification/admin/approved-videos/purge")
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({ submissionIds: [submissionId], confirmDownloaded: true });
    expect(purgeRes.status).toBe(200);
    expect(purgeRes.body.data.purgedSubmissionCount).toBe(1);
    expect(testStorageTracker.deletedObjects.length).toBe(1);

    const statusAfterPurge = await request(app)
      .get("/api/v1/verification/status")
      .set("Authorization", authHeader(athleteId));
    expect(statusAfterPurge.body.data.identityVerificationStatus).toBe(IdentityVerificationStatus.VERIFIED);
    expect(statusAfterPurge.body.data.officialEventEligible).toBe(true);

    // 9. Non-SYSTEM_ADMIN cannot override a decided submission
    const dirOverride = await request(app)
      .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
      .set("Authorization", authHeader(directorId, UserRole.PROVINCIAL_DIRECTOR))
      .send({
        decision: IdentityReviewDecision.REJECT,
        reason: "Director override attempt",
        overrideDecision: true,
      });
    expect(dirOverride.status).toBe(403);

    // 10. SYSTEM_ADMIN CAN override with mandatory reason
    const sysOverride = await request(app)
      .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({
        decision: IdentityReviewDecision.REQUEST_RESUBMISSION,
        reason: "Lighting issue discovered during post-audit review.",
        overrideDecision: true,
      });
    expect(sysOverride.status).toBe(200);
    expect(sysOverride.body.data.identityVerificationStatus).toBe(
      IdentityVerificationStatus.NEEDS_RESUBMISSION
    );
  });
});
