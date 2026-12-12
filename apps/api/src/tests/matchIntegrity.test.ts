import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { UserRole } from "@armsphere/types";
import { generateAccessToken } from "@armsphere/cryptography";
import { v4 as uuidv4 } from "uuid";
import env from "../config/env.js";
import { computePairFingerprint } from "../services/match.js";
import { AdministrationService } from "../services/administration.js";
import { GovernanceService } from "../services/governance.js";
import { AthleteService } from "../services/athlete.js";
import { AnalyticsService } from "../services/analytics.js";
import { auditLedgerService } from "../services/auditLedger.js";

describe("Block 2: Match Integrity Engine, 6-Day Per-Arm Cooldowns, Duplicate Locks & Audited 48-Hour Referee Overrides", () => {
  const athleteAId = "11111111-1111-4111-8111-111111111111";
  const athleteBId = "22222222-2222-4222-8222-222222222222";
  const athleteCId = "33333333-3333-4333-8333-333333333333";
  const athleteDId = "44444444-4444-4444-8444-444444444444";
  const refereeUserId = "55555555-5555-4555-8555-555555555555";
  const adminUserId = "66666666-6666-4666-8666-666666666666";
  const tournamentId = "77777777-7777-4777-8777-777777777777";

  let refereeToken: string;
  let adminToken: string;

  beforeEach(() => {
    testDbStore.users = [
      {
        id: "user-a-id",
        email: "hamad@armsphere.com",
        username: "hamad_puller",
        role: UserRole.ATHLETE,
        fullName: "Muhammad Hamad Latif",
        isActive: true,
        province: "KP",
      },
      {
        id: "user-b-id",
        email: "bilal@armsphere.com",
        username: "bilal_khan",
        role: UserRole.ATHLETE,
        fullName: "Bilal Khan",
        isActive: true,
        province: "KP",
      },
      {
        id: "user-c-id",
        email: "usman@armsphere.com",
        username: "usman_ali",
        role: UserRole.ATHLETE,
        fullName: "Usman Ali",
        isActive: true,
        province: "KP",
      },
      {
        id: "user-d-id",
        email: "zain@armsphere.com",
        username: "zain_shah",
        role: UserRole.ATHLETE,
        fullName: "Zain Shah",
        isActive: true,
        province: "KP",
      },
      {
        id: refereeUserId,
        email: "referee@armsphere.com",
        username: "ref_tariq",
        role: UserRole.REFEREE,
        fullName: "Referee Tariq Mahmood",
        isActive: true,
        province: "KP",
      },
      {
        id: adminUserId,
        email: "admin@armsphere.com",
        username: "sys_admin",
        role: UserRole.SYSTEM_ADMIN,
        fullName: "Federation Admin",
        isActive: true,
      },
    ];

    testDbStore.athleteProfiles = [
      {
        id: athleteAId,
        userId: "user-a-id",
        displayName: "Muhammad Hamad Latif",
        province: "KP",
        leftArmElo: 1500,
        rightArmElo: 1500,
        status: "VERIFIED",
        isDeleted: false,
      },
      {
        id: athleteBId,
        userId: "user-b-id",
        displayName: "Bilal Khan",
        province: "KP",
        leftArmElo: 1500,
        rightArmElo: 1500,
        status: "VERIFIED",
        isDeleted: false,
      },
      {
        id: athleteCId,
        userId: "user-c-id",
        displayName: "Usman Ali",
        province: "KP",
        leftArmElo: 1500,
        rightArmElo: 1500,
        status: "VERIFIED",
        isDeleted: false,
      },
      {
        id: athleteDId,
        userId: "user-d-id",
        displayName: "Zain Shah",
        province: "KP",
        leftArmElo: 1500,
        rightArmElo: 1500,
        status: "VERIFIED",
        isDeleted: false,
      },
    ];

    testDbStore.refereeCertifications = [
      {
        id: "cert-ref-tariq",
        userId: refereeUserId,
        certificationLevel: "WAF_MASTER",
        issuedAt: new Date(Date.now() - 86400000 * 30),
        expiresAt: new Date(Date.now() + 86400000 * 365),
        status: "ACTIVE",
        issuingBody: "Pakistan Armwrestling Federation",
      },
    ];

    refereeToken = generateAccessToken(
      refereeUserId,
      "referee@armsphere.com",
      UserRole.REFEREE,
      env.JWT_ACCESS_SECRET
    );
    adminToken = generateAccessToken(
      adminUserId,
      "admin@armsphere.com",
      UserRole.SYSTEM_ADMIN,
      env.JWT_ACCESS_SECRET
    );
  });

  it("computes canonical order-invariant pairFingerprint (${min}:${max}:${arm})", () => {
    const fp1 = computePairFingerprint(athleteAId, athleteBId, "right");
    const fp2 = computePairFingerprint(athleteBId, athleteAId, "RIGHT");
    const fpLeft = computePairFingerprint(athleteBId, athleteAId, "LEFT");

    expect(fp1).toBe(`${athleteAId}:${athleteBId}:RIGHT`);
    expect(fp2).toBe(fp1);
    expect(fpLeft).toBe(`${athleteAId}:${athleteBId}:LEFT`);
    expect(fpLeft).not.toBe(fp1);
  });

  it("intercepts duplicate standalone submission on the same arm within 48h with HTTP 409 RECENT_MATCH_CONFLICT (even if challenger/opponent order is swapped)", async () => {
    const first = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteAId,
        scoreLine: "3-1",
      });
    expect(first.status).toBe(202);
    await request(app)
      .post(`/matches/${first.body.matchId}/verify`)
      .set("Authorization", `Bearer ${refereeToken}`);

    // Now submit again within 48h with swapped challenger/opponent order (B vs A) on RIGHT arm
    const conflictRes = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteBId,
        opponentId: athleteAId,
        arm: "RIGHT",
        winnerId: athleteBId,
        scoreLine: "3-2",
      });

    expect(conflictRes.status).toBe(409);
    expect(conflictRes.body.code).toBe("RECENT_MATCH_CONFLICT");
    expect(conflictRes.body.canOverride).toBe(true);
    expect(conflictRes.body.canRecordNextRound).toBe(false);
    expect(conflictRes.body.withinOverrideWindow).toBe(true);
    expect(conflictRes.body.existingMatch).toBeDefined();
    expect(conflictRes.body.existingMatch.id).toBe(first.body.matchId);
    expect(conflictRes.body.existingMatch.arm).toBe("RIGHT");
    expect(conflictRes.body.existingMatch.score).toBe("3-1");
  });

  it("allows the SAME two athletes to pull RIGHT arm and immediately pull LEFT arm on the same day, while enforcing the 6-day (144h) per-arm cooldown on RIGHT arm", async () => {
    // 1. Pull RIGHT arm
    const rightMatch = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteAId,
        scoreLine: "3-0",
      });
    expect(rightMatch.status).toBe(202);

    // 2. Pull LEFT arm immediately after — must succeed!
    const leftMatch = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "LEFT",
        winnerId: athleteBId,
        scoreLine: "2-3",
      });
    expect(leftMatch.status).toBe(202);

    // 3. Move RIGHT arm match to 72 hours ago (past 48h override window, inside 144h 6-day cooldown)
    const rightRow = testDbStore.matches.find((m) => m.id === rightMatch.body.matchId);
    rightRow.createdAt = new Date(Date.now() - 72 * 60 * 60 * 1000);

    // 4. Attempting another RIGHT arm standalone match at 72h must be rejected with 429 OPPONENT_ARM_COOLDOWN
    const cooldownRes = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteAId,
        scoreLine: "3-1",
      });

    expect(cooldownRes.status).toBe(429);
    expect(cooldownRes.body.code).toBe("OPPONENT_ARM_COOLDOWN");
    expect(cooldownRes.body.canOverride).toBe(false);
    expect(cooldownRes.body.retryAfterSeconds).toBeGreaterThan(0);
    expect(cooldownRes.body.unlocksAt).toBeDefined();
    expect(cooldownRes.body.message).toContain("Right Arm cooldown active");
    expect(cooldownRes.body.message).toContain("Left Arm remains open");
  });

  it("enforces 15-minute pacing cooldown and 3/day per-hand standalone cap per athlete", async () => {
    // Athlete A pulls Athlete B on RIGHT arm right now
    const m1 = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteAId,
        scoreLine: "3-0",
      });
    expect(m1.status).toBe(202);

    // 2 minutes later, Athlete A tries to pull Athlete C on RIGHT arm -> blocked by 15-min pacing!
    const pacingRes = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteCId,
        arm: "RIGHT",
        winnerId: athleteAId,
        scoreLine: "3-1",
      });
    expect(pacingRes.status).toBe(429);
    expect(pacingRes.body.code).toBe("ATHLETE_PACING_COOLDOWN");
    expect(pacingRes.body.message).toContain("15-minute recovery pacing active");

    // Seed 3 standalone RIGHT arm matches for Athlete A over the last 4 hours (spaced > 15m apart)
    testDbStore.matches = [
      {
        id: uuidv4(),
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        refereeId: refereeUserId,
        winnerId: athleteAId,
        scoreLine: "3-0",
        status: "VERIFIED",
        matchContext: "STANDALONE",
        createdAt: new Date(Date.now() - 180 * 60 * 1000),
      },
      {
        id: uuidv4(),
        challengerId: athleteAId,
        opponentId: athleteCId,
        arm: "RIGHT",
        refereeId: refereeUserId,
        winnerId: athleteAId,
        scoreLine: "3-1",
        status: "VERIFIED",
        matchContext: "STANDALONE",
        createdAt: new Date(Date.now() - 120 * 60 * 1000),
      },
      {
        id: uuidv4(),
        challengerId: athleteAId,
        opponentId: athleteDId,
        arm: "RIGHT",
        refereeId: refereeUserId,
        winnerId: athleteAId,
        scoreLine: "3-2",
        status: "VERIFIED",
        matchContext: "STANDALONE",
        createdAt: new Date(Date.now() - 60 * 60 * 1000),
      },
    ];

    // 4th RIGHT arm standalone match today for Athlete A must hit ATHLETE_DAILY_CAP
    const capRes = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteAId,
        scoreLine: "3-0",
      });
    // Wait: m1 with athleteB was 180m ago (within 48h), so vs a fresh opponent or let's check vs a 4th opponent:
    const athleteEId = "88888888-8888-4888-8888-888888888888";
    testDbStore.athleteProfiles.push({
      id: athleteEId,
      userId: "user-e-id",
      displayName: "Tariq Afridi",
      province: "KP",
      leftArmElo: 1500,
      rightArmElo: 1500,
      status: "VERIFIED",
      isDeleted: false,
    });

    const fourthMatchRes = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteEId,
        arm: "RIGHT",
        winnerId: athleteAId,
        scoreLine: "3-0",
      });
    expect(fourthMatchRes.status).toBe(429);
    expect(fourthMatchRes.body.code).toBe("ATHLETE_DAILY_CAP");
    expect(fourthMatchRes.body.message).toContain("Daily standalone limit reached");
  });

  it("executes Atomic Override Transaction within 48h: reverses old ELO deltas, marks old match OVERRIDDEN, creates VERIFIED replacement match, updates W/L & analytics cleanly, and logs SHA-256 MATCH_OVERRIDE audit event", async () => {
    // 1. Submit & verify original match: A defeats B (3-1) on RIGHT arm
    const subRes = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteAId,
        scoreLine: "3-1",
      });
    expect(subRes.status).toBe(202);
    const originalMatchId = subRes.body.matchId;

    const verifyRes = await request(app)
      .post(`/matches/${originalMatchId}/verify`)
      .set("Authorization", `Bearer ${refereeToken}`);
    expect(verifyRes.status).toBe(200);

    // Check ELO after initial match: A = 1532 (+32), B = 1468 (-32)
    let profileA = testDbStore.athleteProfiles.find((p) => p.id === athleteAId);
    let profileB = testDbStore.athleteProfiles.find((p) => p.id === athleteBId);
    expect(profileA.rightArmElo).toBe(1532);
    expect(profileB.rightArmElo).toBe(1468);

    // File a dispute on the original match so we can also verify Admin Open Dispute visibility after override
    await GovernanceService.createDispute(
      "user-b-id",
      originalMatchId,
      "Incorrect winner entered on table pad",
      "Referee tapped Athlete A by mistake; Bilal Khan won 3-2."
    );

    // 2. Referee overrides the match within 48h: B defeats A (2-3) with written reason
    const overrideRes = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteBId,
        scoreLine: "2-3",
        submissionMode: "OVERRIDE",
        targetMatchId: originalMatchId,
        overrideReason: "Scorepad tap error: Bilal Khan won the deciding 5th round pin (2-3).",
      });

    expect(overrideRes.status).toBe(202);
    expect(overrideRes.body.status).toBe("VERIFIED");
    const replacementMatchId = overrideRes.body.matchId;
    expect(replacementMatchId).not.toBe(originalMatchId);

    // 3. Verify original match is preserved as OVERRIDDEN (never hard-deleted) and linked to replacement match
    const oldMatchInDb = testDbStore.matches.find((m) => m.id === originalMatchId);
    const newMatchInDb = testDbStore.matches.find((m) => m.id === replacementMatchId);
    expect(oldMatchInDb).toBeDefined();
    expect(oldMatchInDb.status).toBe("OVERRIDDEN");
    expect(oldMatchInDb.supersededByMatchId).toBe(replacementMatchId);
    expect(oldMatchInDb.overrideReason).toContain("Scorepad tap error");
    expect(oldMatchInDb.overriddenByUserId).toBe(refereeUserId);
    expect(oldMatchInDb.overriddenAt).toBeDefined();

    expect(newMatchInDb).toBeDefined();
    expect(newMatchInDb.status).toBe("VERIFIED");
    expect(newMatchInDb.overridesMatchId).toBe(originalMatchId);
    expect(newMatchInDb.athleteAEloBefore).toBe(1500);
    expect(newMatchInDb.athleteAEloAfter).toBe(1468);
    expect(newMatchInDb.athleteAEloDelta).toBe(-32);
    expect(newMatchInDb.athleteBEloBefore).toBe(1500);
    expect(newMatchInDb.athleteBEloAfter).toBe(1532);
    expect(newMatchInDb.athleteBEloDelta).toBe(32);

    // 4. Verify ELO was reversed from 1532/1468 -> 1500/1500 and new ELO applied once -> 1468/1532
    profileA = testDbStore.athleteProfiles.find((p) => p.id === athleteAId);
    profileB = testDbStore.athleteProfiles.find((p) => p.id === athleteBId);
    expect(profileA.rightArmElo).toBe(1468);
    expect(profileB.rightArmElo).toBe(1532);

    // 5. Verify career W/L on AthleteService.getProfileByUserId excludes OVERRIDDEN match (0W-1L for A, 1W-0L for B)
    const fullProfileA = await AthleteService.getProfileByUserId("user-a-id", "user-a-id", "ATHLETE");
    const fullProfileB = await AthleteService.getProfileByUserId("user-b-id", "user-b-id", "ATHLETE");
    expect(fullProfileA.wins).toBe(0);
    expect(fullProfileA.losses).toBe(1);
    expect(fullProfileB.wins).toBe(1);
    expect(fullProfileB.losses).toBe(0);

    // 6. Verify /matches/recent and AnalyticsService exclude OVERRIDDEN match
    const recentRes = await request(app)
      .get("/matches/recent")
      .set("Authorization", `Bearer ${refereeToken}`);
    expect(recentRes.status).toBe(200);
    expect(recentRes.body.data).toHaveLength(1);
    expect(recentRes.body.data[0].id).toBe(replacementMatchId);

    const overview = await AnalyticsService.getOverview();
    expect(overview.totalMatches).toBe(1);

    // 7. Verify Admin Bouts (AdministrationService.getMatches) includes BOTH OVERRIDDEN and VERIFIED replacement with linkage
    const adminMatches = await AdministrationService.getMatches();
    expect(adminMatches).toHaveLength(2);
    const adminOld = adminMatches.find((m: any) => m.id === originalMatchId);
    const adminNew = adminMatches.find((m: any) => m.id === replacementMatchId);
    expect(adminOld.status).toBe("OVERRIDDEN");
    expect(adminOld.replacedByScore).toBe("2-3");
    expect(adminNew.overridesMatchId).toBe(originalMatchId);
    expect(adminNew.previousScore).toBe("3-1");

    // 8. Verify Admin Official Dossier & Audit (MATCH_OVERRIDE) and cryptographic hash chain
    const overrideAuditEvents = await AdministrationService.getAuditEvents({
      actionType: "MATCH_OVERRIDE",
    });
    expect(overrideAuditEvents).toHaveLength(1);
    expect(overrideAuditEvents[0].action).toBe("MATCH_OVERRIDE");
    expect(overrideAuditEvents[0].payload.oldMatchId).toBe(originalMatchId);
    expect(overrideAuditEvents[0].payload.newMatchId).toBe(replacementMatchId);
    expect(overrideAuditEvents[0].payload.previousScore).toBe("3-1");
    expect(overrideAuditEvents[0].payload.newScore).toBe("2-3");
    expect(overrideAuditEvents[0].payload.overrideReason).toContain("Scorepad tap error");

    const chainCheck = await auditLedgerService.verifyChainIntegrity();
    expect(chainCheck.valid).toBe(true);

    // 9. Verify Admin Open Dispute surfaces override status & written reason
    const disputesList = await GovernanceService.listDisputes({
      id: adminUserId,
      role: "SYSTEM_ADMIN",
    });
    expect(disputesList).toHaveLength(1);
    expect(disputesList[0].matchOverridden).toBe(true);
    expect(disputesList[0].overrideReason).toContain("Scorepad tap error");
    expect(disputesList[0].previousScore).toBe("3-1");
    expect(disputesList[0].newScore).toBe("2-3");
  });

  it("enforces Tournament same-round/same-bout lock while allowing verified Next-Round rematches and exempting Tournament bouts from 6-day cooldown", async () => {
    // Round 1 tournament bout between A and B
    const round1Res = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteAId,
        scoreLine: "3-0",
        matchContext: "TOURNAMENT",
        tournamentId,
        divisionKey: "85KG_RIGHT",
        roundNumber: 1,
        tournamentBoutId: "bout-r1-m1",
      });
    expect(round1Res.status).toBe(202);

    // Re-submitting the SAME bout ID or SAME round in NORMAL mode returns 409 TOURNAMENT_MATCH_CONFLICT with canRecordNextRound: false
    const sameBoutConflict = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteBId,
        scoreLine: "1-3",
        matchContext: "TOURNAMENT",
        tournamentId,
        divisionKey: "85KG_RIGHT",
        roundNumber: 1,
        tournamentBoutId: "bout-r1-m1",
      });
    expect(sameBoutConflict.status).toBe(409);
    expect(sameBoutConflict.body.code).toBe("TOURNAMENT_MATCH_CONFLICT");
    expect(sameBoutConflict.body.canOverride).toBe(true);
    expect(sameBoutConflict.body.canRecordNextRound).toBe(false);

    // Submitting a Round 3 rematch (e.g. Grand Finals) in NORMAL mode prompts confirmation (canRecordNextRound: true)
    const round3Normal = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteBId,
        scoreLine: "2-3",
        matchContext: "TOURNAMENT",
        tournamentId,
        divisionKey: "85KG_RIGHT",
        roundNumber: 3,
        tournamentBoutId: "bout-r3-finals",
      });
    expect(round3Normal.status).toBe(409);
    expect(round3Normal.body.code).toBe("TOURNAMENT_MATCH_CONFLICT");
    expect(round3Normal.body.canOverride).toBe(true);
    expect(round3Normal.body.canRecordNextRound).toBe(true);

    // Confirming with submissionMode: 'NEXT_ROUND' for Round 3 succeeds!
    const round3Confirmed = await request(app)
      .post("/matches")
      .set("Authorization", `Bearer ${refereeToken}`)
      .send({
        challengerId: athleteAId,
        opponentId: athleteBId,
        arm: "RIGHT",
        winnerId: athleteBId,
        scoreLine: "2-3",
        matchContext: "TOURNAMENT",
        tournamentId,
        divisionKey: "85KG_RIGHT",
        roundNumber: 3,
        tournamentBoutId: "bout-r3-finals",
        submissionMode: "NEXT_ROUND",
      });
    expect(round3Confirmed.status).toBe(202);
  });
});
