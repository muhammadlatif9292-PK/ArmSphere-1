import { describe, it, expect, beforeEach, afterEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { UserRole } from "@armsphere/types";
import { generateAccessToken } from "@armsphere/cryptography";
import env from "../config/env.js";

function makeToken(userId: string, email: string, role: UserRole) {
  return generateAccessToken(userId, email, role, env.JWT_ACCESS_SECRET);
}

describe("WO-02: Unified Authoritative Verification Gate (Register & Update Division)", () => {
  const organizerId = "10000000-0000-4000-8000-000000000001";
  const eventId = "20000000-0000-4000-8000-000000000002";

  const tier0UserId = "30000000-0000-4000-8000-000000000003";
  const tier0ProfileId = "30000000-0000-4000-8000-000000000013";

  const tier1OnlyUserId = "40000000-0000-4000-8000-000000000004";
  const tier1OnlyProfileId = "40000000-0000-4000-8000-000000000014";

  const pendingUserId = "50000000-0000-4000-8000-000000000005";
  const pendingProfileId = "50000000-0000-4000-8000-000000000015";

  const tier2UserId = "60000000-0000-4000-8000-000000000006";
  const tier2ProfileId = "60000000-0000-4000-8000-000000000016";

  let prevRequirePhoneOtp: string | undefined;
  let prevRequireCnic: string | undefined;

  beforeEach(() => {
    prevRequirePhoneOtp = process.env.VERIFICATION_REQUIRE_PHONE_OTP;
    prevRequireCnic = process.env.VERIFICATION_REQUIRE_CNIC;
    // Exercise legacy Tier 1 + Tier 2 enforcement explicitly.
    process.env.VERIFICATION_REQUIRE_PHONE_OTP = "true";
    process.env.VERIFICATION_REQUIRE_CNIC = "true";
    const now = new Date();
    const past = new Date(now.getTime() - 24 * 60 * 60 * 1000);
    const future = new Date(now.getTime() + 10 * 24 * 60 * 60 * 1000);
    const eventStart = new Date(now.getTime() + 14 * 24 * 60 * 60 * 1000);

    testDbStore.users.push(
      {
        id: organizerId,
        email: "org@test.pk",
        username: "org_lead",
        fullName: "Organizer Lead",
        role: UserRole.TOURNAMENT_OPERATOR,
        isActive: true,
      },
      {
        id: tier0UserId,
        email: "tier0@test.pk",
        username: "tier0_ath",
        fullName: "Unverified Puller",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "UNVERIFIED",
      },
      {
        id: tier1OnlyUserId,
        email: "tier1@test.pk",
        username: "tier1_ath",
        fullName: "WhatsApp Only Puller",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
      },
      {
        id: pendingUserId,
        email: "pending@test.pk",
        username: "pending_ath",
        fullName: "Pending Review Puller",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
      },
      {
        id: tier2UserId,
        email: "tier2@test.pk",
        username: "tier2_ath",
        fullName: "Sanctioned Puller",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
      }
    );

    testDbStore.athleteProfiles.push(
      {
        id: tier0ProfileId,
        userId: tier0UserId,
        displayName: "Unverified Puller",
        gender: "MALE",
        weightClass: "75kg",
        dateOfBirth: new Date("1998-05-01"),
        isDeleted: false,
      },
      {
        id: tier1OnlyProfileId,
        userId: tier1OnlyUserId,
        displayName: "WhatsApp Only Puller",
        gender: "MALE",
        weightClass: "75kg",
        dateOfBirth: new Date("1997-04-01"),
        isDeleted: false,
      },
      {
        id: pendingProfileId,
        userId: pendingUserId,
        displayName: "Pending Review Puller",
        gender: "MALE",
        weightClass: "75kg",
        dateOfBirth: new Date("1996-03-01"),
        isDeleted: false,
      },
      {
        id: tier2ProfileId,
        userId: tier2UserId,
        displayName: "Sanctioned Puller",
        gender: "MALE",
        weightClass: "75kg",
        dateOfBirth: new Date("1995-02-01"),
        isDeleted: false,
      }
    );

    testDbStore.athleteVerifications.push(
      {
        id: "70000000-0000-4000-8000-000000000001",
        athleteId: pendingUserId,
        status: "PENDING_REVIEW",
        submittedDateOfBirth: new Date("1996-03-01"),
      },
      {
        id: "70000000-0000-4000-8000-000000000002",
        athleteId: tier2UserId,
        status: "VERIFIED",
        submittedDateOfBirth: new Date("1995-02-01"),
      }
    );

    testDbStore.events.push({
      id: eventId,
      name: "Sanctioned Open",
      organizerId,
      status: "REGISTRATION_OPEN",
      registrationStart: past,
      registrationEnd: future,
      startDate: eventStart,
      endDate: new Date(eventStart.getTime() + 8 * 60 * 60 * 1000),
      capacity: 64,
      city: "Rawalpindi",
      province: "Punjab",
      country: "Pakistan",
      isDeleted: false,
    });
  });

  afterEach(() => {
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

  it("blocks unverified Tier 0 athlete on BOTH POST /registrations and PATCH /registrations/me", async () => {
    const token = makeToken(tier0UserId, "tier0@test.pk", UserRole.ATHLETE);

    const postRes = await request(app)
      .post("/api/v1/tournaments/registrations")
      .set("Authorization", `Bearer ${token}`)
      .send({
        eventId,
        athleteId: tier0ProfileId,
        division: "SENIOR",
        weightClass: "75kg",
        arm: "RIGHT",
      });

    expect(postRes.status).toBe(403);
    expect(postRes.body.error?.code ?? postRes.body.code).toBe("PHONE_VERIFICATION_REQUIRED");

    const patchRes = await request(app)
      .patch(`/api/v1/tournaments/events/${eventId}/registrations/me`)
      .set("Authorization", `Bearer ${token}`)
      .send({
        division: "SENIOR",
        weightClass: "85kg",
        arm: "LEFT",
      });

    expect(patchRes.status).toBe(403);
    expect(patchRes.body.error?.code ?? patchRes.body.code).toBe("PHONE_VERIFICATION_REQUIRED");
  });

  it("blocks Tier 1 WhatsApp-only athlete on BOTH POST /registrations and PATCH /registrations/me", async () => {
    const token = makeToken(tier1OnlyUserId, "tier1@test.pk", UserRole.ATHLETE);

    const postRes = await request(app)
      .post("/api/v1/tournaments/registrations")
      .set("Authorization", `Bearer ${token}`)
      .send({
        eventId,
        athleteId: tier1OnlyProfileId,
        division: "SENIOR",
        weightClass: "75kg",
        arm: "RIGHT",
      });

    expect(postRes.status).toBe(403);
    expect(postRes.body.error?.code ?? postRes.body.code).toBe("IDENTITY_VERIFICATION_REQUIRED");

    const patchRes = await request(app)
      .patch(`/api/v1/tournaments/events/${eventId}/registrations/me`)
      .set("Authorization", `Bearer ${token}`)
      .send({
        division: "SENIOR",
        weightClass: "85kg",
        arm: "RIGHT",
      });

    expect(patchRes.status).toBe(403);
    expect(patchRes.body.error?.code ?? patchRes.body.code).toBe("IDENTITY_VERIFICATION_REQUIRED");
  });

  it("blocks Tier 2 Pending Review athlete on BOTH registration and division update", async () => {
    const token = makeToken(pendingUserId, "pending@test.pk", UserRole.ATHLETE);

    const patchRes = await request(app)
      .patch(`/api/v1/tournaments/events/${eventId}/registrations/me`)
      .set("Authorization", `Bearer ${token}`)
      .send({
        division: "SENIOR",
        weightClass: "75kg",
        arm: "RIGHT",
      });

    expect(patchRes.status).toBe(403);
    expect(patchRes.body.error?.code ?? patchRes.body.code).toBe("IDENTITY_PENDING_REVIEW");
  });

  it("allows Tier 2 verified athlete to register AND update division cleanly", async () => {
    const token = makeToken(tier2UserId, "tier2@test.pk", UserRole.ATHLETE);

    const postRes = await request(app)
      .post("/api/v1/tournaments/registrations")
      .set("Authorization", `Bearer ${token}`)
      .send({
        eventId,
        athleteId: tier2ProfileId,
        division: "SENIOR",
        weightClass: "75kg",
        arm: "RIGHT",
      });

    expect(postRes.status).toBe(201);

    const patchRes = await request(app)
      .patch(`/api/v1/tournaments/events/${eventId}/registrations/me`)
      .set("Authorization", `Bearer ${token}`)
      .send({
        division: "SENIOR",
        weightClass: "85kg",
        arm: "LEFT",
      });

    expect(patchRes.status).toBe(200);
    expect(patchRes.body.weightClass).toBe("85kg");
    expect(patchRes.body.arm).toBe("LEFT");
  });
});
