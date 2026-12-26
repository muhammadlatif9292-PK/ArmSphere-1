import { describe, it, expect, beforeEach, vi } from "vitest";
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

function simulatePutUpload(fileKey: string, sizeBytes = 2_048_000, mimeType = "video/mp4") {
  testStorageTracker.uploadedObjects.set(`${env.B2_BUCKET_COMPLIANCE_DOCS}/${fileKey}`, {
    bucketName: env.B2_BUCKET_COMPLIANCE_DOCS,
    fileKey,
    mimeType,
    size: sizeBytes,
    sha256Hash: "a".repeat(64),
  });
}

describe("Face Video Verification Pivot (Default FACE_VIDEO_ONLY Mode)", () => {
  const athleteId = uuidv4();
  const otherAthleteId = uuidv4();
  const noProvinceAthleteId = uuidv4();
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
        id: noProvinceAthleteId,
        email: "newbie@armsphere.pk",
        username: "newbie_puller",
        fullName: "New Onboarding Athlete",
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

  it("reports FACE_VIDEO_ONLY mode and server-authoritative effectiveIdentityMethod", async () => {
    const res = await request(app)
      .get("/api/v1/verification/status")
      .set("Authorization", authHeader(athleteId));

    expect(res.status).toBe(200);
    expect(res.body.data.verificationMode).toBe("FACE_VIDEO_ONLY");
    expect(res.body.data.effectiveIdentityMethod).toBe("FACE_VIDEO");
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

  it("issues presigned PUT slots, blocks missing uploads, invalid tokens, cross-account keys & CNIC bypass", async () => {
    const slotRes = await request(app)
      .post("/api/v1/verification/face-video/upload-slot")
      .set("Authorization", authHeader(athleteId))
      .send({ mimeType: "video/mp4", sizeBytes: 1_500_000 });
    expect(slotRes.status).toBe(200);
    const { documentId, fileKey, method, uploadToken, headers } = slotRes.body.data;
    expect(method).toBe("PUT");
    expect(headers["Content-Type"]).toBe("video/mp4");
    expect(uploadToken).toBeTruthy();

    // Missing consent
    const noConsent = await request(app)
      .post("/api/v1/verification/face-video/submit")
      .set("Authorization", authHeader(athleteId))
      .send({
        documentId,
        fileKey,
        mimeType: "video/mp4",
        sizeBytes: 1_500_000,
        uploadToken,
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
        uploadToken,
        privacyConsentAccepted: true,
      });
    expect(hijack.status).toBe(400);
    expect(hijack.body.code).toBe("INVALID_FACE_VIDEO_KEY");

    // Tampered token rejected
    const badToken = await request(app)
      .post("/api/v1/verification/face-video/submit")
      .set("Authorization", authHeader(athleteId))
      .send({
        documentId,
        fileKey,
        mimeType: "video/mp4",
        sizeBytes: 1_500_000,
        uploadToken: `${uploadToken}tampered`,
        privacyConsentAccepted: true,
      });
    expect(badToken.status).toBe(400);
    expect(badToken.body.code).toBe("INVALID_UPLOAD_SLOT_TOKEN");

    // Submitting without uploading to B2 first MUST fail
    const missingUpload = await request(app)
      .post("/api/v1/verification/face-video/submit")
      .set("Authorization", authHeader(athleteId))
      .send({
        documentId,
        fileKey,
        mimeType: "video/mp4",
        sizeBytes: 1_500_000,
        uploadToken,
        privacyConsentAccepted: true,
      });
    expect(missingUpload.status).toBe(400);
    expect(missingUpload.body.code).toBe("FACE_VIDEO_UPLOAD_MISSING");

    // CNIC bypass blocked when VERIFICATION_REQUIRE_CNIC=true
    process.env.VERIFICATION_REQUIRE_CNIC = "true";
    try {
      const bypass = await request(app)
        .post("/api/v1/verification/face-video/upload-slot")
        .set("Authorization", authHeader(athleteId))
        .send({ mimeType: "video/mp4", sizeBytes: 1_500_000 });
      expect(bypass.status).toBe(400);
      expect(bypass.body.code).toBe("CNIC_REQUIRED_BY_POLICY");
    } finally {
      delete process.env.VERIFICATION_REQUIRE_CNIC;
    }
  });

  it("blocks provincial directors from unassigned-province onboarding face videos", async () => {
    const slotRes = await request(app)
      .post("/api/v1/verification/face-video/upload-slot")
      .set("Authorization", authHeader(noProvinceAthleteId))
      .send({ mimeType: "video/mp4", sizeBytes: 1_200_000 });
    const slot = slotRes.body.data;
    simulatePutUpload(slot.fileKey, 1_200_000);

    const submitRes = await request(app)
      .post("/api/v1/verification/face-video/submit")
      .set("Authorization", authHeader(noProvinceAthleteId))
      .send({
        documentId: slot.documentId,
        fileKey: slot.fileKey,
        mimeType: "video/mp4",
        sizeBytes: 1_200_000,
        uploadToken: slot.uploadToken,
        privacyConsentAccepted: true,
      });
    expect(submitRes.status).toBe(201);
    const subId = submitRes.body.data.submissionId;

    // Provincial Director CAN open queue (collection request) and sees ONLY Punjab rows (never unassigned-province rows)
    const dirQueue = await request(app)
      .get("/api/v1/verification/admin/queue?status=ALL")
      .set("Authorization", authHeader(directorId, UserRole.PROVINCIAL_DIRECTOR));
    expect(dirQueue.status).toBe(200);
    expect(dirQueue.body.data.some((r: any) => r.submissionId === subId)).toBe(false);

    // Provincial Director must NOT see or open unassigned-province submission directly
    const dirDetail = await request(app)
      .get(`/api/v1/verification/admin/submissions/${subId}`)
      .set("Authorization", authHeader(directorId, UserRole.PROVINCIAL_DIRECTOR));
    expect(dirDetail.status).toBe(403);
    expect(dirDetail.body.code).toBe("PROVINCIAL_JURISDICTION_DENIED");

    // Verify staging upload key was copied to immutable final key and staging object removed
    expect(slot.fileKey).toContain("private/verification/face-video-uploads/");
    expect(testStorageTracker.uploadedObjects.has(`${env.B2_BUCKET_COMPLIANCE_DOCS}/${slot.fileKey}`)).toBe(false);
    const savedDoc = testDbStore.athleteDocuments.find((d) => d.id === slot.documentId);
    expect(savedDoc.fileKey).toContain("private/verification/face-video/");
    expect(savedDoc.fileKey).not.toContain("face-video-uploads");

    // System Admin CAN access unassigned-province submission
    const sysDetail = await request(app)
      .get(`/api/v1/verification/admin/submissions/${subId}`)
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN));
    expect(sysDetail.status).toBe(200);
  });

  it("completes end-to-end resubmission, document-scoped backup/purge with retryable failure & override audit logging", async () => {
    // 1. First video submitted & rejected -> athlete resubmits second video -> approved
    const slot1 = (
      await request(app)
        .post("/api/v1/verification/face-video/upload-slot")
        .set("Authorization", authHeader(athleteId))
        .send({ mimeType: "video/mp4", sizeBytes: 1_500_000 })
    ).body.data;
    simulatePutUpload(slot1.fileKey, 1_500_000);

    const sub1 = await request(app)
      .post("/api/v1/verification/face-video/submit")
      .set("Authorization", authHeader(athleteId))
      .send({
        documentId: slot1.documentId,
        fileKey: slot1.fileKey,
        mimeType: "video/mp4",
        sizeBytes: 1_500_000,
        uploadToken: slot1.uploadToken,
        privacyConsentAccepted: true,
      });
    expect(sub1.status).toBe(201);
    const submissionId = sub1.body.data.submissionId;

    await request(app)
      .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({
        decision: IdentityReviewDecision.REQUEST_RESUBMISSION,
        reason: "First recording too dark, please re-record.",
      });

    const slot2 = (
      await request(app)
        .post("/api/v1/verification/face-video/upload-slot")
        .set("Authorization", authHeader(athleteId))
        .send({ mimeType: "video/mp4", sizeBytes: 2_048_000 })
    ).body.data;
    simulatePutUpload(slot2.fileKey, 2_048_000);

    const sub2 = await request(app)
      .post("/api/v1/verification/face-video/submit")
      .set("Authorization", authHeader(athleteId))
      .send({
        documentId: slot2.documentId,
        fileKey: slot2.fileKey,
        mimeType: "video/mp4",
        sizeBytes: 2_048_000,
        uploadToken: slot2.uploadToken,
        privacyConsentAccepted: true,
      });
    expect(sub2.status).toBe(201);

    // Approve -> deletes only the 2 writable staging keys on submit, retains BOTH immutable final videos!
    const approveRes = await request(app)
      .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({ decision: IdentityReviewDecision.APPROVE });
    expect(approveRes.status).toBe(200);
    expect(
      testStorageTracker.deletedObjects.every((d) =>
        d.fileKey.includes("face-video-uploads/")
      )
    ).toBe(true);
    expect(
      testStorageTracker.deletedObjects.some((d) =>
        !d.fileKey.includes("face-video-uploads/")
      )
    ).toBe(false);

    // Verified athlete eligible for tournament & referee WITHOUT phone OTP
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

    // Export manifest includes BOTH unpurged recordings with exact documentIds
    const manifestRes = await request(app)
      .get("/api/v1/verification/admin/approved-videos/export-manifest")
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN));
    expect(manifestRes.status).toBe(200);
    expect(manifestRes.body.data.count).toBe(2);
    expect(manifestRes.body.data.powershellBackupScript).toContain("Compress-Archive");

    // Purge only slot2.documentId while simulating storage failure on doc1's immutable final key -> only slot2 deleted!
    const finalDoc1 = testDbStore.athleteDocuments.find((d) => d.id === slot1.documentId);
    testStorageTracker.failDeleteKeys.add(finalDoc1.fileKey);
    const partialPurge = await request(app)
      .post("/api/v1/verification/admin/approved-videos/purge")
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({ documentIds: [slot1.documentId, slot2.documentId], confirmDownloaded: true });
    expect(partialPurge.status).toBe(200);
    expect(partialPurge.body.data.purgedDocumentIds).toEqual([slot2.documentId]);
    expect(partialPurge.body.data.failedDocumentIds).toEqual([slot1.documentId]);
    expect(partialPurge.body.data.purgedSubmissionCount).toBe(0);

    // Retry slot1 after clearing failure -> succeeds cleanly and athlete stays VERIFIED!
    testStorageTracker.failDeleteKeys.clear();
    const retryPurge = await request(app)
      .post("/api/v1/verification/admin/approved-videos/purge")
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({ documentIds: [slot1.documentId], confirmDownloaded: true });
    expect(retryPurge.status).toBe(200);
    expect(retryPurge.body.data.purgedDocumentIds).toEqual([slot1.documentId]);
    expect(retryPurge.body.data.purgedSubmissionCount).toBe(1);

    const statusAfterPurge = await request(app)
      .get("/api/v1/verification/status")
      .set("Authorization", authHeader(athleteId));
    expect(statusAfterPurge.body.data.identityVerificationStatus).toBe(IdentityVerificationStatus.VERIFIED);

    // Override reject then override APPROVE -> verify overrideReason logged in auditLogs while user rejectionReason stays null
    await request(app)
      .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({
        decision: IdentityReviewDecision.REJECT,
        reason: "Temporary review hold.",
        overrideDecision: true,
      });

    const overrideApprove = await request(app)
      .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
      .set("Authorization", authHeader(sysAdminId, UserRole.SYSTEM_ADMIN))
      .send({
        decision: IdentityReviewDecision.APPROVE,
        reason: "Original rejection was entered in error.",
        overrideDecision: true,
      });
    expect(overrideApprove.status).toBe(200);
    expect(overrideApprove.body.data.rejectionReason).toBeNull();
    const lastAudit = testDbStore.auditLogs
      .filter((a) => a.action === "IDENTITY_VERIFICATION_APPROVE")
      .pop();
    expect(lastAudit.details.overrideDecision).toBe(true);
    expect(lastAudit.details.overrideReason).toBe("Original rejection was entered in error.");
  });

  it("cleans up the uncommitted final copy and keeps the staging object when the DB transaction fails", async () => {
    const slot = (
      await request(app)
        .post("/api/v1/verification/face-video/upload-slot")
        .set("Authorization", authHeader(noProvinceAthleteId))
        .send({ mimeType: "video/mp4", sizeBytes: 1_100_000 })
    ).body.data;
    simulatePutUpload(slot.fileKey, 1_100_000);

    const { db } = await import("../config/db.js");
    const txSpy = vi.spyOn(db, "transaction").mockRejectedValueOnce(new Error("Simulated DB rollback"));
    try {
      const failRes = await request(app)
        .post("/api/v1/verification/face-video/submit")
        .set("Authorization", authHeader(noProvinceAthleteId))
        .send({
          documentId: slot.documentId,
          fileKey: slot.fileKey,
          mimeType: "video/mp4",
          sizeBytes: 1_100_000,
          uploadToken: slot.uploadToken,
          privacyConsentAccepted: true,
        });
      expect(failRes.status).toBeGreaterThanOrEqual(500);
    } finally {
      txSpy.mockRestore();
    }

    const expectedFinalKey = slot.fileKey.replace(
      "private/verification/face-video-uploads/",
      "private/verification/face-video/"
    );
    // Staging object stays available for retry; uncommitted final copy is removed.
    expect(testStorageTracker.uploadedObjects.has(`${env.B2_BUCKET_COMPLIANCE_DOCS}/${slot.fileKey}`)).toBe(true);
    expect(testStorageTracker.uploadedObjects.has(`${env.B2_BUCKET_COMPLIANCE_DOCS}/${expectedFinalKey}`)).toBe(false);
    expect(testStorageTracker.deletedObjects.some((d) => d.fileKey === expectedFinalKey)).toBe(true);
  });
});
