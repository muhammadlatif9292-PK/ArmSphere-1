import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { UserRole } from "@armsphere/types";
import { generateAccessToken } from "@armsphere/cryptography";
import env from "../config/env.js";

function makeToken(userId: string, email: string, role: UserRole) {
  return generateAccessToken(userId, email, role, env.JWT_ACCESS_SECRET);
}

describe("CI-01A: Match, Tournament, Admin & H2H Score Semantics Integration", () => {
  const refUserId = "11111111-1111-4111-8111-111111111111";
  const adminUserId = "22222222-2222-4222-8222-222222222222";
  const athUserA = "33333333-3333-4333-8333-333333333333";
  const athUserB = "44444444-4444-4444-8444-444444444444";
  const athProfileA = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
  const athProfileB = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";

  beforeEach(() => {
    testDbStore.users.push(
      {
        id: refUserId,
        email: "ref@test.pk",
        username: "ref_official",
        fullName: "Official Referee",
        role: UserRole.REFEREE,
        isActive: true,
      },
      {
        id: adminUserId,
        email: "admin@test.pk",
        username: "sys_admin",
        fullName: "Federation Admin",
        role: UserRole.SYSTEM_ADMIN,
        isActive: true,
      },
      {
        id: athUserA,
        email: "red@test.pk",
        username: "red_corner",
        fullName: "Muhammad Latif",
        role: UserRole.ATHLETE,
        isActive: true,
      },
      {
        id: athUserB,
        email: "blue@test.pk",
        username: "blue_corner",
        fullName: "Muhammad Hamad Latif",
        role: UserRole.ATHLETE,
        isActive: true,
      }
    );

    testDbStore.athleteProfiles.push(
      {
        id: athProfileA,
        userId: athUserA,
        displayName: "Muhammad Latif",
        province: "Punjab",
        city: "Lahore",
        weightClass: "85kg",
        leftArmElo: 1400,
        rightArmElo: 1400,
        isDeleted: false,
      },
      {
        id: athProfileB,
        userId: athUserB,
        displayName: "Muhammad Hamad Latif",
        province: "Punjab",
        city: "Lahore",
        weightClass: "85kg",
        leftArmElo: 1350,
        rightArmElo: 1350,
        isDeleted: false,
      }
    );

    testDbStore.refereeCertifications.push(
      {
        id: "cert-ref-1",
        userId: refUserId,
        certificationLevel: "NATIONAL",
        status: "ACTIVE",
        expiresAt: new Date(Date.now() + 86400_000 * 30),
      },
      {
        id: "cert-admin-1",
        userId: adminUserId,
        certificationLevel: "NATIONAL",
        status: "ACTIVE",
        expiresAt: new Date(Date.now() + 86400_000 * 30),
      }
    );
  });

  it("rejects contradictory corner-ordered scorelines on POST /matches and accepts explicit WINNER_PERSPECTIVE conversion", async () => {
    const refToken = makeToken(refUserId, "ref@test.pk", UserRole.REFEREE);

    // Contradiction without scorePerspective: Blue wins with "3-0" -> MUST reject with 400
    const badRes = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refToken}`)
      .send({
        challengerId: athProfileA,
        opponentId: athProfileB,
        arm: "RIGHT",
        winnerId: athProfileB,
        scoreLine: "3-0",
      });
    expect(badRes.status).toBe(400);

    // Explicit WINNER_PERSPECTIVE converts "3-1" for Blue winner into canonical stored "1-3"
    const convertedRes = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refToken}`)
      .send({
        challengerId: athProfileA,
        opponentId: athProfileB,
        arm: "RIGHT",
        winnerId: athProfileB,
        scoreLine: "3-1",
        scorePerspective: "WINNER_PERSPECTIVE",
      });
    expect(convertedRes.status).toBe(202);
    expect(convertedRes.body.data.scoreLine).toBe("1-3");
  });

  it("exposes canonical additive fields and flags historical REF #EDF8B437 contradiction non-destructively on GET /matches/:id", async () => {
    const athToken = makeToken(athUserA, "red@test.pk", UserRole.ATHLETE);
    const conflictMatchId = "55555555-5555-4555-8555-555555555555";
    testDbStore.matches.push({
      id: conflictMatchId,
      challengerId: athProfileA,
      opponentId: athProfileB,
      arm: "RIGHT",
      refereeId: refUserId,
      winnerId: athProfileA,
      scoreLine: "2-3", // Historical contradiction: Red winner with 2-3
      status: "VERIFIED",
      province: "Punjab",
      createdAt: new Date(),
      verifiedAt: new Date(),
    });

    const res = await request(app)
      .get(`/matches/${conflictMatchId}`)
      .set("Authorization", `Bearer ${athToken}`);
    expect(res.status).toBe(200);
    const match = res.body.data;

    expect(match.scoreLine).toBe("2-3");
    expect(match.parsedScoreA).toBe(2);
    expect(match.parsedScoreB).toBe(3);
    expect(match.scoreOrientationStatus).toBe("CONFLICT");
    expect(match.scoreWinnerMismatch).toBe(true);
    expect(match.resultMethod).toBe("SCORE_LINE");
    expect(match.scoreUnit).toBe("BOUT_POINTS");
    expect(match.pinDominanceAvailable).toBe(false);
  });

  it("does not fabricate '3-0' or '0-0' for tournament matches with missing scoreLine on GET /matches/:id or /matches/recent", async () => {
    const athToken = makeToken(athUserA, "red@test.pk", UserRole.ATHLETE);
    const tourneyMatchId = "66666666-6666-4666-8666-666666666666";
    testDbStore.tournamentMatches.push({
      id: tourneyMatchId,
      bracketId: "77777777-7777-4777-8777-777777777777",
      round: 1,
      matchIndex: 1,
      bracketType: "PRIMARY",
      athleteAId: athProfileA,
      athleteBId: athProfileB,
      winnerId: athProfileA,
      scoreLine: null,
      status: "COMPLETED",
      createdAt: new Date(),
      updatedAt: new Date(),
    });

    const detailRes = await request(app)
      .get(`/matches/${tourneyMatchId}`)
      .set("Authorization", `Bearer ${athToken}`);
    expect(detailRes.status).toBe(200);
    expect(detailRes.body.data.scoreLine).toBeNull();
    expect(detailRes.body.data.parsedScoreA).toBeNull();
    expect(detailRes.body.data.parsedScoreB).toBeNull();
    expect(detailRes.body.data.resultMethod).toBe("UNKNOWN");
    expect(detailRes.body.data.scoreOrientationStatus).toBe("MISSING");
    expect(detailRes.body.data.pinDominanceAvailable).toBe(false);

    const recentRes = await request(app)
      .get("/matches/recent")
      .set("Authorization", `Bearer ${athToken}`);
    expect(recentRes.status).toBe(200);
    const listed = recentRes.body.data.find((m: any) => m.id === tourneyMatchId);
    expect(listed).toBeDefined();
    expect(listed.scoreLine).toBeNull();
    expect(listed.resultMethod).toBe("UNKNOWN");
  });

  it("returns real sanctioned scoreLine in Head-to-Head instead of fabricated '0-0'", async () => {
    const athToken = makeToken(athUserA, "red@test.pk", UserRole.ATHLETE);
    const sanctionedId = "88888888-8888-4888-8888-888888888888";
    testDbStore.matches.push({
      id: sanctionedId,
      challengerId: athProfileA,
      opponentId: athProfileB,
      arm: "RIGHT",
      refereeId: refUserId,
      winnerId: athProfileA,
      scoreLine: "3-1",
      status: "VERIFIED",
      province: "Punjab",
      createdAt: new Date(),
      verifiedAt: new Date(),
    });

    const res = await request(app)
      .get(`/athletes/compare?athlete1Id=${athProfileA}&athlete2Id=${athProfileB}`)
      .set("Authorization", `Bearer ${athToken}`);
    expect(res.status).toBe(200);
    const history =
      res.body.data?.headToHead?.matchHistory ??
      res.body.data?.headToHead?.recentMatches ??
      res.body.data?.headToHead?.matches ??
      [];
    const bout = history.find((m: any) => m.id === sanctionedId);
    expect(bout).toBeDefined();
    expect(bout.scoreLine).toBe("3-1");
    expect(bout.parsedScoreA).toBe(3);
    expect(bout.parsedScoreB).toBe(1);
    expect(bout.resultMethod).toBe("SCORE_LINE");
    expect(bout.scoreOrientationStatus).toBe("CONSISTENT");
    expect(bout.pinDominanceAvailable).toBe(false);
  });

  it("enforces corner-ordered direction on Admin scoreCorrection while preserving ELO re-verification", async () => {
    const adminToken = makeToken(adminUserId, "admin@test.pk", UserRole.SYSTEM_ADMIN);
    const matchId = "99999999-9999-4999-8999-999999999999";

    testDbStore.matches.push({
      id: matchId,
      challengerId: athProfileA,
      opponentId: athProfileB,
      arm: "RIGHT",
      refereeId: refUserId,
      winnerId: athProfileA,
      scoreLine: "2-3", // Historical conflict waiting for admin correction
      status: "VERIFIED",
      province: "Punjab",
      createdAt: new Date(),
      verifiedAt: new Date(),
    });

    // Reject contradictory correction (Athlete A winner with 1-3)
    const rejected = await request(app)
      .post(`/admin/matches/${matchId}/correct`)
      .set("Authorization", `Bearer ${adminToken}`)
      .send({ winnerId: athProfileA, scoreLine: "1-3" });
    expect(rejected.status).toBe(400);

    // Accept consistent canonical corner-ordered correction (Athlete A winner with 3-2)
    const accepted = await request(app)
      .post(`/admin/matches/${matchId}/correct`)
      .set("Authorization", `Bearer ${adminToken}`)
      .send({
        winnerId: athProfileA,
        scoreLine: "3-2",
        scorePerspective: "CORNER_ORDERED",
      });
    expect(accepted.status).toBe(200);
    expect(testDbStore.matches[0].scoreLine).toBe("3-2");
    expect(testDbStore.matches[0].status).toBe("VERIFIED");
  });

  it("handles explicit WALKOVER and rejects contradictory omitted-perspective tournament submissions", async () => {
    const refToken = makeToken(refUserId, "ref@test.pk", UserRole.REFEREE);
    const eventId = "12121212-1212-4121-8121-121212121212";
    const bracketId = "13131313-1313-4131-8131-131313131313";
    const tMatchId = "14141414-1414-4141-8141-141414141414";

    testDbStore.events.push({
      id: eventId,
      name: "Punjab Open",
      status: "PUBLISHED",
      province: "Punjab",
    });
    testDbStore.brackets.push({
      id: bracketId,
      eventId,
      name: "85kg Right",
      division: "SENIOR",
      weightClass: "85kg",
      arm: "RIGHT",
      status: "ACTIVE",
    });
    testDbStore.tournamentMatches.push({
      id: tMatchId,
      bracketId,
      round: 1,
      matchIndex: 1,
      bracketType: "PRIMARY",
      athleteAId: athProfileA,
      athleteBId: athProfileB,
      status: "CALLED",
      refereeId: refUserId,
    });

    // Contradictory omitted perspective (Athlete B wins with "3-0") -> 400
    const badRes = await request(app)
      .post("/tournaments/matches/result")
      .set("Authorization", `Bearer ${refToken}`)
      .send({
        matchId: tMatchId,
        winnerId: athProfileB,
        scoreLine: "3-0",
      });
    expect(badRes.status).toBe(400);

    // Explicit WALKOVER succeeds cleanly without fabricating "3-0"
    const woRes = await request(app)
      .post("/tournaments/matches/result")
      .set("Authorization", `Bearer ${refToken}`)
      .send({
        matchId: tMatchId,
        winnerId: athProfileB,
        scoreLine: "Walkover",
        winMethod: "WALKOVER",
      });
    expect(woRes.status).toBe(200);
    expect(woRes.body.scoreLine).toBe("Walkover");
  });
});
