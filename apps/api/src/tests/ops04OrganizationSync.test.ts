import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { generateAccessToken } from "@armsphere/cryptography";
import { UserRole } from "@armsphere/types";
import env from "../config/env.js";
import { TournamentService, resolveAllowedGuestsPerAthlete } from "../services/tournament.js";
import { SyncService } from "../services/sync.js";

const UUID_ORG = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1";
const UUID_ORGANIZER = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1";
const UUID_ATHLETE_USER = "cccccccc-cccc-4ccc-8ccc-ccccccccccc1";
const UUID_ATHLETE_PROFILE = "dddddddd-dddd-4ddd-8ddd-ddddddddddd1";
const UUID_EVENT_SYNC = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee1";

function authHeader(role: UserRole, userId: string) {
  const token = generateAccessToken(
    userId,
    `${userId}@armsphere.pk`,
    role,
    env.JWT_ACCESS_SECRET
  );
  return `Bearer ${token}`;
}

describe("OPS-04: Organization Executive Deck Guest Cap, Org Name & Sync Integrity", () => {
  beforeEach(() => {
    const now = new Date();
    testDbStore.users = [
      {
        id: UUID_ORGANIZER,
        email: "director@armsphere.pk",
        role: UserRole.PROVINCIAL_DIRECTOR,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
        phoneVerifiedAt: now,
      },
      {
        id: UUID_ATHLETE_USER,
        email: "athlete@armsphere.pk",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
        phoneVerifiedAt: now,
      },
    ];

    testDbStore.athleteVerifications = [
      {
        id: "verif-ops04-a",
        athleteId: UUID_ATHLETE_USER,
        status: "VERIFIED",
        verifiedAt: now,
      },
    ];

    testDbStore.athleteProfiles = [
      {
        id: UUID_ATHLETE_PROFILE,
        userId: UUID_ATHLETE_USER,
        displayName: "Zain Butt",
        gender: "MALE",
        leftArmElo: 1410,
        rightArmElo: 1475,
        province: "Punjab",
        clubName: "Rawalpindi Iron",
        isActive: true,
      },
    ];

    testDbStore.organizations = [
      {
        id: UUID_ORG,
        name: "Potohar Armwrestling Federation",
        slug: "potohar-armwrestling",
        ownerUserId: UUID_ORGANIZER,
      },
    ];

    testDbStore.events = [
      {
        id: UUID_EVENT_SYNC,
        name: "Potohar Valley Open",
        organizationId: null,
        organizerId: UUID_ORGANIZER,
        status: "PUBLISHED",
        province: "Punjab",
        city: "Rawalpindi",
        venue: "Liaquat Bagh Arena",
        capacity: 120,
        registrationStart: new Date(Date.now() - 86400000),
        registrationEnd: new Date(Date.now() + 86400000 * 14),
        startDate: new Date(Date.now() + 86400000 * 21),
        endDate: new Date(Date.now() + 86400000 * 22),
        step1Config: {
          organizationName: "Potohar Valley Armwrestling Union",
          spectatorGateConfig: {
            spectatorEnabled: true,
            spectatorAccessMode: "FREE",
            spectatorFeePkr: 0,
            allowedGuestsPerAthlete: 2,
          },
          maxGuestsPerAthlete: 2,
          athleteGuestPassAllowance: 2,
        },
      },
    ];

    testDbStore.eventRegistrations = [];
    testDbStore.pendingActions = [];
    testDbStore.auditLogs = [];
  });

  it("resolveAllowedGuestsPerAthlete respects explicit 0..3 caps and clamps out-of-range values", () => {
    expect(resolveAllowedGuestsPerAthlete({ maxGuestsPerAthlete: 0 })).toBe(0);
    expect(resolveAllowedGuestsPerAthlete({ spectatorGateConfig: { allowedGuestsPerAthlete: 3 } })).toBe(3);
    expect(resolveAllowedGuestsPerAthlete({ athleteGuestPassAllowance: 9 })).toBe(3);
    expect(resolveAllowedGuestsPerAthlete({ maxGuestsPerAthlete: -4 })).toBe(0);
    expect(resolveAllowedGuestsPerAthlete({})).toBe(2);
  });

  it("falls back organizationName cleanly from step1Config in listEvents when DB join org name is missing", async () => {
    const eventsList = await TournamentService.listEvents({});
    const target = eventsList.find((e: any) => e.id === UUID_EVENT_SYNC);
    expect(target).toBeDefined();
    expect(target.organizationName).toBe("Potohar Valley Armwrestling Union");
  });

  it("syncs guest cap 0..3 via PUT/PATCH /tournaments/events/:id and enforces it during athlete registration", async () => {
    // 1. Update cap to 3 guests per competing athlete
    const patchCap3 = await request(app)
      .patch(`/tournaments/events/${UUID_EVENT_SYNC}`)
      .send({
        spectatorGateConfig: {
          spectatorAccessMode: "FREE",
          spectatorFeePkr: 0,
          allowedGuestsPerAthlete: 3,
        },
        maxGuestsPerAthlete: 3,
        athleteGuestPassAllowance: 3,
      })
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, UUID_ORGANIZER));

    expect(patchCap3.status).toBe(200);
    expect(patchCap3.body.maxGuestsPerAthlete).toBe(3);
    expect(patchCap3.body.athleteGuestPassAllowance).toBe(3);
    expect(patchCap3.body.spectatorGateConfig?.allowedGuestsPerAthlete).toBe(3);

    // 2. Register athlete with 3 accompanying guests -> succeeds
    const regWith3Guests = await request(app)
      .post("/tournaments/registrations")
      .send({
        eventId: UUID_EVENT_SYNC,
        athleteId: UUID_ATHLETE_PROFILE,
        division: "SENIOR",
        weightClass: "85KG",
        arm: "RIGHT",
        guestCount: 3,
      })
      .set("Authorization", authHeader(UserRole.ATHLETE, UUID_ATHLETE_USER));

    expect(regWith3Guests.status).toBe(201);
    expect(regWith3Guests.body.guestCount).toBe(3);

    // Clear registration and lower event cap to 0 (No Guests)
    testDbStore.eventRegistrations = [];
    const patchCap0 = await request(app)
      .put(`/tournaments/events/${UUID_EVENT_SYNC}`)
      .send({
        spectatorGateConfig: {
          spectatorAccessMode: "FREE",
          spectatorFeePkr: 0,
          allowedGuestsPerAthlete: 0,
        },
        maxGuestsPerAthlete: 0,
      })
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, UUID_ORGANIZER));

    expect(patchCap0.status).toBe(200);
    expect(patchCap0.body.maxGuestsPerAthlete).toBe(0);
    expect(patchCap0.body.spectatorGateConfig?.allowedGuestsPerAthlete).toBe(0);

    // 3. Attempting to register with 1 guest when organizer cap is 0 -> 400 BadRequest
    const regRejected = await request(app)
      .post("/tournaments/registrations")
      .send({
        eventId: UUID_EVENT_SYNC,
        athleteId: UUID_ATHLETE_PROFILE,
        division: "SENIOR",
        weightClass: "85KG",
        arm: "RIGHT",
        guestCount: 1,
      })
      .set("Authorization", authHeader(UserRole.ATHLETE, UUID_ATHLETE_USER));

    expect(regRejected.status).toBe(400);
    expect(regRejected.body.detail).toMatch(/0|no accompanying guests/i);

    // 4. Lower/set cap to 2 and try 3 -> 400 BadRequest
    await request(app)
      .patch(`/tournaments/events/${UUID_EVENT_SYNC}`)
      .send({ maxGuestsPerAthlete: 2 })
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, UUID_ORGANIZER));

    const regOverCap2 = await request(app)
      .post("/tournaments/registrations")
      .send({
        eventId: UUID_EVENT_SYNC,
        athleteId: UUID_ATHLETE_PROFILE,
        division: "SENIOR",
        weightClass: "85KG",
        arm: "RIGHT",
        guestCount: 3,
      })
      .set("Authorization", authHeader(UserRole.ATHLETE, UUID_ATHLETE_USER));

    expect(regOverCap2.status).toBe(400);
    expect(regOverCap2.body.detail).toMatch(/2/);
  });

  it("SyncService persists UPDATE_SPECTATOR_GATE_CONFIG and UPDATE_SPECTATOR_CONFIG into PostgreSQL event step1Config", async () => {
    await SyncService.queueAction(
      UUID_ORGANIZER,
      "ops04-gate-sync-1",
      "UPDATE_SPECTATOR_GATE_CONFIG",
      {
        eventId: UUID_EVENT_SYNC,
        spectatorEnabled: true,
        spectatorAccessMode: "PAID",
        spectatorFeePkr: 500,
        allowedGuestsPerAthlete: 3,
      }
    );

    const updatedEvent = testDbStore.events.find((e: any) => e.id === UUID_EVENT_SYNC);
    expect(updatedEvent?.step1Config?.maxGuestsPerAthlete).toBe(3);
    expect(updatedEvent?.step1Config?.athleteGuestPassAllowance).toBe(3);
    expect(updatedEvent?.step1Config?.spectatorMode).toBe("PAID");
    expect(updatedEvent?.step1Config?.spectatorTicketPricePkr).toBe(500);
    expect(updatedEvent?.step1Config?.spectatorGateConfig?.allowedGuestsPerAthlete).toBe(3);

    await SyncService.queueAction(
      UUID_ORGANIZER,
      "ops04-gate-sync-2",
      "UPDATE_SPECTATOR_CONFIG",
      {
        eventId: UUID_EVENT_SYNC,
        spectatorAccessMode: "FREE",
        spectatorFeePkr: 0,
        allowedGuestsPerAthlete: 0,
      }
    );

    const updatedZero = testDbStore.events.find((e: any) => e.id === UUID_EVENT_SYNC);
    expect(updatedZero?.step1Config?.maxGuestsPerAthlete).toBe(0);
    expect(updatedZero?.step1Config?.spectatorGateConfig?.allowedGuestsPerAthlete).toBe(0);
  });
});
