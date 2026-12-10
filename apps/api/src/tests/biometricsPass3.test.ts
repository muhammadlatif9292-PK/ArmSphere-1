import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import {
  UserRole,
  BiometricsVerificationStatus,
  BiometricsSource,
} from "@armsphere/types";
import { generateAccessToken } from "@armsphere/cryptography";
import env from "../config/env.js";
import { SyncService } from "../services/sync.js";

describe("Pass 3: Physical Biometrics, Tale of the Tape & Official Weigh-In Integration", () => {
  const athlete1UserId = "11111111-1111-1111-1111-111111111111";
  const athlete1ProfileId = "11111111-2222-3333-4444-555555555551";

  const athlete2UserId = "22222222-2222-2222-2222-222222222222";
  const athlete2ProfileId = "22222222-3333-4444-5555-666666666662";

  const refereeUserId = "99999999-9999-9999-9999-999999999999";
  const refereeProfileId = "99999999-8888-7777-6666-555555555559";

  const adminUserId = "55555555-5555-5555-5555-555555555555";
  const eventId = "77777777-7777-7777-7777-777777777777";
  const club1Id = "88888888-8888-8888-8888-888888888881";
  const club2Id = "88888888-8888-8888-8888-888888888882";

  let athlete1Token: string;
  let athlete2Token: string;
  let refereeToken: string;
  let adminToken: string;

  beforeEach(() => {
    testDbStore.users.push(
      {
        id: athlete1UserId,
        email: "athlete1@armsphere.com",
        username: "athlete1",
        role: UserRole.ATHLETE,
        fullName: "Hamza Puller",
        isActive: true,
      },
      {
        id: athlete2UserId,
        email: "athlete2@armsphere.com",
        username: "athlete2",
        role: UserRole.ATHLETE,
        fullName: "Bilal Titan",
        isActive: true,
      },
      {
        id: refereeUserId,
        email: "referee@armsphere.com",
        username: "chief_referee",
        role: UserRole.REFEREE,
        fullName: "Tariq Chief Referee",
        isActive: true,
      },
      {
        id: adminUserId,
        email: "admin@armsphere.com",
        username: "sys_admin",
        role: UserRole.SYSTEM_ADMIN,
        fullName: "ArmSphere Admin",
        isActive: true,
      }
    );

    testDbStore.athleteProfiles.push(
      {
        id: athlete1ProfileId,
        userId: athlete1UserId,
        displayName: "Hamza Puller",
        province: "Punjab",
        city: "Lahore",
        clubId: club1Id,
        handedness: "RIGHT",
        dominantArm: "RIGHT",
        weightClass: "85kg",
        weight: 84.5,
        height: 182,
        reach: 188,
        profileVisibility: "PUBLIC",
        isSearchable: true,
        isDeleted: false,
      },
      {
        id: athlete2ProfileId,
        userId: athlete2UserId,
        displayName: "Bilal Titan",
        province: "Sindh",
        city: "Karachi",
        clubId: club2Id,
        handedness: "LEFT",
        dominantArm: "LEFT",
        weightClass: "95kg",
        weight: 93.0,
        height: 186,
        reach: 194,
        profileVisibility: "PUBLIC",
        isSearchable: true,
        isDeleted: false,
      },
      {
        id: refereeProfileId,
        userId: refereeUserId,
        displayName: "Tariq Referee",
        province: "Punjab",
        city: "Rawalpindi",
        handedness: "RIGHT",
        dominantArm: "RIGHT",
        weightClass: "95kg",
        profileVisibility: "PUBLIC",
        isSearchable: true,
        isDeleted: false,
      }
    );

    testDbStore.events.push({
      id: eventId,
      title: "Rawalpindi National Open 2026",
      province: "Punjab",
      city: "Rawalpindi",
      startDate: new Date("2026-12-20T10:00:00Z"),
      endDate: new Date("2026-12-21T18:00:00Z"),
      status: "ACTIVE",
      organizerId: adminUserId,
    });

    athlete1Token = `Bearer ${generateAccessToken(
      athlete1UserId,
      "athlete1@armsphere.com",
      UserRole.ATHLETE,
      env.JWT_ACCESS_SECRET
    )}`;
    athlete2Token = `Bearer ${generateAccessToken(
      athlete2UserId,
      "athlete2@armsphere.com",
      UserRole.ATHLETE,
      env.JWT_ACCESS_SECRET
    )}`;
    refereeToken = `Bearer ${generateAccessToken(
      refereeUserId,
      "referee@armsphere.com",
      UserRole.REFEREE,
      env.JWT_ACCESS_SECRET
    )}`;
    adminToken = `Bearer ${generateAccessToken(
      adminUserId,
      "admin@armsphere.com",
      UserRole.SYSTEM_ADMIN,
      env.JWT_ACCESS_SECRET
    )}`;
  });

  describe("1–5. All Six Physical Biometric Fields, Distinct Hand Length vs Width & Null Preservation", () => {
    it("saves all six canonical fields in cm and maps each field 1:1 without aliasing handLength and handWidth", async () => {
      const payload = {
        forearmCircumference: 36.4,
        bicepCircumference: 44.2,
        handLength: 21.3,
        handWidth: 10.4,
        palmLength: 12.1,
        armSpan: 191.5,
      };

      const saveRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send(payload);

      expect(saveRes.status).toBe(200);
      expect(saveRes.body.success).toBe(true);
      expect(saveRes.body.data).toMatchObject({
        forearmCircumference: 36.4,
        bicepCircumference: 44.2,
        handLength: 21.3,
        handWidth: 10.4,
        palmLength: 12.1,
        armSpan: 191.5,
        canonicalUnit: "cm",
        verificationStatus: BiometricsVerificationStatus.SELF_REPORTED,
        measurementSource: BiometricsSource.SELF_REPORTED,
        version: 1,
      });

      // Verify profile fetch returns all six distinct fields
      const profileRes = await request(app)
        .get("/athletes/me")
        .set("Authorization", athlete1Token);

      expect(profileRes.status).toBe(200);
      expect(profileRes.body.data.biometrics).toMatchObject({
        forearmCircumference: 36.4,
        bicepCircumference: 44.2,
        handLength: 21.3,
        handWidth: 10.4,
        palmLength: 12.1,
        armSpan: 191.5,
      });
    });

    it("keeps handLength and handWidth completely independent when updating only one of them", async () => {
      await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          handLength: 20.8,
          handWidth: 9.7,
        });

      // Update only handWidth; handLength must remain 20.8
      const updateWidthRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          handWidth: 10.2,
        });

      expect(updateWidthRes.status).toBe(200);
      expect(updateWidthRes.body.data.handLength).toBe(20.8);
      expect(updateWidthRes.body.data.handWidth).toBe(10.2);

      // Update only handLength; handWidth must remain 10.2
      const updateLengthRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          handLength: 21.5,
        });

      expect(updateLengthRes.status).toBe(200);
      expect(updateLengthRes.body.data.handLength).toBe(21.5);
      expect(updateLengthRes.body.data.handWidth).toBe(10.2);
    });

    it("preserves null for unsupplied fields and allows clearing a field back to null without inventing zero values", async () => {
      // Save only forearmCircumference and palmLength
      const firstRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 35.0,
          palmLength: 11.5,
        });

      expect(firstRes.status).toBe(200);
      expect(firstRes.body.data.forearmCircumference).toBe(35);
      expect(firstRes.body.data.palmLength).toBe(11.5);
      expect(firstRes.body.data.bicepCircumference).toBeNull();
      expect(firstRes.body.data.handLength).toBeNull();
      expect(firstRes.body.data.handWidth).toBeNull();
      expect(firstRes.body.data.armSpan).toBeNull();

      // Explicitly clear palmLength to null
      const clearRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          palmLength: null,
        });

      expect(clearRes.status).toBe(200);
      expect(clearRes.body.data.forearmCircumference).toBe(35);
      expect(clearRes.body.data.palmLength).toBeNull();
    });
  });

  describe("6. Input Validation & Rejection of Legacy Unsupported Weight Payload", () => {
    it("rejects zero, negative, and out-of-range measurements with 400", async () => {
      const zeroRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({ forearmCircumference: 0 });
      expect(zeroRes.status).toBe(400);

      const negativeRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({ handLength: -5 });
      expect(negativeRes.status).toBe(400);

      const unrealisticRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({ handWidth: 95 }); // Max for handWidth is 20 cm
      expect(unrealisticRes.status).toBe(400);
    });

    it("rejects legacy unsupported 'weight' field on /athletes/biometrics with 400", async () => {
      const legacyWeightRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({ weight: 88.5 });

      expect(legacyWeightRes.status).toBe(400);
    });
  });

  describe("7–8. Offline Queue Sync, Idempotency Deduplication & Version Conflict Handling", () => {
    it("deduplicates repeated requests sharing the same idempotencyKey without creating duplicate history rows", async () => {
      const idempotencyKey = "bio-idem-key-001";
      const payload = {
        forearmCircumference: 37.5,
        bicepCircumference: 45.0,
        idempotencyKey,
      };

      const firstRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send(payload);
      expect(firstRes.status).toBe(200);
      expect(firstRes.body.data.version).toBe(1);

      const historyCountAfterFirst = testDbStore.athleteBiometricHistory.length;
      expect(historyCountAfterFirst).toBe(2);

      // Replay the exact same idempotencyKey
      const replayRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send(payload);
      expect(replayRes.status).toBe(200);
      expect(replayRes.body.data.idempotentReplay).toBe(true);
      expect(replayRes.body.data.version).toBe(1);
      expect(testDbStore.athleteBiometricHistory.length).toBe(
        historyCountAfterFirst
      );
    });

    it("processes queued UPDATE_BIOMETRICS actions through SyncService.queueAction", async () => {
      const queuedAction = await SyncService.queueAction(
        athlete1UserId,
        "offline-sync-bio-101",
        "UPDATE_BIOMETRICS",
        {
          forearmCircumference: 38.2,
          handLength: 21.0,
          handWidth: 10.1,
        }
      );

      expect(queuedAction.actionType).toBe("UPDATE_BIOMETRICS");
      const processedRow = testDbStore.pendingActions.find(
        (a) => a.id === queuedAction.id
      );
      expect(processedRow?.status).toBe("COMPLETED");

      const profileRes = await request(app)
        .get("/athletes/me")
        .set("Authorization", athlete1Token);
      expect(profileRes.status).toBe(200);
      expect(profileRes.body.data.biometrics).toMatchObject({
        forearmCircumference: 38.2,
        handLength: 21.0,
        handWidth: 10.1,
      });
    });

    it("returns 409 BIOMETRICS_VERSION_CONFLICT when expectedVersion or clientUpdatedAt is stale", async () => {
      // Initial version 1
      await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 36.0,
        });

      // Second update advances version to 2
      await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 37.0,
        });

      // Stale client still expects version 1 -> 409 Conflict
      const conflictRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 34.5,
          expectedVersion: 1,
        });

      expect(conflictRes.status).toBe(409);
      expect(conflictRes.body.code).toBe("BIOMETRICS_VERSION_CONFLICT");
      expect(
        conflictRes.body.details.serverBiometrics.forearmCircumference
      ).toBe(37.0);
      expect(conflictRes.body.details.serverBiometrics.version).toBe(2);

      // Server value must not have been overwritten
      const stored = testDbStore.athleteBiometrics.find(
        (b) => b.athleteId === athlete1UserId
      );
      expect(stored?.forearmCircumference).toBe(37.0);
    });
  });

  describe("9–11. Audit History, Self-Reported vs Officially Verified Status & RBAC Enforcement", () => {
    it("records per-field history entries with previous/new values, canonical unit, source, and updating user", async () => {
      await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 35.5,
          handLength: 20.2,
        });

      await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 36.5,
        });

      const historyRes = await request(app)
        .get("/athletes/me/biometrics/history")
        .set("Authorization", athlete1Token);

      expect(historyRes.status).toBe(200);
      expect(historyRes.body.data.length).toBe(3);

      const forearmUpdateEntry = historyRes.body.data.find(
        (h: any) =>
          h.fieldName === "forearmCircumference" && h.previousValue === 35.5
      );
      expect(forearmUpdateEntry).toBeDefined();
      expect(forearmUpdateEntry).toMatchObject({
        athleteId: athlete1UserId,
        fieldName: "forearmCircumference",
        previousValue: 35.5,
        newValue: 36.5,
        canonicalUnit: "cm",
        source: BiometricsSource.SELF_REPORTED,
        verificationStatus: BiometricsVerificationStatus.SELF_REPORTED,
        updatedBy: athlete1UserId,
      });

      // Enforces GYM_ONLY privacy on history endpoint
      const p1 = testDbStore.athleteProfiles.find(
        (p) => p.id === athlete1ProfileId
      );
      p1.profileVisibility = "GYM_ONLY";

      const crossClubHistoryRes = await request(app)
        .get(`/athletes/${athlete1ProfileId}/biometrics/history`)
        .set("Authorization", athlete2Token);
      expect(crossClubHistoryRes.status).toBe(403);
    });

    it("allows an authorized Referee to officially verify measurements and resets to SELF_REPORTED if the athlete later self-edits", async () => {
      // Athlete self-reports initial measurements
      await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 36.0,
          bicepCircumference: 43.0,
          handLength: 20.5,
          handWidth: 9.8,
        });

      // Referee certifies official tape measurements
      const verifyRes = await request(app)
        .post(`/athletes/${athlete1ProfileId}/biometrics/verify`)
        .set("Authorization", refereeToken)
        .send({
          forearmCircumference: 35.8,
          bicepCircumference: 42.9,
          handLength: 20.5,
          handWidth: 9.8,
          palmLength: 11.8,
          armSpan: 189.0,
          eventId,
        });

      expect(verifyRes.status).toBe(200);
      expect(verifyRes.body.data).toMatchObject({
        forearmCircumference: 35.8,
        bicepCircumference: 42.9,
        handLength: 20.5,
        handWidth: 9.8,
        palmLength: 11.8,
        armSpan: 189.0,
        verificationStatus: BiometricsVerificationStatus.OFFICIALLY_VERIFIED,
        measurementSource: BiometricsSource.OFFICIAL_MEASUREMENT,
        verifiedBy: refereeUserId,
        verifiedEventId: eventId,
      });

      // Athlete self-edits forearmCircumference -> status resets to SELF_REPORTED
      const selfEditRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 37.0,
        });

      expect(selfEditRes.status).toBe(200);
      expect(selfEditRes.body.data.verificationStatus).toBe(
        BiometricsVerificationStatus.SELF_REPORTED
      );
      expect(selfEditRes.body.data.measurementSource).toBe(
        BiometricsSource.SELF_REPORTED
      );
      expect(selfEditRes.body.data.verifiedBy).toBeNull();
    });

    it("forbids ordinary athletes from setting official verification flags or calling the official verify endpoint (403)", async () => {
      // 1. Athlete tries to spoof verificationStatus in POST /athletes/biometrics
      const spoofRes = await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 40.0,
          verificationStatus: "OFFICIALLY_VERIFIED",
        });
      expect(spoofRes.status).toBe(403);

      // 2. Athlete tries to call POST /athletes/:id/biometrics/verify
      const unauthorizedVerifyRes = await request(app)
        .post(`/athletes/${athlete2ProfileId}/biometrics/verify`)
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 39.0,
        });
      expect(unauthorizedVerifyRes.status).toBe(403);

      // 3. Referee tries to officially verify their own athlete profile -> 403
      const selfVerifyRes = await request(app)
        .post(`/athletes/${refereeProfileId}/biometrics/verify`)
        .set("Authorization", refereeToken)
        .send({
          forearmCircumference: 41.0,
        });
      expect(selfVerifyRes.status).toBe(403);
      expect(selfVerifyRes.body.code).toBe("SELF_VERIFICATION_FORBIDDEN");
    });
  });

  describe("12. Stage 04 Official Weigh-In Separation from Anthropometric Measurements", () => {
    it("records event-scoped official weigh-in in kg for authorized officials without altering anthropometric verificationStatus", async () => {
      const registrationId = "66666666-6666-6666-6666-666666666666";
      testDbStore.eventRegistrations.push({
        id: registrationId,
        eventId,
        athleteId: athlete1ProfileId,
        weightClass: "85kg",
        division: "SENIOR",
        arm: "RIGHT",
        status: "APPROVED",
        createdAt: new Date(),
      });

      // Athlete saves self-reported anthropometric measurements
      await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 36.2,
          handLength: 20.6,
          handWidth: 9.9,
        });

      // Unauthorized athlete attempting to record an official weigh-in receives 403
      const forbiddenWeighIn = await request(app)
        .post("/tournaments/weighins")
        .set("Authorization", athlete1Token)
        .send({
          registrationId,
          weight: 84.2,
        });
      expect(forbiddenWeighIn.status).toBe(403);

      // Seed active referee certification for refereeUserId
      testDbStore.refereeCertifications.push({
        id: "77777777-8888-9999-0000-111111111111",
        userId: refereeUserId,
        certificationLevel: "NATIONAL_CHIEF_REFEREE",
        issuingBody: "Pakistan Armwrestling Federation",
        status: "ACTIVE",
        issuedAt: new Date("2025-01-01T00:00:00Z"),
        expiresAt: new Date("2029-01-01T00:00:00Z"),
      });

      // Authorized Referee records Stage 04 official weigh-in
      const weighInRes = await request(app)
        .post("/tournaments/weighins")
        .set("Authorization", refereeToken)
        .send({
          registrationId,
          weight: 84.2,
        });

      expect(weighInRes.status).toBe(201);
      expect(weighInRes.body).toMatchObject({
        registrationId,
        eventId,
        athleteId: athlete1ProfileId,
        weight: 84.2,
        unit: "kg",
        status: "PASSED",
        certifiedBy: refereeUserId,
      });

      // Fetch athlete profile: latestOfficialWeighIn is present with event metadata,
      // while biometrics.verificationStatus remains SELF_REPORTED!
      const profileRes = await request(app)
        .get(`/athletes/${athlete1ProfileId}`)
        .set("Authorization", athlete1Token);

      expect(profileRes.status).toBe(200);
      expect(profileRes.body.data.biometrics.verificationStatus).toBe(
        BiometricsVerificationStatus.SELF_REPORTED
      );
      expect(profileRes.body.data.latestOfficialWeighIn).toMatchObject({
        eventId,
        eventTitle: "Rawalpindi National Open 2026",
        weight: 84.2,
        unit: "kg",
        status: "PASSED",
        certifiedBy: refereeUserId,
        officialName: "Tariq Chief Referee",
      });
    });
  });

  describe("13. Head-to-Head Comparison (/athletes/compare) Accuracy", () => {
    it("compares all six corresponding fields accurately and preserves null when a measurement is not set", async () => {
      // Athlete 1 has all 6 fields set
      await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete1Token)
        .send({
          forearmCircumference: 37.0,
          bicepCircumference: 44.5,
          handLength: 21.2,
          handWidth: 10.3,
          palmLength: 12.0,
          armSpan: 190.0,
        });

      // Athlete 2 only sets forearmCircumference and handWidth (handLength is null!)
      await request(app)
        .post("/athletes/biometrics")
        .set("Authorization", athlete2Token)
        .send({
          forearmCircumference: 39.0,
          handWidth: 10.8,
        });

      const cmpRes = await request(app)
        .get(
          `/athletes/compare?athlete1Id=${athlete1ProfileId}&athlete2Id=${athlete2ProfileId}`
        )
        .set("Authorization", athlete1Token);

      expect(cmpRes.status).toBe(200);
      const a1Bio = cmpRes.body.data.athlete1.biometrics;
      const a2Bio = cmpRes.body.data.athlete2.biometrics;

      expect(a1Bio).toMatchObject({
        forearmCircumference: 37.0,
        bicepCircumference: 44.5,
        handLength: 21.2,
        handWidth: 10.3,
        palmLength: 12.0,
        armSpan: 190.0,
      });

      // Athlete 2's handLength must be null (NOT aliased to handWidth 10.8 and NOT 0)
      expect(a2Bio.forearmCircumference).toBe(39.0);
      expect(a2Bio.handWidth).toBe(10.8);
      expect(a2Bio.handLength).toBeNull();
      expect(a2Bio.bicepCircumference).toBeNull();
      expect(a2Bio.palmLength).toBeNull();
      expect(a2Bio.armSpan).toBeNull();
    });
  });
});
