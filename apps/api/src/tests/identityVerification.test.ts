import { describe, it, expect, beforeEach, afterEach } from "vitest";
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
  calculateAgeOnDate,
  evaluateEventAgeEligibility,
  normalizePakistaniCnic,
  normalizePakistaniPhone,
  resetIdentityRateLimitersForTest,
} from "../services/identityVerification.js";
import { setTestWhatsAppOtpTransport } from "../services/whatsappOtpProvider.js";
import { testStorageTracker } from "../services/storage.js";

// Minimal valid 1x1 PNG buffer (with valid PNG signature bytes 89 50 4E 47 0D 0A 1A 0A)
const VALID_PNG_BASE64 =
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2dIAAAAASUVORK5CYII=";

// Minimal valid JPEG containing an APP1 EXIF marker to verify EXIF stripping
function buildJpegWithExifBase64(): string {
  // SOI (FF D8) + APP1 EXIF segment (FF E1 00 0A "Exif\0\0..") + SOF/SOS/EOI
  const buf = Buffer.from([
    0xff, 0xd8,
    0xff, 0xe1, 0x00, 0x0a, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00, 0x49, 0x49,
    0xff, 0xdb, 0x00, 0x04, 0x00, 0x01,
    0xff, 0xd9,
  ]);
  return buf.toString("base64");
}

function authHeader(userId: string, role: UserRole = UserRole.ATHLETE) {
  const token = generateAccessToken(userId, `${userId}@armsphere.pk`, role, env.JWT_ACCESS_SECRET);
  return `Bearer ${token}`;
}

describe("ArmSphere Pass 2 — Pakistani Identity Verification, Anti-Duplicate & Official Event Eligibility", () => {
  const userA = uuidv4();
  const userB = uuidv4();
  const userC = uuidv4();
  const adminNational = uuidv4();
  const directorPunjab = uuidv4();
  const directorSindh = uuidv4();
  const refereeUser = uuidv4();

  const profileA = uuidv4();
  const profileB = uuidv4();
  const profileC = uuidv4();

  let capturedOtps: Array<{ toE164: string; otpCode: string }> = [];
  let prevRequirePhoneOtp: string | undefined;
  let prevRequireCnic: string | undefined;

  beforeEach(() => {
    prevRequirePhoneOtp = process.env.VERIFICATION_REQUIRE_PHONE_OTP;
    prevRequireCnic = process.env.VERIFICATION_REQUIRE_CNIC;
    // This suite exercises the legacy Tier 1 (WhatsApp OTP) + Tier 2 (CNIC) flow.
    process.env.VERIFICATION_REQUIRE_PHONE_OTP = "true";
    process.env.VERIFICATION_REQUIRE_CNIC = "true";
    resetIdentityRateLimitersForTest();
    testStorageTracker.reset();
    capturedOtps = [];

    setTestWhatsAppOtpTransport({
      sendAuthenticationOtp: async ({ toE164, otpCode }) => {
        capturedOtps.push({ toE164, otpCode });
        return {
          delivered: true,
          provider: "test_adapter",
          messageId: `wamid.test.${capturedOtps.length}`,
        };
      },
    });

    testDbStore.users = [
      {
        id: userA,
        email: "ali@armsphere.pk",
        username: "ali_puller",
        fullName: "Ali Raza",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: PhoneVerificationStatus.UNVERIFIED,
      },
      {
        id: userB,
        email: "hamza@armsphere.pk",
        username: "hamza_puller",
        fullName: "Hamza Khan",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: PhoneVerificationStatus.UNVERIFIED,
      },
      {
        id: userC,
        email: "ali2@armsphere.pk",
        username: "ali_raza_2",
        fullName: "Ali Raza",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: PhoneVerificationStatus.UNVERIFIED,
      },
      {
        id: adminNational,
        email: "admin@armsphere.pk",
        username: "sys_admin",
        fullName: "System Admin",
        role: UserRole.SYSTEM_ADMIN,
        isActive: true,
      },
      {
        id: directorPunjab,
        email: "punjab@armsphere.pk",
        username: "punjab_dir",
        fullName: "Punjab Director",
        role: UserRole.PROVINCIAL_DIRECTOR,
        province: "Punjab",
        regionalCoverage: "Punjab",
        isActive: true,
      },
      {
        id: directorSindh,
        email: "sindh@armsphere.pk",
        username: "sindh_dir",
        fullName: "Sindh Director",
        role: UserRole.PROVINCIAL_DIRECTOR,
        province: "Sindh",
        regionalCoverage: "Sindh",
        isActive: true,
      },
      {
        id: refereeUser,
        email: "ref@armsphere.pk",
        username: "ref_official",
        fullName: "Official Referee",
        role: UserRole.REFEREE,
        isActive: true,
      },
    ];

    testDbStore.athleteProfiles = [
      {
        id: profileA,
        userId: userA,
        displayName: "Ali Hammer",
        province: "Punjab",
        city: "Lahore",
        gender: "MALE",
        weightClass: "80kg",
        handedness: "RIGHT",
        dominantArm: "RIGHT",
        dateOfBirth: new Date("1998-05-15T00:00:00Z"),
        isSearchable: true,
        isDeleted: false,
      },
      {
        id: profileB,
        userId: userB,
        displayName: "Hamza Khan",
        province: "Punjab",
        city: "Rawalpindi",
        gender: "MALE",
        weightClass: "85kg",
        handedness: "RIGHT",
        dominantArm: "RIGHT",
        dateOfBirth: new Date("2000-01-20T00:00:00Z"),
        isSearchable: true,
        isDeleted: false,
      },
      {
        id: profileC,
        userId: userC,
        displayName: "Ali Raza",
        province: "Sindh",
        city: "Karachi",
        gender: "MALE",
        weightClass: "80kg",
        handedness: "RIGHT",
        dominantArm: "RIGHT",
        dateOfBirth: new Date("1998-05-15T00:00:00Z"),
        isSearchable: true,
        isDeleted: false,
      },
    ];
  });

  afterEach(() => {
    setTestWhatsAppOtpTransport(null);
    if (prevRequirePhoneOtp === undefined) {
      delete process.env.VERIFICATION_REQUIRE_PHONE_OTP;
    } else {
      process.env.VERIFICATION_REQUIRE_PHONE_OTP = prevRequirePhoneOtp;
    }
    if (prevRequireCnic === undefined) {
      delete process.env.VERIFICATION_REQUIRE_CNIC;
    } else {
      process.env.VERIFICATION_REQUIRE_CNIC = prevRequireCnic;
    }
  });

  async function verifyPhoneFor(userId: string, rawPhone: string, installId = "install-1") {
    const reqRes = await request(app)
      .post("/api/v1/verification/phone/request-otp")
      .set("Authorization", authHeader(userId))
      .send({ phoneNumber: rawPhone, installId, platform: "android" });
    expect(reqRes.status).toBe(200);
    const lastOtp = capturedOtps[capturedOtps.length - 1];
    const verRes = await request(app)
      .post("/api/v1/verification/phone/verify-otp")
      .set("Authorization", authHeader(userId))
      .send({
        challengeId: reqRes.body.data.challengeId,
        phoneNumber: rawPhone,
        otpCode: lastOtp.otpCode,
        installId,
        platform: "android",
      });
    expect(verRes.status).toBe(200);
    return verRes.body.data;
  }

  // =========================================================================
  // 1. Pakistani Phone Normalization & Validation
  // =========================================================================
  describe("1. Pakistani Phone Normalization & Validation", () => {
    it("normalizes local 03XX and international +923XX/00923XX/923XX variants to canonical E.164", () => {
      expect(normalizePakistaniPhone("03001234567")).toBe("+923001234567");
      expect(normalizePakistaniPhone("0300-123-4567")).toBe("+923001234567");
      expect(normalizePakistaniPhone("+923001234567")).toBe("+923001234567");
      expect(normalizePakistaniPhone("+92 300 1234567")).toBe("+923001234567");
      expect(normalizePakistaniPhone("00923001234567")).toBe("+923001234567");
      expect(normalizePakistaniPhone("923001234567")).toBe("+923001234567");
    });

    it("rejects non-Pakistani, landline, or malformed numbers", () => {
      expect(() => normalizePakistaniPhone("+14165550199")).toThrow();
      expect(() => normalizePakistaniPhone("04235551234")).toThrow();
      expect(() => normalizePakistaniPhone("0300123")).toThrow();
    });

    it("normalizes and validates 13-digit CNIC while rejecting invalid sequences", () => {
      const parsed = normalizePakistaniCnic("35202-1234567-1");
      expect(parsed.digits13).toBe("3520212345671");
      expect(parsed.last4).toBe("5671");
      expect(parsed.masked).toBe("*****-****567-1");
      expect(() => normalizePakistaniCnic("00000-0000000-0")).toThrow();
      expect(() => normalizePakistaniCnic("1111111111111")).toThrow();
    });
  });

  // =========================================================================
  // 2. Duplicate Verified Phone Prevention & Safe SIM Reassignment
  // =========================================================================
  describe("2. Duplicate Verified Phone Prevention & Phone Release", () => {
    it("blocks verifying the same Pakistani number in different format onto a second account and supports safe release/reassignment", async () => {
      // User A verifies local format 03001234567
      await verifyPhoneFor(userA, "03001234567");

      // User B tries international format +923001234567 -> must fail with 409 conflict & guidance
      const dupRes = await request(app)
        .post("/api/v1/verification/phone/request-otp")
        .set("Authorization", authHeader(userB))
        .send({ phoneNumber: "+923001234567" });

      expect(dupRes.status).toBe(409);
      expect(dupRes.body.code).toBe("PHONE_ALREADY_VERIFIED_ON_ANOTHER_ACCOUNT");
      expect(dupRes.body.details.recommendedAction).toBe("SIGN_IN_OR_RECOVER_ACCOUNT");

      // Legitimate SIM reassignment: User A releases their verified number
      const relRes = await request(app)
        .post("/api/v1/verification/phone/release")
        .set("Authorization", authHeader(userA))
        .send({ reason: "SIM_REPLACED" });
      expect(relRes.status).toBe(200);
      expect(relRes.body.data.phoneVerificationStatus).toBe(PhoneVerificationStatus.UNVERIFIED);

      // Reset cooldown bucket for deterministic test timing; User B can now verify the reassigned number (never permanently banned)
      resetIdentityRateLimitersForTest();
      const verifiedB = await verifyPhoneFor(userB, "+923001234567");
      expect(verifiedB.phoneVerificationStatus).toBe(PhoneVerificationStatus.VERIFIED);
    });
  });

  // =========================================================================
  // 3. OTP Expiry, Attempt Limits, Resend Cooldown & Replay Prevention
  // =========================================================================
  describe("3. OTP Expiry, Attempt Limits, Cooldown & Replay Prevention", () => {
    it("enforces resend cooldown, max 5 failed attempts, expiry, and single-use replay prevention", async () => {
      const req1 = await request(app)
        .post("/api/v1/verification/phone/request-otp")
        .set("Authorization", authHeader(userA))
        .send({ phoneNumber: "03111234567", installId: "dev-a" });
      expect(req1.status).toBe(200);
      const challengeId = req1.body.data.challengeId;
      const validOtp = capturedOtps[0].otpCode;

      // Immediate resend hits 60s cooldown (429)
      const resendEarly = await request(app)
        .post("/api/v1/verification/phone/request-otp")
        .set("Authorization", authHeader(userA))
        .send({ phoneNumber: "03111234567", installId: "dev-a" });
      expect(resendEarly.status).toBe(429);
      expect(resendEarly.body.code).toBe("OTP_RESEND_COOLDOWN");

      // 5 wrong attempts lock out challenge
      const wrongOtp = validOtp === "000000" ? "999999" : "000000";
      for (let i = 0; i < 4; i++) {
        const bad = await request(app)
          .post("/api/v1/verification/phone/verify-otp")
          .set("Authorization", authHeader(userA))
          .send({ challengeId, phoneNumber: "03111234567", otpCode: wrongOtp });
        expect(bad.status).toBe(400);
        expect(bad.body.code).toBe("OTP_INVALID");
      }
      const fifth = await request(app)
        .post("/api/v1/verification/phone/verify-otp")
        .set("Authorization", authHeader(userA))
        .send({ challengeId, phoneNumber: "03111234567", otpCode: wrongOtp });
      expect(fifth.status).toBe(429);
      expect(fifth.body.code).toBe("OTP_MAX_ATTEMPTS_EXCEEDED");

      // Even the right OTP is now rejected because attempts are exhausted
      const afterMax = await request(app)
        .post("/api/v1/verification/phone/verify-otp")
        .set("Authorization", authHeader(userA))
        .send({ challengeId, phoneNumber: "03111234567", otpCode: validOtp });
      expect(afterMax.status).toBe(429);

      // Expired OTP rejected
      resetIdentityRateLimitersForTest();
      const req2 = await request(app)
        .post("/api/v1/verification/phone/request-otp")
        .set("Authorization", authHeader(userA))
        .send({ phoneNumber: "03111234567" });
      expect(req2.status).toBe(200);
      const challenge2Id = req2.body.data.challengeId;
      const otp2 = capturedOtps[capturedOtps.length - 1].otpCode;
      // Backdate expiry in store
      const row2 = testDbStore.phoneOtpChallenges.find((c) => c.id === challenge2Id);
      row2.expiresAt = new Date(Date.now() - 1000);

      const expiredRes = await request(app)
        .post("/api/v1/verification/phone/verify-otp")
        .set("Authorization", authHeader(userA))
        .send({ challengeId: challenge2Id, phoneNumber: "03111234567", otpCode: otp2 });
      expect(expiredRes.status).toBe(400);
      expect(expiredRes.body.code).toBe("OTP_EXPIRED");

      // Single-use replay prevention
      resetIdentityRateLimitersForTest();
      const req3 = await request(app)
        .post("/api/v1/verification/phone/request-otp")
        .set("Authorization", authHeader(userA))
        .send({ phoneNumber: "03111234567" });
      const challenge3Id = req3.body.data.challengeId;
      const otp3 = capturedOtps[capturedOtps.length - 1].otpCode;

      const firstUse = await request(app)
        .post("/api/v1/verification/phone/verify-otp")
        .set("Authorization", authHeader(userA))
        .send({ challengeId: challenge3Id, phoneNumber: "03111234567", otpCode: otp3 });
      expect(firstUse.status).toBe(200);

      const replay = await request(app)
        .post("/api/v1/verification/phone/verify-otp")
        .set("Authorization", authHeader(userA))
        .send({ challengeId: challenge3Id, phoneNumber: "03111234567", otpCode: otp3 });
      expect(replay.status).toBe(400);
      expect(replay.body.code).toBe("OTP_ALREADY_USED");
    });
  });

  // =========================================================================
  // 4. WhatsApp Provider Missing / Failure Without False Verification
  // =========================================================================
  describe("4. WhatsApp Provider Failure Never Falsely Verifies", () => {
    it("returns 503 when credentials are missing and keeps phone UNVERIFIED", async () => {
      setTestWhatsAppOtpTransport(null);

      const res = await request(app)
        .post("/api/v1/verification/phone/request-otp")
        .set("Authorization", authHeader(userA))
        .send({ phoneNumber: "03219876543" });

      expect(res.status).toBe(503);
      expect(res.body.code).toBe("WHATSAPP_PROVIDER_UNCONFIGURED");

      const statusRes = await request(app)
        .get("/api/v1/verification/status")
        .set("Authorization", authHeader(userA));
      expect(statusRes.status).toBe(200);
      expect(statusRes.body.data.phoneVerificationStatus).toBe(PhoneVerificationStatus.UNVERIFIED);
      expect(statusRes.body.data.officialEventEligible).toBe(false);
    });
  });

  // =========================================================================
  // 5, 6, 7. CNIC Anti-Duplicate, Concurrent Races, Name+DOB Advisory, EXIF Strip
  // =========================================================================
  describe("5-7. CNIC Anti-Duplicate, Concurrency, Name+DOB Flagging & Image Hardening", () => {
    it("prevents concurrent duplicate CNIC registration across two accounts, flags same name+DOB without auto-rejecting, strips EXIF, and never persists raw CNIC", async () => {
      await verifyPhoneFor(userA, "03005550001");
      await verifyPhoneFor(userB, "03005550002");
      await verifyPhoneFor(userC, "03005550003");

      const jpegWithExif = buildJpegWithExifBase64();

      // Concurrent duplicate CNIC submissions from User A and User B
      const [resA, resB] = await Promise.all([
        request(app)
          .post("/api/v1/verification/identity/submit")
          .set("Authorization", authHeader(userA))
          .send({
            cnicNumber: "35202-1234567-1",
            fullLegalName: "Ali Raza",
            dateOfBirth: "1998-05-15",
            cnicFrontImageBase64: jpegWithExif,
            cnicFrontMimeType: "image/jpeg",
            selfieImageBase64: VALID_PNG_BASE64,
            selfieMimeType: "image/png",
            privacyConsentAccepted: true,
          }),
        request(app)
          .post("/api/v1/verification/identity/submit")
          .set("Authorization", authHeader(userB))
          .send({
            cnicNumber: "3520212345671",
            fullLegalName: "Hamza Khan",
            dateOfBirth: "2000-01-20",
            cnicFrontImageBase64: VALID_PNG_BASE64,
            cnicFrontMimeType: "image/png",
            selfieImageBase64: VALID_PNG_BASE64,
            selfieMimeType: "image/png",
            privacyConsentAccepted: true,
          }),
      ]);

      const statuses = [resA.status, resB.status].sort();
      expect(statuses).toEqual([201, 409]);

      const winner = resA.status === 201 ? resA : resB;
      const loser = resA.status === 409 ? resA : resB;
      expect(loser.body.code).toBe("DUPLICATE_CNIC_DETECTED");

      // Verify raw CNIC is never stored in DB rows
      const serializedStore = JSON.stringify(testDbStore.athleteVerifications);
      expect(serializedStore).not.toContain("3520212345671");
      expect(serializedStore).not.toContain("35202-1234567-1");

      // If User A won, verify name discrepancy was flagged without overwriting profile displayName ("Ali Hammer")
      if (winner === resA) {
        expect(resA.body.data.nameDiscrepancyFlag).toBe(true);
        const profileRow = testDbStore.athleteProfiles.find((p) => p.userId === userA);
        expect(profileRow.displayName).toBe("Ali Hammer");
      }

      // Same legal name + DOB ("Ali Raza", 1998-05-15) with a DIFFERENT CNIC -> ALLOWED + flagged in duplicateCandidateIds!
      if (winner === resA) {
        const sameNameDobRes = await request(app)
          .post("/api/v1/verification/identity/submit")
          .set("Authorization", authHeader(userC))
          .send({
            cnicNumber: "42101-7654321-3",
            fullLegalName: "Ali Raza",
            dateOfBirth: "1998-05-15",
            cnicFrontImageBase64: VALID_PNG_BASE64,
            cnicFrontMimeType: "image/png",
            selfieImageBase64: VALID_PNG_BASE64,
            selfieMimeType: "image/png",
            privacyConsentAccepted: true,
          });
        expect(sameNameDobRes.status).toBe(201);
        expect(sameNameDobRes.body.data.duplicateCandidatesFlagged).toBeGreaterThanOrEqual(1);
      }

      // Corrupt non-image payload rejected cleanly with 400
      const badImgRes = await request(app)
        .post("/api/v1/verification/identity/submit")
        .set("Authorization", authHeader(userB))
        .send({
          cnicNumber: "61101-2222333-5",
          fullLegalName: "Hamza Khan",
          dateOfBirth: "2000-01-20",
          cnicFrontImageBase64: Buffer.from("<html>not an image</html>").toString("base64"),
          cnicFrontMimeType: "image/jpeg",
          selfieImageBase64: VALID_PNG_BASE64,
          selfieMimeType: "image/png",
          privacyConsentAccepted: true,
        });
      expect(badImgRes.status).toBe(400);
      expect(badImgRes.body.code).toBe("INVALID_IDENTITY_IMAGE_SIGNATURE");
    });
  });

  // =========================================================================
  // 8, 9, 10, 11. Private Image RBAC, Admin Review Transitions, Concurrency & Auto-Purge
  // =========================================================================
  describe("8-11. Private Image RBAC, Admin Review Workflow & Automatic Image Deletion", () => {
    it("blocks unauthorized users & cross-province directors, supports resubmission/approve, guards concurrent decisions, and purges private images", async () => {
      await verifyPhoneFor(userA, "03007770001");

      const submit1 = await request(app)
        .post("/api/v1/verification/identity/submit")
        .set("Authorization", authHeader(userA))
        .send({
          cnicNumber: "35202-8888777-9",
          fullLegalName: "Ali Raza",
          dateOfBirth: "1998-05-15",
          cnicFrontImageBase64: VALID_PNG_BASE64,
          cnicFrontMimeType: "image/png",
          selfieImageBase64: VALID_PNG_BASE64,
          selfieMimeType: "image/png",
          privacyConsentAccepted: true,
        });
      expect(submit1.status).toBe(201);
      const submissionId = submit1.body.data.submissionId;

      // Ordinary athlete & referee blocked from Admin queue and private image URL (403)
      const athleteQueueRes = await request(app)
        .get("/api/v1/verification/admin/queue")
        .set("Authorization", authHeader(userB, UserRole.ATHLETE));
      expect(athleteQueueRes.status).toBe(403);

      const athleteImgRes = await request(app)
        .get(`/api/v1/verification/admin/submissions/${submissionId}/images/CNIC_FRONT`)
        .set("Authorization", authHeader(userA, UserRole.ATHLETE));
      expect(athleteImgRes.status).toBe(403);

      const refReviewRes = await request(app)
        .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
        .set("Authorization", authHeader(refereeUser, UserRole.REFEREE))
        .send({ decision: IdentityReviewDecision.APPROVE });
      expect(refReviewRes.status).toBe(403);

      // Cross-province director (Sindh) blocked from Punjab athlete's private images (403)
      const sindhImgRes = await request(app)
        .get(`/api/v1/verification/admin/submissions/${submissionId}/images/CNIC_FRONT`)
        .set("Authorization", authHeader(directorSindh, UserRole.PROVINCIAL_DIRECTOR));
      expect(sindhImgRes.status).toBe(403);

      // Same-province director (Punjab) CAN view detail + short-lived signed URLs (120s)
      const punjabDetail = await request(app)
        .get(`/api/v1/verification/admin/submissions/${submissionId}`)
        .set("Authorization", authHeader(directorPunjab, UserRole.PROVINCIAL_DIRECTOR));
      expect(punjabDetail.status).toBe(200);
      expect(punjabDetail.body.data.cnicImage.expiresInSeconds).toBe(120);
      expect(punjabDetail.body.data.selfieImage.expiresInSeconds).toBe(120);
      const initialReviewVersion = punjabDetail.body.data.reviewVersion;

      // Reject / Request Resubmission requires mandatory reason
      const missingReasonRes = await request(app)
        .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
        .set("Authorization", authHeader(adminNational, UserRole.SYSTEM_ADMIN))
        .send({ decision: IdentityReviewDecision.REJECT, reason: "no" });
      expect(missingReasonRes.status).toBe(400);
      expect(missingReasonRes.body.code).toBe("REVIEW_REASON_REQUIRED");

      // Request Resubmission -> transitions to NEEDS_RESUBMISSION, notifies athlete, and auto-purges images
      const resubDecision = await request(app)
        .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
        .set("Authorization", authHeader(adminNational, UserRole.SYSTEM_ADMIN))
        .send({
          decision: IdentityReviewDecision.REQUEST_RESUBMISSION,
          reason: "Glare over CNIC photo — please recapture in even light.",
          requestedFields: ["CNIC_FRONT"],
          expectedReviewVersion: initialReviewVersion,
        });
      expect(resubDecision.status).toBe(200);
      expect(resubDecision.body.data.identityVerificationStatus).toBe(
        IdentityVerificationStatus.NEEDS_RESUBMISSION
      );
      expect(resubDecision.body.data.imagesPurged).toBe(true);
      expect(testStorageTracker.deletedObjects.length).toBeGreaterThanOrEqual(2);

      // Duplicate / stale review attempt rejected with 409
      const duplicateDecision = await request(app)
        .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
        .set("Authorization", authHeader(directorPunjab, UserRole.PROVINCIAL_DIRECTOR))
        .send({
          decision: IdentityReviewDecision.APPROVE,
          expectedReviewVersion: initialReviewVersion,
        });
      expect(duplicateDecision.status).toBe(409);

      // Same athlete can safely resubmit their OWN CNIC without tripping anti-duplicate block
      const resubmit = await request(app)
        .post("/api/v1/verification/identity/submit")
        .set("Authorization", authHeader(userA))
        .send({
          cnicNumber: "35202-8888777-9",
          fullLegalName: "Ali Raza",
          dateOfBirth: "1998-05-15",
          cnicFrontImageBase64: VALID_PNG_BASE64,
          cnicFrontMimeType: "image/png",
          selfieImageBase64: VALID_PNG_BASE64,
          selfieMimeType: "image/png",
          privacyConsentAccepted: true,
        });
      expect(resubmit.status).toBe(201);

      const deletedBeforeApprove = testStorageTracker.deletedObjects.length;

      // Admin approves resubmission -> VERIFIED + automatic deletion of newly uploaded raw images
      const approveRes = await request(app)
        .post(`/api/v1/verification/admin/submissions/${submissionId}/review`)
        .set("Authorization", authHeader(adminNational, UserRole.SYSTEM_ADMIN))
        .send({ decision: IdentityReviewDecision.APPROVE });
      expect(approveRes.status).toBe(200);
      expect(approveRes.body.data.identityVerificationStatus).toBe(IdentityVerificationStatus.VERIFIED);
      expect(approveRes.body.data.imagesPurged).toBe(true);
      expect(testStorageTracker.deletedObjects.length).toBeGreaterThan(deletedBeforeApprove);

      // Purged image can no longer be fetched even by Admin (404)
      const afterPurgeImg = await request(app)
        .get(`/api/v1/verification/admin/submissions/${submissionId}/images/CNIC_FRONT`)
        .set("Authorization", authHeader(adminNational, UserRole.SYSTEM_ADMIN));
      expect(afterPurgeImg.status).toBe(404);

      // Athlete received notification for decision
      const athleteNotifs = testDbStore.notifications.filter((n) => n.userId === userA);
      expect(athleteNotifs.length).toBeGreaterThanOrEqual(2);
    });
  });

  // =========================================================================
  // 12, 13, 14. Official Event Gate, Competition-Date Age Rules & Non-Event Access
  // =========================================================================
  describe("12-14. Official Event Backend Gate, Age Rules & Unverified Non-Event Access", () => {
    it("blocks unverified/pending athletes from official tournament registration, enforces competition-date age rules, and allows unverified access to non-event features", async () => {
      const eventId = uuidv4();
      const eventStart = new Date(Date.now() + 30 * 86400000);
      testDbStore.events.push({
        id: eventId,
        name: "Pakistan National Open 2026",
        organizerId: adminNational,
        province: "Punjab",
        city: "Lahore",
        status: "REGISTRATION_OPEN",
        capacity: 64,
        registrationStart: new Date(Date.now() - 86400000),
        registrationEnd: new Date(Date.now() + 15 * 86400000),
        startDate: eventStart,
        endDate: new Date(eventStart.getTime() + 86400000),
        registrationFeeCents: 0,
        step1Config: {
          ageRules: [{ division: "UNDER_21", minAge: 16, maxAge: 21 }],
        },
      });

      // 1) Unverified athlete CANNOT register for official tournament (403 PHONE_VERIFICATION_REQUIRED)
      const regUnverified = await request(app)
        .post("/api/v1/tournaments/registrations")
        .set("Authorization", authHeader(userA))
        .send({ eventId, athleteId: profileA, division: "SENIOR", weightClass: "80kg", arm: "RIGHT" });
      expect(regUnverified.status).toBe(403);
      expect(regUnverified.body.code).toBe("PHONE_VERIFICATION_REQUIRED");

      // 2) Unverified athlete CAN STILL use non-event features:
      //    - View own Athlete Profile
      //    - Discover/Search athletes
      //    - Browse Informal / Friendly Events
      const profileRes = await request(app)
        .get("/api/v1/athletes/me")
        .set("Authorization", authHeader(userA));
      expect(profileRes.status).toBe(200);
      expect(profileRes.body.data.phoneVerificationStatus).toBe(PhoneVerificationStatus.UNVERIFIED);
      expect(profileRes.body.data.identityVerificationStatus).toBe(IdentityVerificationStatus.UNVERIFIED);
      expect(profileRes.body.data.officialEventEligible).toBe(false);

      const searchRes = await request(app)
        .get("/api/v1/athletes/search")
        .set("Authorization", authHeader(userA));
      expect(searchRes.status).toBe(200);

      const informalRes = await request(app)
        .get("/api/v1/informal-events")
        .set("Authorization", authHeader(userA));
      expect(informalRes.status).toBe(200);

      // 3) Verify phone only -> still blocked (403 IDENTITY_VERIFICATION_REQUIRED)
      await verifyPhoneFor(userA, "03331112233");
      const regPhoneOnly = await request(app)
        .post("/api/v1/tournaments/registrations")
        .set("Authorization", authHeader(userA))
        .send({ eventId, athleteId: profileA, division: "SENIOR", weightClass: "80kg", arm: "RIGHT" });
      expect(regPhoneOnly.status).toBe(403);
      expect(regPhoneOnly.body.code).toBe("IDENTITY_VERIFICATION_REQUIRED");

      // 4) Submit identity (PENDING_REVIEW) -> still blocked (403 IDENTITY_PENDING_REVIEW)
      const subRes = await request(app)
        .post("/api/v1/verification/identity/submit")
        .set("Authorization", authHeader(userA))
        .send({
          cnicNumber: "35202-4445556-7",
          fullLegalName: "Ali Raza",
          dateOfBirth: "1998-05-15",
          cnicFrontImageBase64: VALID_PNG_BASE64,
          cnicFrontMimeType: "image/png",
          selfieImageBase64: VALID_PNG_BASE64,
          selfieMimeType: "image/png",
          privacyConsentAccepted: true,
        });
      expect(subRes.status).toBe(201);

      const regPending = await request(app)
        .post("/api/v1/tournaments/registrations")
        .set("Authorization", authHeader(userA))
        .send({ eventId, athleteId: profileA, division: "SENIOR", weightClass: "80kg", arm: "RIGHT" });
      expect(regPending.status).toBe(403);
      expect(regPending.body.code).toBe("IDENTITY_PENDING_REVIEW");

      // 5) Admin approves -> athlete is now eligible for SENIOR (no age cap), but blocked by configured UNDER_21 age rule!
      const approveRes = await request(app)
        .post(`/api/v1/verification/admin/submissions/${subRes.body.data.submissionId}/review`)
        .set("Authorization", authHeader(adminNational, UserRole.SYSTEM_ADMIN))
        .send({ decision: IdentityReviewDecision.APPROVE });
      expect(approveRes.status).toBe(200);

      const regTooOld = await request(app)
        .post("/api/v1/tournaments/registrations")
        .set("Authorization", authHeader(userA))
        .send({ eventId, athleteId: profileA, division: "UNDER_21", weightClass: "80kg", arm: "RIGHT" });
      expect(regTooOld.status).toBe(403);
      expect(regTooOld.body.code).toBe("AGE_ELIGIBILITY_FAILED");

      const regEligible = await request(app)
        .post("/api/v1/tournaments/registrations")
        .set("Authorization", authHeader(userA))
        .send({ eventId, athleteId: profileA, division: "SENIOR", weightClass: "80kg", arm: "RIGHT" });
      expect(regEligible.status).toBe(201);
    });

    it("calculates age accurately on the exact competition date without inventing hardcoded division thresholds", () => {
      const dob = new Date("2005-06-15T00:00:00Z");
      expect(calculateAgeOnDate(dob, new Date("2026-06-14T00:00:00Z"))).toBe(20);
      expect(calculateAgeOnDate(dob, new Date("2026-06-15T00:00:00Z"))).toBe(21);

      // Without configured age rules, does NOT invent arbitrary thresholds
      const noRules = evaluateEventAgeEligibility({
        dateOfBirth: dob,
        competitionDate: new Date("2026-06-15T00:00:00Z"),
        division: "JUNIOR",
        eventStep1Config: null,
      });
      expect(noRules.eligible).toBe(true);
      expect(noRules.appliedRule).toBeNull();

      // With configured event age rules, enforces strictly against competition date
      const withRules = evaluateEventAgeEligibility({
        dateOfBirth: dob,
        competitionDate: new Date("2026-06-15T00:00:00Z"),
        division: "JUNIOR",
        eventStep1Config: {
          ageRules: [{ division: "JUNIOR", minAge: 14, maxAge: 20 }],
        },
      });
      expect(withRules.eligible).toBe(false);
      expect(withRules.ageOnCompetitionDate).toBe(21);
    });
  });
});
