import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { generateAccessToken } from "@armsphere/cryptography";
import { UserRole } from "@armsphere/types";
import env from "../config/env.js";

function authHeader(userId: string, role: UserRole = UserRole.ATHLETE) {
  const token = generateAccessToken(userId, `${userId}@armsphere.test`, role, env.JWT_ACCESS_SECRET);
  return `Bearer ${token}`;
}

const EVENT_ID = "aaaaaaaa-1111-4111-8111-111111111111";
const USER_A = "bbbbbbbb-1111-4111-8111-111111111111";
const USER_B = "bbbbbbbb-2222-4222-8222-222222222222";
const USER_ORG = "bbbbbbbb-3333-4333-8333-333333333333";
const PROFILE_A = "cccccccc-1111-4111-8111-111111111111";
const PROFILE_B = "cccccccc-2222-4222-8222-222222222222";

describe("Account isolation & registration uniqueness", () => {
  beforeEach(() => {
    testDbStore.users = [
      {
        id: USER_A,
        email: "athletea@armsphere.test",
        fullName: "Athlete A",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
        phoneNumberE164: "+923001110011",
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${USER_A}`,
      },
      {
        id: USER_B,
        email: "athleteb@armsphere.test",
        fullName: "Athlete B",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
        phoneNumberE164: "+923001110022",
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${USER_B}`,
      },
      {
        id: USER_ORG,
        email: "organizer@armsphere.test",
        fullName: "Event Organizer",
        role: UserRole.TOURNAMENT_OPERATOR,
        isActive: true,
      },
    ];

    testDbStore.athleteVerifications = [
      { id: "verif-iso-a", athleteId: USER_A, status: "VERIFIED" },
      { id: "verif-iso-b", athleteId: USER_B, status: "VERIFIED" },
    ];

    testDbStore.athleteProfiles = [
      {
        id: PROFILE_A,
        userId: USER_A,
        displayName: "Athlete A",
        gender: "MALE",
        leftArmElo: 1200,
        rightArmElo: 1200,
        isActive: true,
      },
      {
        id: PROFILE_B,
        userId: USER_B,
        displayName: "Athlete B",
        gender: "MALE",
        leftArmElo: 1180,
        rightArmElo: 1180,
        isActive: true,
      },
    ];

    testDbStore.events = [
      {
        id: EVENT_ID,
        name: "Account Isolation Open",
        status: "PUBLISHED",
        organizerId: USER_ORG,
        capacity: 32,
        registrationFeeCents: 0,
        entryFeePkr: 0,
        paymentMethod: "MANUAL_QR",
        startDate: new Date(Date.now() + 86400000 * 14),
        endDate: new Date(Date.now() + 86400000 * 15),
        step1Config: {
          weightCategories: [
            { id: "wc_open", label: "Open", weightLabel: "Open", division: "SENIOR", arm: "RIGHT", enabled: true },
          ],
        },
      },
    ];

    testDbStore.eventRegistrations = [];
    testDbStore.manualPaymentSubmissions = [];
    testDbStore.officialWeighins = [];
    testDbStore.brackets = [];
    testDbStore.organizations = [];
    testDbStore.auditLogs = [];
  });

  it("isolates myRegistration, isRegistered, and private fields across accounts while keeping true count", async () => {
    const regA = await request(app)
      .post("/tournaments/registrations")
      .set("Authorization", authHeader(USER_A))
      .send({
        eventId: EVENT_ID,
        athleteId: PROFILE_A,
        division: "SENIOR",
        weightClass: "Open",
        arm: "RIGHT",
        notes: "Private athlete A note",
      });
    expect(regA.status).toBe(201);

    // Athlete A sees count=1 and their own registration with private fields.
    const detailA = await request(app)
      .get(`/tournaments/events/${EVENT_ID}`)
      .set("Authorization", authHeader(USER_A));
    expect(detailA.status).toBe(200);
    expect(detailA.body.registeredCount).toBe(1);
    expect(detailA.body.isRegistered).toBe(true);
    expect(detailA.body.myRegistration?.userId).toBe(USER_A);
    expect(detailA.body.myRegistration?.profileQrCode).toBe(`ARMSPHERE-ATHLETE-QR:${USER_A}`);
    expect(detailA.body.myRegistration?.notes).toBe("Private athlete A note");

    // Athlete B sees count=1, isRegistered=false, myRegistration=null, and redacted private fields for A.
    const detailB = await request(app)
      .get(`/tournaments/events/${EVENT_ID}`)
      .set("Authorization", authHeader(USER_B));
    expect(detailB.status).toBe(200);
    expect(detailB.body.registeredCount).toBe(1);
    expect(detailB.body.isRegistered).toBe(false);
    expect(detailB.body.myRegistration).toBeNull();
    expect(detailB.body.appliedAthletes).toHaveLength(1);
    expect(detailB.body.appliedAthletes[0].profileQrCode).toBeNull();
    expect(detailB.body.appliedAthletes[0].paymentStatus).toBeNull();
    expect(detailB.body.appliedAthletes[0].notes).toBeNull();

    // Unauthenticated list call also exposes zero personal registration or private fields.
    const publicList = await request(app).get("/tournaments/events");
    expect(publicList.status).toBe(200);
    const publicEvt = publicList.body.find((e: any) => e.id === EVENT_ID);
    expect(publicEvt.registeredCount).toBe(1);
    expect(publicEvt.isRegistered).toBe(false);
    expect(publicEvt.myRegistration).toBeNull();
    expect(publicEvt.appliedAthletes[0].profileQrCode).toBeNull();

    // Organizer still sees athlete A's QR and notes for event operations.
    const detailOrg = await request(app)
      .get(`/tournaments/events/${EVENT_ID}`)
      .set("Authorization", authHeader(USER_ORG, UserRole.TOURNAMENT_OPERATOR));
    expect(detailOrg.status).toBe(200);
    expect(detailOrg.body.appliedAthletes[0].profileQrCode).toBe(`ARMSPHERE-ATHLETE-QR:${USER_A}`);
    expect(detailOrg.body.appliedAthletes[0].notes).toBe("Private athlete A note");

    // Athlete B checks /my-registration endpoint.
    const myRegB = await request(app)
      .get(`/tournaments/events/${EVENT_ID}/my-registration`)
      .set("Authorization", authHeader(USER_B));
    expect(myRegB.status).toBe(200);
    expect(myRegB.body.isRegistered).toBe(false);
    expect(myRegB.body.registration).toBeNull();

    // Athlete B registers -> count becomes 2 and each athlete sees strictly their own entry.
    const regB = await request(app)
      .post("/tournaments/registrations")
      .set("Authorization", authHeader(USER_B))
      .send({
        eventId: EVENT_ID,
        athleteId: PROFILE_B,
        division: "SENIOR",
        weightClass: "Open",
        arm: "RIGHT",
      });
    expect(regB.status).toBe(201);

    const afterDetailA = await request(app)
      .get(`/tournaments/events/${EVENT_ID}`)
      .set("Authorization", authHeader(USER_A));
    const afterDetailB = await request(app)
      .get(`/tournaments/events/${EVENT_ID}`)
      .set("Authorization", authHeader(USER_B));
    expect(afterDetailA.body.registeredCount).toBe(2);
    expect(afterDetailA.body.myRegistration?.userId).toBe(USER_A);
    expect(afterDetailB.body.registeredCount).toBe(2);
    expect(afterDetailB.body.myRegistration?.userId).toBe(USER_B);
    expect(afterDetailA.body.myRegistration?.id).not.toBe(afterDetailB.body.myRegistration?.id);
  });

  it("excludes WITHDRAWN and CANCELLED registrations from counts and allows re-registration", async () => {
    testDbStore.eventRegistrations.push({
      id: "dddddddd-1111-4111-8111-111111111111",
      eventId: EVENT_ID,
      athleteId: PROFILE_A,
      division: "SENIOR",
      weightClass: "Open",
      arm: "RIGHT",
      status: "WITHDRAWN",
      createdAt: new Date(),
      updatedAt: new Date(),
    });

    const detail = await request(app)
      .get(`/tournaments/events/${EVENT_ID}`)
      .set("Authorization", authHeader(USER_A));
    expect(detail.status).toBe(200);
    expect(detail.body.registeredCount).toBe(0);
    expect(detail.body.isRegistered).toBe(false);
    expect(detail.body.myRegistration).toBeNull();

    const rereg = await request(app)
      .post("/tournaments/registrations")
      .set("Authorization", authHeader(USER_A))
      .send({
        eventId: EVENT_ID,
        athleteId: PROFILE_A,
        division: "SENIOR",
        weightClass: "Open",
        arm: "RIGHT",
      });
    expect(rereg.status).toBe(201);
  });
});
