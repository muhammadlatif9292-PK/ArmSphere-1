import { describe, it, expect, beforeEach } from "vitest";
import { testDbStore } from "./setup.js";
import request from "supertest";
import { app } from "../app.js";
import {
  MatchService,
  OPPONENT_COOLDOWN_MS,
  PACING_COOLDOWN_MS,
  DAILY_WINDOW_MS,
  ATHLETE_DAILY_STANDALONE_CAP,
} from "../services/match.js";
import {
  PeerMatchService,
  PEER_MAX_COUNTER_ROUNDS,
  PEER_PROPOSAL_TTL_MS,
} from "../services/peerMatch.js";
import { RankingsService } from "../services/rankings.js";
import { computeDeduplicatedCareerRecord } from "../utils/careerRecord.js";
import { UserRole } from "@armsphere/types";
import { generateAccessToken } from "@armsphere/cryptography";
import env from "../config/env.js";

describe("PEER-MATCH-02: Independent 1v1 Peer-Confirmed Matches, Dual ELO & Preserved Cooldowns", () => {
  const userA = "10000000-0000-4000-8000-000000000001";
  const userB = "10000000-0000-4000-8000-000000000002";
  const userC = "10000000-0000-4000-8000-000000000003";
  const userD = "10000000-0000-4000-8000-000000000004";
  const userE = "10000000-0000-4000-8000-000000000005";
  const refUser = "10000000-0000-4000-8000-000000000099";

  const profA = "20000000-0000-4000-8000-000000000001";
  const profB = "20000000-0000-4000-8000-000000000002";
  const profC = "20000000-0000-4000-8000-000000000003";
  const profD = "20000000-0000-4000-8000-000000000004";
  const profE = "20000000-0000-4000-8000-000000000005";

  let tokenA: string;
  let tokenB: string;
  let tokenC: string;
  let tokenRef: string;

  beforeEach(() => {
    RankingsService.clearCache();
    testDbStore.users = [
      { id: userA, email: "a@peer.test", username: "ath_a", fullName: "Tariq A", role: UserRole.ATHLETE, isActive: true },
      { id: userB, email: "b@peer.test", username: "ath_b", fullName: "Zain B", role: UserRole.ATHLETE, isActive: true },
      { id: userC, email: "c@peer.test", username: "ath_c", fullName: "Bilal C", role: UserRole.ATHLETE, isActive: true },
      { id: userD, email: "d@peer.test", username: "ath_d", fullName: "Saad D", role: UserRole.ATHLETE, isActive: true },
      { id: userE, email: "e@peer.test", username: "ath_e", fullName: "Omer E", role: UserRole.ATHLETE, isActive: true },
      { id: refUser, email: "ref@peer.test", username: "ref_1", fullName: "Referee One", role: UserRole.REFEREE, isActive: true },
    ];
    testDbStore.athleteProfiles = [
      {
        id: profA,
        userId: userA,
        displayName: "Tariq A",
        weightClass: "85kg",
        province: "Punjab",
        country: "Pakistan",
        rightArmElo: 1400,
        leftArmElo: 1200,
        overallRightArmElo: 1400,
        overallLeftArmElo: 1200,
        isDeleted: false,
      },
      {
        id: profB,
        userId: userB,
        displayName: "Zain B",
        weightClass: "85kg",
        province: "Punjab",
        country: "Pakistan",
        rightArmElo: 1300,
        leftArmElo: 1250,
        overallRightArmElo: 1300,
        overallLeftArmElo: 1250,
        isDeleted: false,
      },
      {
        id: profC,
        userId: userC,
        displayName: "Bilal C",
        weightClass: "85kg",
        province: "Punjab",
        country: "Pakistan",
        rightArmElo: 1350,
        leftArmElo: 1200,
        overallRightArmElo: 1350,
        overallLeftArmElo: 1200,
        isDeleted: false,
      },
      {
        id: profD,
        userId: userD,
        displayName: "Saad D",
        weightClass: "85kg",
        province: "Punjab",
        country: "Pakistan",
        rightArmElo: 1350,
        leftArmElo: 1200,
        overallRightArmElo: 1350,
        overallLeftArmElo: 1200,
        isDeleted: false,
      },
      {
        id: profE,
        userId: userE,
        displayName: "Omer E",
        weightClass: "85kg",
        province: "Punjab",
        country: "Pakistan",
        rightArmElo: 1350,
        leftArmElo: 1200,
        overallRightArmElo: 1350,
        overallLeftArmElo: 1200,
        isDeleted: false,
      },
    ];
    testDbStore.refereeCertifications = [
      {
        id: "30000000-0000-4000-8000-000000000001",
        userId: refUser,
        level: "NATIONAL",
        province: "Punjab",
        status: "ACTIVE",
        isActive: true,
      },
    ];
    testDbStore.matches = [];
    testDbStore.eloLedger = [];
    testDbStore.notifications = [];

    tokenA = generateAccessToken(userA, "a@peer.test", UserRole.ATHLETE, env.JWT_ACCESS_SECRET);
    tokenB = generateAccessToken(userB, "b@peer.test", UserRole.ATHLETE, env.JWT_ACCESS_SECRET);
    tokenC = generateAccessToken(userC, "c@peer.test", UserRole.ATHLETE, env.JWT_ACCESS_SECRET);
    tokenRef = generateAccessToken(refUser, "ref@peer.test", UserRole.REFEREE, env.JWT_ACCESS_SECRET);
  });

  it("preserves exact canonical anti-cheat constants and sets peer-only TTL & counter cap", () => {
    expect(OPPONENT_COOLDOWN_MS).toBe(144 * 60 * 60 * 1000); // 6 days
    expect(PACING_COOLDOWN_MS).toBe(15 * 60 * 1000); // 15 min
    expect(DAILY_WINDOW_MS).toBe(24 * 60 * 60 * 1000); // 24h
    expect(ATHLETE_DAILY_STANDALONE_CAP).toBe(3); // 3/24h per arm
    expect(PEER_MAX_COUNTER_ROUNDS).toBe(3);
    expect(PEER_PROPOSAL_TTL_MS).toBe(72 * 60 * 60 * 1000); // 72h
  });

  it("rejects self-matches and strips ARMSPHERE-ATHLETE-QR prefix cleanly", async () => {
    const selfRes = await request(app)
      .post("/api/v1/matches/peer")
      .set("Authorization", `Bearer ${tokenA}`)
      .send({
        opponentId: `ARMSPHERE-ATHLETE-QR:${userA}`,
        arm: "RIGHT",
        winnerSide: "CHALLENGER",
        scoreLine: "3-0",
        scorePerspective: "CORNER_ORDERED",
        formatRounds: 5,
      });
    expect(selfRes.status).toBe(400);

    const validRes = await request(app)
      .post("/api/v1/matches/peer")
      .set("Authorization", `Bearer ${tokenA}`)
      .send({
        opponentId: `ARMSPHERE-ATHLETE-QR:${userB}`,
        arm: "RIGHT",
        winnerSide: "CHALLENGER",
        scoreLine: "2-1",
        scorePerspective: "CORNER_ORDERED",
        formatRounds: 3,
      });
    expect(validRes.status).toBe(201);
    expect(validRes.body.data.status).toBe("PENDING_OPPONENT_CONFIRMATION");
    expect(validRes.body.data.verificationTier).toBe("PEER_UNVERIFIED");

    // Zero ELO change while pending
    const aAfter = testDbStore.athleteProfiles.find((p) => p.id === profA)!;
    const bAfter = testDbStore.athleteProfiles.find((p) => p.id === profB)!;
    expect(aAfter.rightArmElo).toBe(1400);
    expect(aAfter.overallRightArmElo).toBe(1400);
    expect(bAfter.rightArmElo).toBe(1300);
    expect(bAfter.overallRightArmElo).toBe(1300);
  });

  it("confirmPeerMatch mutates ONLY overall arm ELO, leaves Official ELO/eloLedger/career W-L untouched, and is idempotent", async () => {
    const prop = await PeerMatchService.proposePeerMatch(userA, {
      opponentId: userB,
      arm: "RIGHT",
      winnerSide: "CHALLENGER",
      scoreLine: "3-1",
      scorePerspective: "CORNER_ORDERED",
      formatRounds: 5,
    });

    const matchId = prop.id;
    // Proposer cannot self-confirm
    const selfConfirm = await request(app)
      .post(`/api/v1/matches/peer/${matchId}/confirm`)
      .set("Authorization", `Bearer ${tokenA}`);
    expect(selfConfirm.status).toBe(403);

    // Opponent confirms
    const conf = await request(app)
      .post(`/api/v1/matches/peer/${matchId}/confirm`)
      .set("Authorization", `Bearer ${tokenB}`);
    expect(conf.status).toBe(200);
    const confirmedMatch = conf.body.data.match ?? conf.body.data;
    expect(confirmedMatch.status).toBe("CONFIRMED_PEER");
    expect(confirmedMatch.verificationTier).toBe("PEER_UNVERIFIED");

    const aAfter = testDbStore.athleteProfiles.find((p) => p.id === profA)!;
    const bAfter = testDbStore.athleteProfiles.find((p) => p.id === profB)!;

    // Official ELO strictly unchanged
    expect(aAfter.rightArmElo).toBe(1400);
    expect(bAfter.rightArmElo).toBe(1300);
    expect(aAfter.leftArmElo).toBe(1200);
    expect(bAfter.leftArmElo).toBe(1250);

    // Overall RIGHT arm ELO updated, LEFT arm untouched
    expect(aAfter.overallRightArmElo).toBeGreaterThan(1400);
    expect(bAfter.overallRightArmElo).toBeLessThan(1300);
    expect(aAfter.overallLeftArmElo).toBe(1200);
    expect(bAfter.overallLeftArmElo).toBe(1250);

    // Zero official eloLedger entries and zero official career W/L mutation
    expect(testDbStore.eloLedger.length).toBe(0);
    const officialCareerA = computeDeduplicatedCareerRecord({
      candidateIds: [profA],
      verifiedMatches: testDbStore.matches,
      completedTourneyMatches: [],
    });
    expect(officialCareerA.wins).toBe(0);
    expect(officialCareerA.losses).toBe(0);

    // Idempotent double-confirm returns same record without double-applying ELO
    const overallABeforeDouble = aAfter.overallRightArmElo;
    const secondConf = await request(app)
      .post(`/api/v1/matches/peer/${matchId}/confirm`)
      .set("Authorization", `Bearer ${tokenB}`);
    expect(secondConf.status).toBe(200);
    expect(testDbStore.athleteProfiles.find((p) => p.id === profA)!.overallRightArmElo).toBe(
      overallABeforeDouble
    );

    // Referee verifyMatch must reject PEER_UNVERIFIED matches
    const verifyRes = await request(app)
      .post(`/api/v1/matches/${matchId}/verify`)
      .set("Authorization", `Bearer ${tokenRef}`);
    expect(verifyRes.status).toBeGreaterThanOrEqual(400);
  });

  it("supports counter-proposal ping-pong up to max 3 rounds and rejects a 4th counter", async () => {
    const prop = await PeerMatchService.proposePeerMatch(userA, {
      opponentId: userB,
      arm: "RIGHT",
      winnerSide: "CHALLENGER",
      scoreLine: "2-0",
      scorePerspective: "CORNER_ORDERED",
      formatRounds: 3,
    });

    const c1 = await PeerMatchService.counterPeerMatch(prop.id, userB, {
      winnerSide: "OPPONENT",
      scoreLine: "1-2",
      scorePerspective: "CORNER_ORDERED",
      note: "I won 2-1",
    });
    expect(c1.status).toBe("COUNTER_PROPOSED");
    expect(c1.counterRound).toBe(1);

    const c2 = await PeerMatchService.counterPeerMatch(prop.id, userA, {
      winnerSide: "CHALLENGER",
      scoreLine: "2-1",
      scorePerspective: "CORNER_ORDERED",
    });
    expect(c2.counterRound).toBe(2);

    const c3 = await PeerMatchService.counterPeerMatch(prop.id, userB, {
      winnerSide: "OPPONENT",
      scoreLine: "0-2",
      scorePerspective: "CORNER_ORDERED",
    });
    expect(c3.counterRound).toBe(3);

    await expect(
      PeerMatchService.counterPeerMatch(prop.id, userA, {
        winnerSide: "CHALLENGER",
        scoreLine: "2-0",
        scorePerspective: "CORNER_ORDERED",
      })
    ).rejects.toMatchObject({ status: 409 });

    // Declining cleanly closes the proposal
    const declined = await PeerMatchService.declinePeerMatch(prop.id, userA);
    expect((declined.match ?? declined).status).toBe("CANCELLED_OR_DECLINED");
  });

  it("expires proposals older than 72h TTL and prevents confirmation", async () => {
    const prop = await PeerMatchService.proposePeerMatch(userA, {
      opponentId: userB,
      arm: "RIGHT",
      winnerSide: "CHALLENGER",
      scoreLine: "2-0",
      scorePerspective: "CORNER_ORDERED",
      formatRounds: 3,
    });
    const row = testDbStore.matches.find((m) => m.id === prop.id)!;
    row.expiresAt = new Date(Date.now() - 60_000);

    const res = await request(app)
      .post(`/api/v1/matches/peer/${prop.id}/confirm`)
      .set("Authorization", `Bearer ${tokenB}`);
    expect(res.status).toBe(409);
    expect(testDbStore.matches.find((m) => m.id === prop.id)!.status).toBe("EXPIRED");
  });

  it("preserves 6-day (144h) unordered-pair cooldown (A vs B and B vs A), 15-min pacing gap, and 3/24h daily cap", async () => {
    const now = Date.now();
    // 1. Confirmed peer match A vs B 2 days ago blocks B vs A on RIGHT arm (144h cooldown)
    testDbStore.matches.push({
      id: "40000000-0000-4000-8000-000000000001",
      challengerId: profA,
      opponentId: profB,
      winnerId: profA,
      arm: "RIGHT",
      status: "CONFIRMED_PEER",
      verificationTier: "PEER_UNVERIFIED",
      pairFingerprint: [profA, profB].sort().join(":") + ":RIGHT",
      scoreLine: "2-0",
      createdAt: new Date(now - 2 * 24 * 60 * 60 * 1000),
      peerConfirmedAt: new Date(now - 2 * 24 * 60 * 60 * 1000),
    });

    const eligReversed = await PeerMatchService.checkEligibility({
      actorUserId: userB,
      opponentIdentifier: userA,
      arm: "RIGHT",
    });
    expect(eligReversed.eligible).toBe(false);
    expect(eligReversed.retryAfterSeconds).toBeGreaterThan(0);

    // Opposite arm (LEFT) remains eligible
    const eligLeft = await PeerMatchService.checkEligibility({
      actorUserId: userB,
      opponentIdentifier: userA,
      arm: "LEFT",
    });
    expect(eligLeft.eligible).toBe(true);

    // 2. 15-min pacing cooldown against a new opponent C
    testDbStore.matches.push({
      id: "40000000-0000-4000-8000-000000000002",
      challengerId: profA,
      opponentId: profD,
      winnerId: profA,
      arm: "RIGHT",
      status: "CONFIRMED_PEER",
      verificationTier: "PEER_UNVERIFIED",
      pairFingerprint: [profA, profD].sort().join(":") + ":RIGHT",
      scoreLine: "2-0",
      createdAt: new Date(now - 2 * 60 * 1000),
      peerConfirmedAt: new Date(now - 2 * 60 * 1000),
    });
    const eligPacing = await PeerMatchService.checkEligibility({
      actorUserId: userA,
      opponentIdentifier: userC,
      arm: "RIGHT",
    });
    expect(eligPacing.eligible).toBe(false);
    expect(eligPacing.retryAfterSeconds).toBeGreaterThan(0);

    // 3. 3/24h daily standalone cap
    testDbStore.matches = [profB, profD, profE].map((opp, idx) => ({
      id: `40000000-0000-4000-8000-00000000001${idx}`,
      challengerId: profA,
      opponentId: opp,
      winnerId: profA,
      arm: "RIGHT",
      status: "CONFIRMED_PEER",
      verificationTier: "PEER_UNVERIFIED",
      pairFingerprint: [profA, opp].sort().join(":") + ":RIGHT",
      scoreLine: "2-0",
      createdAt: new Date(now - (idx + 2) * 60 * 60 * 1000),
      peerConfirmedAt: new Date(now - (idx + 2) * 60 * 60 * 1000),
    }));
    const eligCap = await PeerMatchService.checkEligibility({
      actorUserId: userA,
      opponentIdentifier: userC,
      arm: "RIGHT",
    });
    expect(eligCap.eligible).toBe(false);
    expect(eligCap.retryAfterSeconds).toBeGreaterThan(0);
    expect(eligCap.message).toBeTruthy();
  });

  it("separates Official Verified vs All (Incl. Casual) leaderboards and mirrors official match deltas onto overall ELO", async () => {
    // Boost Bilal C overall RIGHT ELO only via peer match (official stays 1350, below Tariq A's 1400)
    const cProfile = testDbStore.athleteProfiles.find((p) => p.id === profC)!;
    cProfile.overallRightArmElo = 1650;

    // Default / official scope: Tariq A (1400) leads over Bilal C (1350)
    const officialLb = await request(app)
      .get("/api/v1/rankings/leaderboard?arm=RIGHT&rankingScope=official")
      .set("Authorization", `Bearer ${tokenA}`);
    expect(officialLb.status).toBe(200);
    const officialItems = officialLb.body.data.items ?? officialLb.body.data;
    expect(officialItems[0].athleteId).toBe(profA);

    // All scope: Bilal C (1650 overall) leads over Tariq A (1400 overall)
    const allLb = await request(app)
      .get("/api/v1/rankings/leaderboard?arm=RIGHT&rankingScope=all")
      .set("Authorization", `Bearer ${tokenA}`);
    expect(allLb.status).toBe(200);
    const allItems = allLb.body.data.items ?? allLb.body.data;
    expect(allItems[0].athleteId).toBe(profC);
    expect(allItems[0].overallEloRating).toBe(1650);
    expect(allItems[0].officialEloRating).toBe(1350);

    // Left arm isolation: Zain B (1250) leads both scopes on LEFT arm
    const leftAllLb = await request(app)
      .get("/api/v1/rankings/leaderboard?arm=LEFT&rankingScope=all")
      .set("Authorization", `Bearer ${tokenA}`);
    const leftItems = leftAllLb.body.data.items ?? leftAllLb.body.data;
    expect(leftItems[0].athleteId).toBe(profB);

    // Peer match does NOT block official createMatch, and official verifyMatch mirrors delta onto overall ELO
    testDbStore.matches.push({
      id: "40000000-0000-4000-8000-000000000077",
      challengerId: profA,
      opponentId: profB,
      winnerId: profA,
      arm: "RIGHT",
      status: "CONFIRMED_PEER",
      verificationTier: "PEER_UNVERIFIED",
      pairFingerprint: [profA, profB].sort().join(":") + ":RIGHT",
      scoreLine: "2-0",
      createdAt: new Date(Date.now() - 10 * 60 * 1000),
    });
    const officialCreated = await MatchService.createMatch(refUser, {
      challengerId: profA,
      opponentId: profB,
      winnerId: profA,
      arm: "RIGHT",
      scoreLine: "3-0",
      scorePerspective: "CORNER_ORDERED",
      submissionMode: "NORMAL",
    });
    const verified = await MatchService.verifyMatch(officialCreated.id, refUser);
    expect((verified.match ?? verified).status).toBe("VERIFIED");
    const aNow = testDbStore.athleteProfiles.find((p) => p.id === profA)!;
    expect(aNow.rightArmElo).toBeGreaterThan(1400);
    expect(aNow.overallRightArmElo).toBeGreaterThan(1400);
  });

  it("emits non-HIGH NORMAL priority semantic notifications for peer match lifecycle", async () => {
    const prop = await PeerMatchService.proposePeerMatch(userA, {
      opponentId: userB,
      arm: "RIGHT",
      winnerSide: "CHALLENGER",
      scoreLine: "2-0",
      scorePerspective: "CORNER_ORDERED",
      formatRounds: 3,
    });
    const proposalNotif = testDbStore.notifications.find(
      (n) => n.userId === userB && n.category === "PEER_MATCH_PROPOSAL"
    );
    expect(proposalNotif).toBeTruthy();
    expect(String(proposalNotif.priority).toUpperCase()).not.toBe("HIGH");

    await PeerMatchService.confirmPeerMatch(prop.id, userB);
    const confirmedNotif = testDbStore.notifications.find(
      (n) => n.userId === userA && n.category === "PEER_MATCH_CONFIRMED"
    );
    expect(confirmedNotif).toBeTruthy();
    expect(String(confirmedNotif.priority).toUpperCase()).not.toBe("HIGH");

    expect(tokenC).toBeTruthy();
  });
});
