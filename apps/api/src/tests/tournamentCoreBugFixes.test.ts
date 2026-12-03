import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { generateAccessToken } from "@armsphere/cryptography";
import { UserRole } from "@armsphere/types";
import { TournamentService } from "../services/tournament.js";
import env from "../config/env.js";

const UUID_ORG = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1";
const UUID_DIRECTOR = "00000000-0000-0000-0000-000000000101";
const UUID_REF_1 = "00000000-0000-0000-0000-000000000201";
const UUID_REF_2 = "00000000-0000-0000-0000-000000000202";
const UUID_USER_A = "00000000-0000-0000-0000-000000000301";
const UUID_USER_B = "00000000-0000-0000-0000-000000000302";
const UUID_ATHLETE_A = "00000000-0000-0000-0000-000000000401";
const UUID_ATHLETE_B = "00000000-0000-0000-0000-000000000402";
const UUID_CLUB_LAHORE = "00000000-0000-0000-0000-000000000501";
const UUID_BRACKET_SOLO = "33333333-3333-3333-3333-999999999991";

function authHeader(role: UserRole, userId: string) {
  const token = generateAccessToken(userId, "test@armsphere.com", role, env.JWT_ACCESS_SECRET);
  return `Bearer ${token}`;
}

describe("Master Directive Part 1: Stage 01 Referee Persistence, Real DB Stats & Strict Division Sync", () => {
  beforeEach(() => {
    testDbStore.organizations = [
      {
        id: UUID_ORG,
        name: "Pakistan Armwrestling Federation",
        slug: "paf",
        country: "Pakistan",
        province: "Punjab",
        city: "Lahore",
        status: "APPROVED",
      },
    ];

    testDbStore.users = [
      {
        id: UUID_DIRECTOR,
        email: "director@armsphere.com",
        fullName: "Host Director",
        role: UserRole.PROVINCIAL_DIRECTOR,
        province: "Punjab",
        regionalCoverage: "Punjab",
      },
      {
        id: UUID_REF_1,
        email: "ref1@armsphere.com",
        fullName: "Kamran Official",
        role: UserRole.REFEREE,
        city: "Lahore",
        province: "Punjab",
      },
      {
        id: UUID_REF_2,
        email: "ref2@armsphere.com",
        fullName: "Bilal Referee",
        role: UserRole.REFEREE,
        city: "Karachi",
        province: "Sindh",
      },
      {
        id: UUID_USER_A,
        email: "athlete.a@armsphere.com",
        fullName: "Usman Tariq",
        role: UserRole.ATHLETE,
        city: "Lahore",
      },
      {
        id: UUID_USER_B,
        email: "athlete.b@armsphere.com",
        fullName: "Saad Unaffiliated",
        role: UserRole.ATHLETE,
        city: "Islamabad",
      },
    ];

    testDbStore.athleteClubs = [
      {
        id: UUID_CLUB_LAHORE,
        name: "Lahore Iron",
        city: "Lahore",
        province: "Punjab",
        country: "Pakistan",
      },
    ];

    testDbStore.athleteProfiles = [
      {
        id: "ref-profile-1",
        userId: UUID_REF_1,
        displayName: "Kamran Official",
        city: "Lahore",
        province: "Punjab",
        leftArmElo: 1090,
        rightArmElo: 1140,
        isActive: true,
      },
      {
        id: "ref-profile-2",
        userId: UUID_REF_2,
        displayName: "Bilal Referee",
        city: "Karachi",
        province: "Sindh",
        leftArmElo: 1030,
        rightArmElo: 1085,
        isActive: true,
      },
      {
        id: UUID_ATHLETE_A,
        userId: UUID_USER_A,
        displayName: "Usman Tariq",
        gender: "MALE",
        city: "Lahore",
        province: "Punjab",
        clubId: UUID_CLUB_LAHORE,
        weightClass: "-85kg",
        leftArmElo: 1040,
        rightArmElo: 1120,
        isActive: true,
      },
      {
        id: UUID_ATHLETE_B,
        userId: UUID_USER_B,
        displayName: "Saad Unaffiliated",
        gender: "MALE",
        city: "Islamabad",
        province: "ICT",
        clubId: null,
        weightClass: "-80kg",
        leftArmElo: 1000,
        rightArmElo: 1000,
        isActive: true,
      },
    ];

    testDbStore.communityPosts = [
      {
        id: "post-pr-1",
        athleteId: UUID_ATHLETE_A,
        title: "Pronation Lift PR",
        weightKg: "44.5",
        isDeleted: false,
        createdAt: new Date(),
      },
      {
        id: "post-pr-2",
        athleteId: UUID_ATHLETE_A,
        title: "Warmup Lift",
        weightKg: "32.0",
        isDeleted: false,
        createdAt: new Date(),
      },
    ];
  });

  // =========================================================================
  // FIX 4: STAGE 01 REFEREE PERSISTENCE ROUND-TRIP
  // =========================================================================
  it("persists Stage 01 referees in events.step1Config and returns hydrated referees from single-event and organization endpoints", async () => {
    const createRes = await request(app)
      .post("/tournaments/events")
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, UUID_DIRECTOR))
      .send({
        name: "Lahore Open Championship",
        organizationId: UUID_ORG,
        registrationStart: "2026-07-01T00:00:00Z",
        registrationEnd: "2026-07-20T23:59:59Z",
        startDate: "2026-08-01T08:00:00Z",
        endDate: "2026-08-02T18:00:00Z",
        province: "Punjab",
        city: "Lahore",
        venue: "Nishtar Park Arena",
        capacity: 100,
        tableCount: 1,
        tables: [
          {
            id: "table_1",
            name: "Table 1",
            assignedRefereeIds: [UUID_REF_1],
          },
        ],
        assignedRefereeIds: [UUID_REF_1],
        weightCategories: [
          { id: "wc_70", label: "70 kg", division: "SENIOR", rightArmEnabled: true, leftArmEnabled: true },
          { id: "wc_80", label: "80 kg", division: "SENIOR", rightArmEnabled: true, leftArmEnabled: true },
        ],
      });

    expect(createRes.status).toBe(201);
    const eventId = createRes.body.id;
    expect(eventId).toBeTruthy();

    // Update Stage 01 via PATCH adding the 2nd referee
    const patchRes = await request(app)
      .patch(`/tournaments/events/${eventId}`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, UUID_DIRECTOR))
      .send({
        tableCount: 1,
        tables: [
          {
            id: "table_1",
            name: "Table 1",
            assignedRefereeIds: [UUID_REF_1, UUID_REF_2],
          },
        ],
        assignedRefereeIds: [UUID_REF_1, UUID_REF_2],
      });

    expect(patchRes.status).toBe(200);

    // Confirm PostgreSQL row (events.step1Config) persisted both referee IDs
    const storedEvent = testDbStore.events.find((e) => e.id === eventId);
    expect(storedEvent).toBeDefined();
    expect(storedEvent.step1Config).toBeDefined();
    expect(storedEvent.step1Config.assignedRefereeIds).toEqual(
      expect.arrayContaining([UUID_REF_1, UUID_REF_2])
    );

    // Confirm GET /tournaments/events/:id returns persisted IDs + hydrated referee objects
    const getEventRes = await request(app).get(`/tournaments/events/${eventId}`);
    expect(getEventRes.status).toBe(200);
    expect(getEventRes.body.assignedRefereeIds).toEqual(
      expect.arrayContaining([UUID_REF_1, UUID_REF_2])
    );
    expect(getEventRes.body.tables[0].assignedRefereeIds).toEqual(
      expect.arrayContaining([UUID_REF_1, UUID_REF_2])
    );
    expect(getEventRes.body.assignedReferees).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ id: UUID_REF_1, fullName: "Kamran Official", city: "Lahore", elo: 1140 }),
        expect.objectContaining({ id: UUID_REF_2, fullName: "Bilal Referee", city: "Karachi", elo: 1085 }),
      ])
    );

    // Confirm GET /organizations/:orgId/tournaments ALSO returns persisted & hydrated referees
    const orgListRes = await request(app).get(`/organizations/${UUID_ORG}/tournaments`);
    expect(orgListRes.status).toBe(200);
    expect(orgListRes.body.success).toBe(true);
    const listedEvent = orgListRes.body.data.find((e: any) => e.id === eventId);
    expect(listedEvent).toBeDefined();
    expect(listedEvent.assignedRefereeIds).toEqual(
      expect.arrayContaining([UUID_REF_1, UUID_REF_2])
    );
    expect(listedEvent.assignedReferees.length).toBe(2);
    expect(listedEvent.assignedReferees.map((r: any) => r.fullName)).toEqual(
      expect.arrayContaining(["Kamran Official", "Bilal Referee"])
    );
  });

  // =========================================================================
  // FIX 5 & FIX 6: REAL DB ELO/CLUB/PR + STRICT CANONICAL DIVISION VALIDATION
  // =========================================================================
  it("enforces canonical tournament divisions, rejects non-existent divisions like -85kg, and returns real DB ELO/club/PR with zero synthetic fallbacks", async () => {
    const createRes = await request(app)
      .post("/tournaments/events")
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, UUID_DIRECTOR))
      .send({
        name: "Punjab Division Strict Cup",
        organizationId: UUID_ORG,
        registrationStart: "2026-01-01T00:00:00Z",
        registrationEnd: "2027-07-20T23:59:59Z",
        startDate: "2027-08-01T08:00:00Z",
        endDate: "2027-08-02T18:00:00Z",
        province: "Punjab",
        city: "Lahore",
        venue: "Qaddafi Hall",
        capacity: 100,
        weightCategories: [
          { id: "wc_70", label: "70 kg", division: "SENIOR", rightArmEnabled: true, leftArmEnabled: true },
          { id: "wc_80", label: "80 kg", division: "SENIOR", rightArmEnabled: true, leftArmEnabled: true },
        ],
      });

    expect(createRes.status).toBe(201);
    const eventId = createRes.body.id;

    // Publish event so athletes can register
    const storedEvent = testDbStore.events.find((e) => e.id === eventId);
    storedEvent.status = "PUBLISHED";

    // Attempt to register for "-85kg" (athlete's profile weightClass, NOT created by tournament) -> MUST BE REJECTED
    const invalidDivRes = await request(app)
      .post("/tournaments/registrations")
      .set("Authorization", authHeader(UserRole.ATHLETE, UUID_USER_A))
      .send({
        eventId,
        athleteId: UUID_ATHLETE_A,
        division: "SENIOR",
        weightClass: "-85kg",
        arm: "RIGHT",
      });
    expect(invalidDivRes.status).toBe(400);

    // Register Athlete A with "-80kg" RIGHT -> normalized to canonical "80 kg" / "80 kg • Right Arm"
    const regARightRes = await request(app)
      .post("/tournaments/registrations")
      .set("Authorization", authHeader(UserRole.ATHLETE, UUID_USER_A))
      .send({
        eventId,
        athleteId: UUID_ATHLETE_A,
        division: "SENIOR",
        weightClass: "-80kg",
        arm: "RIGHT",
      });
    expect(regARightRes.status).toBe(201);
    expect(regARightRes.body.weightClass).toBe("80 kg");
    expect(regARightRes.body.divisionLabel).toBe("80 kg • Right Arm");

    // Register Athlete B (no club, no PR post, base 1000 ELO) in "80 kg" RIGHT
    const regBRes = await request(app)
      .post("/tournaments/registrations")
      .set("Authorization", authHeader(UserRole.ATHLETE, UUID_USER_B))
      .send({
        eventId,
        athleteId: UUID_ATHLETE_B,
        division: "SENIOR",
        weightClass: "80 kg",
        arm: "RIGHT",
      });
    expect(regBRes.status).toBe(201);

    // Verify GET /tournaments/events/:id/registrations returns REAL DB ELO, real club, real PR, and ZERO fake fallbacks
    const listRegRes = await request(app)
      .get(`/tournaments/events/${eventId}/registrations`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, UUID_DIRECTOR));

    expect(listRegRes.status).toBe(200);
    const regs = Array.isArray(listRegRes.body) ? listRegRes.body : listRegRes.body.data;
    expect(Array.isArray(regs)).toBe(true);
    expect(regs.length).toBe(2);

    const athleteARight = regs.find((r: any) => r.athleteId === UUID_ATHLETE_A);
    const athleteBRight = regs.find((r: any) => r.athleteId === UUID_ATHLETE_B);

    // Athlete A Right Arm: real rightArmElo = 1120, real club = "Lahore Iron", real max PR = 44.5
    expect(athleteARight.elo).toBe(1120);
    expect(athleteARight.rightArmElo).toBe(1120);
    expect(athleteARight.leftArmElo).toBe(1040);
    expect(athleteARight.clubName).toBe("Lahore Iron");
    expect(athleteARight.prKg).toBe(44.5);
    expect(athleteARight.weightClass).toBe("80 kg");
    expect(athleteARight.divisionLabel).toBe("80 kg • Right Arm");

    // Athlete B: unaffiliated & no PR -> clubName === null, prKg === null, elo === 1000 (NEVER 1500/1550/38/60/"ArmSphere Club")
    expect(athleteBRight.elo).toBe(1000);
    expect(athleteBRight.clubName).toBeNull();
    expect(athleteBRight.prKg).toBeNull();
    expect(athleteBRight.clubName).not.toBe("ArmSphere Club");

    // Switch Athlete A to "70kg" LEFT via PATCH /events/:id/registrations/me -> verify arm-aware leftArmElo = 1040
    const switchToLeftRes = await request(app)
      .patch(`/tournaments/events/${eventId}/registrations/me`)
      .set("Authorization", authHeader(UserRole.ATHLETE, UUID_USER_A))
      .send({
        athleteId: UUID_ATHLETE_A,
        division: "SENIOR",
        weightClass: "70kg",
        arm: "LEFT",
      });
    expect(switchToLeftRes.status).toBe(200);
    expect(switchToLeftRes.body.weightClass).toBe("70 kg");
    expect(switchToLeftRes.body.divisionLabel).toBe("70 kg • Left Arm");

    const myRegAfterSwitch = await request(app)
      .get(`/tournaments/events/${eventId}/my-registration`)
      .set("Authorization", authHeader(UserRole.ATHLETE, UUID_USER_A));
    expect(myRegAfterSwitch.status).toBe(200);
    expect(myRegAfterSwitch.body.registration.weightClass).toBe("70 kg");
    expect(myRegAfterSwitch.body.registration.divisionLabel).toBe("70 kg • Left Arm");
    expect(myRegAfterSwitch.body.registration.eloRating).toBe(1040);
    expect(myRegAfterSwitch.body.registration.clubName).toBe("Lahore Iron");
    expect(myRegAfterSwitch.body.registration.prKg).toBe(44.5);
  });

  // =========================================================================
  // FIX 5: SINGLE-ATHLETE BRACKET GENERATION GUARD (NO DUPLICATE / SOLO BYES)
  // =========================================================================
  it("refuses to generate bracket matchups when a division has fewer than 2 athletes", async () => {
    const eventId = "11111111-1111-1111-1111-999999999999";
    testDbStore.events.push({
      id: eventId,
      name: "Solo Division Guard Cup",
      organizationId: UUID_ORG,
      province: "Punjab",
      city: "Lahore",
      venue: "Arena",
      status: "PUBLISHED",
      capacity: 64,
    });
    testDbStore.brackets.push({
      id: UUID_BRACKET_SOLO,
      eventId,
      division: "SENIOR",
      weightClass: "80 kg",
      arm: "RIGHT",
      bracketType: "DOUBLE_ELIMINATION",
      status: "SEEDED",
      seedingLocked: true,
    });
    testDbStore.bracketSeeds.push({
      id: "seed-solo-1",
      bracketId: UUID_BRACKET_SOLO,
      athleteId: UUID_ATHLETE_A,
      seedNumber: 1,
    });

    await expect(
      TournamentService.generateBracketMatches(
        UUID_BRACKET_SOLO,
        UUID_DIRECTOR,
        UserRole.PROVINCIAL_DIRECTOR
      )
    ).rejects.toThrow(/Need at least 2 athletes in this division to generate matchups/i);

    expect(testDbStore.tournamentMatches.length).toBe(0);
  });
});
