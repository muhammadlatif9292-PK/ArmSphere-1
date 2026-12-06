import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { UserRole } from "@armsphere/types";
import { generateAccessToken } from "@armsphere/cryptography";
import env from "../config/env.js";

describe("Block 3A: Team-vs-Team Challenges (Club Wars) — State Machine, Multi-Captain Auth, Referee QR & Block 2 Match Integrity Bridge", () => {
  const teamAId = "10000000-0000-4000-8000-000000000001";
  const teamBId = "20000000-0000-4000-8000-000000000002";
  const orgId = "30000000-0000-4000-8000-000000000003";

  // Team A Users & Athlete Profiles (Captain A1, Co-Captain A2, Member A3)
  const userA1Id = "11111111-1111-4111-8111-111111111101";
  const userA2Id = "11111111-1111-4111-8111-111111111102";
  const userA3Id = "11111111-1111-4111-8111-111111111103";
  const athleteA1Id = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01";
  const athleteA2Id = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa02";
  const athleteA3Id = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa03";

  // Team B Users & Athlete Profiles (Captain B1, Co-Captain B2, Member B3)
  const userB1Id = "22222222-2222-4222-8222-222222222201";
  const userB2Id = "22222222-2222-4222-8222-222222222202";
  const userB3Id = "22222222-2222-4222-8222-222222222203";
  const athleteB1Id = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01";
  const athleteB2Id = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb02";
  const athleteB3Id = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb03";

  // Certified Neutral Referee & Spectator
  const refereeUserId = "55555555-5555-4555-8555-555555555555";
  const spectatorUserId = "66666666-6666-4666-8666-666666666666";

  let tokenA1: string;
  let tokenA2: string;
  let tokenA3: string;
  let tokenB1: string;
  let tokenB2: string;
  let tokenB3: string;
  let tokenReferee: string;
  let tokenSpectator: string;

  const signToken = (userId: string, role: UserRole = UserRole.ATHLETE) =>
    generateAccessToken(
      userId,
      `${userId}@armsphere.com`,
      role,
      env.JWT_ACCESS_SECRET
    );

  beforeEach(() => {
    testDbStore.organizations = [
      {
        id: orgId,
        name: "Pakistan Armwrestling Federation (PAF)",
        abbreviation: "PAF",
        province: "KP",
        city: "Peshawar",
        status: "VERIFIED",
      },
    ];

    testDbStore.users = [
      {
        id: userA1Id,
        email: "a1@armsphere.com",
        username: "hamad_capt",
        fullName: "Muhammad Hamad Latif",
        role: UserRole.ATHLETE,
        isActive: true,
        province: "KP",
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userA1Id}`,
      },
      {
        id: userA2Id,
        email: "a2@armsphere.com",
        username: "usman_cocapt",
        fullName: "Usman Ali",
        role: UserRole.ATHLETE,
        isActive: true,
        province: "KP",
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userA2Id}`,
      },
      {
        id: userA3Id,
        email: "a3@armsphere.com",
        username: "danish_member",
        fullName: "Danish Afridi",
        role: UserRole.ATHLETE,
        isActive: true,
        province: "KP",
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userA3Id}`,
      },
      {
        id: userB1Id,
        email: "b1@armsphere.com",
        username: "bilal_capt",
        fullName: "Bilal Khan",
        role: UserRole.ATHLETE,
        isActive: true,
        province: "KP",
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userB1Id}`,
      },
      {
        id: userB2Id,
        email: "b2@armsphere.com",
        username: "zain_cocapt",
        fullName: "Zain Shah",
        role: UserRole.ATHLETE,
        isActive: true,
        province: "KP",
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userB2Id}`,
      },
      {
        id: userB3Id,
        email: "b3@armsphere.com",
        username: "haris_member",
        fullName: "Haris Khattak",
        role: UserRole.ATHLETE,
        isActive: true,
        province: "KP",
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userB3Id}`,
      },
      {
        id: refereeUserId,
        email: "referee@armsphere.com",
        username: "ref_tariq",
        fullName: "Referee Tariq Mahmood",
        role: UserRole.REFEREE,
        isActive: true,
        province: "KP",
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${refereeUserId}`,
      },
      {
        id: spectatorUserId,
        email: "spectator@armsphere.com",
        username: "fan_viewer",
        fullName: "Outside Viewer",
        role: UserRole.ATHLETE,
        isActive: true,
        province: "KP",
      },
    ];

    testDbStore.athleteProfiles = [
      {
        id: athleteA1Id,
        userId: userA1Id,
        displayName: "Muhammad Hamad Latif",
        weight: 84.5,
        weightClass: "85 kg",
        rightArmElo: 1520,
        leftArmElo: 1480,
        province: "KP",
        city: "Charsadda",
        status: "VERIFIED",
        isDeleted: false,
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userA1Id}`,
      },
      {
        id: athleteA2Id,
        userId: userA2Id,
        displayName: "Usman Ali",
        weight: 92.0,
        weightClass: "95 kg",
        rightArmElo: 1600,
        leftArmElo: 1550,
        province: "KP",
        city: "Peshawar",
        status: "VERIFIED",
        isDeleted: false,
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userA2Id}`,
      },
      {
        id: athleteA3Id,
        userId: userA3Id,
        displayName: "Danish Afridi",
        weight: 74.0,
        weightClass: "75 kg",
        rightArmElo: 1410,
        leftArmElo: 1430,
        province: "KP",
        city: "Mardan",
        status: "VERIFIED",
        isDeleted: false,
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userA3Id}`,
      },
      {
        id: athleteB1Id,
        userId: userB1Id,
        displayName: "Bilal Khan",
        weight: 85.0,
        weightClass: "85 kg",
        rightArmElo: 1510,
        leftArmElo: 1490,
        province: "KP",
        city: "Peshawar",
        status: "VERIFIED",
        isDeleted: false,
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userB1Id}`,
      },
      {
        id: athleteB2Id,
        userId: userB2Id,
        displayName: "Zain Shah",
        weight: 94.0,
        weightClass: "95 kg",
        rightArmElo: 1580,
        leftArmElo: 1540,
        province: "KP",
        city: "Nowshera",
        status: "VERIFIED",
        isDeleted: false,
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userB2Id}`,
      },
      {
        id: athleteB3Id,
        userId: userB3Id,
        displayName: "Haris Khattak",
        weight: 75.0,
        weightClass: "75 kg",
        rightArmElo: 1405,
        leftArmElo: 1425,
        province: "KP",
        city: "Kohat",
        status: "VERIFIED",
        isDeleted: false,
        profileQrCode: `ARMSPHERE-ATHLETE-QR:${userB3Id}`,
      },
    ];

    testDbStore.teams = [
      {
        id: teamAId,
        name: "Khyber Titans",
        description: "Premier Charsadda Armwrestling Squad",
        city: "Charsadda",
        region: "Khyber Pakhtunkhwa",
        wins: 0,
        losses: 0,
        draws: 0,
        clubWarWins: 0,
        clubWarLosses: 0,
        clubWarDraws: 0,
        createdAt: new Date(),
        updatedAt: new Date(),
      },
      {
        id: teamBId,
        name: "Peshawar Vipers",
        description: "Heavyweight Fortress",
        city: "Peshawar",
        region: "Khyber Pakhtunkhwa",
        wins: 0,
        losses: 0,
        draws: 0,
        clubWarWins: 0,
        clubWarLosses: 0,
        clubWarDraws: 0,
        createdAt: new Date(),
        updatedAt: new Date(),
      },
    ];

    testDbStore.teamMembers = [
      { id: "aaaaaaaa-0000-4000-8000-000000000001", teamId: teamAId, athleteId: athleteA1Id, role: "CAPTAIN", joinedAt: new Date() },
      { id: "aaaaaaaa-0000-4000-8000-000000000002", teamId: teamAId, athleteId: athleteA2Id, role: "CAPTAIN", joinedAt: new Date() },
      { id: "aaaaaaaa-0000-4000-8000-000000000003", teamId: teamAId, athleteId: athleteA3Id, role: "MEMBER", joinedAt: new Date() },
      { id: "bbbbbbbb-0000-4000-8000-000000000001", teamId: teamBId, athleteId: athleteB1Id, role: "CAPTAIN", joinedAt: new Date() },
      { id: "bbbbbbbb-0000-4000-8000-000000000002", teamId: teamBId, athleteId: athleteB2Id, role: "CAPTAIN", joinedAt: new Date() },
      { id: "bbbbbbbb-0000-4000-8000-000000000003", teamId: teamBId, athleteId: athleteB3Id, role: "MEMBER", joinedAt: new Date() },
    ];

    // Certified neutral referee AND also certify Captain A2 to test self-officiation rejection
    testDbStore.refereeCertifications = [
      {
        id: "cccccccc-0000-4000-8000-000000000001",
        userId: refereeUserId,
        issuingOrganizationId: orgId,
        certificationLevel: "NATIONAL_CHIEF",
        issuedAt: new Date(Date.now() - 86400000),
        expiresAt: new Date(Date.now() + 365 * 86400000),
        issuingBody: "Pakistan Armwrestling Federation (PAF)",
        status: "ACTIVE",
      },
      {
        id: "cccccccc-0000-4000-8000-000000000002",
        userId: userA2Id,
        issuingOrganizationId: orgId,
        certificationLevel: "PROVINCIAL",
        issuedAt: new Date(Date.now() - 86400000),
        expiresAt: new Date(Date.now() + 365 * 86400000),
        issuingBody: "Pakistan Armwrestling Federation (PAF)",
        status: "ACTIVE",
      },
    ];

    tokenA1 = signToken(userA1Id, UserRole.ATHLETE);
    tokenA2 = signToken(userA2Id, UserRole.ATHLETE);
    tokenA3 = signToken(userA3Id, UserRole.ATHLETE);
    tokenB1 = signToken(userB1Id, UserRole.ATHLETE);
    tokenB2 = signToken(userB2Id, UserRole.ATHLETE);
    tokenB3 = signToken(userB3Id, UserRole.ATHLETE);
    tokenReferee = signToken(refereeUserId, UserRole.REFEREE);
    tokenSpectator = signToken(spectatorUserId, UserRole.ATHLETE);

    for (const [uid, tok] of [
      [userA1Id, tokenA1],
      [userA2Id, tokenA2],
      [userA3Id, tokenA3],
      [userB1Id, tokenB1],
      [userB2Id, tokenB2],
      [userB3Id, tokenB3],
      [refereeUserId, tokenReferee],
      [spectatorUserId, tokenSpectator],
    ] as const) {
      testDbStore.userSessions.push({
        id: `sess-${uid}`,
        userId: uid,
        token: tok,
        expiresAt: new Date(Date.now() + 3600000),
      });
    }
  });

  it("enforces multi-captain parity, rejects non-captain mutations with 403, and completes a Friendly Club War end-to-end", async () => {
    // 1. Regular member A3 cannot create a challenge -> 403 Forbidden
    const forbiddenCreate = await request(app)
      .post("/api/team-challenges")
      .set("Authorization", `Bearer ${tokenA3}`)
      .send({
        challengerTeamId: teamAId,
        opponentTeamId: teamBId,
        mode: "FRIENDLY",
        bouts: [{ arm: "RIGHT", challengerAthleteId: athleteA1Id, weightCategory: "85 kg" }],
      });
    expect(forbiddenCreate.status).toBe(403);

    // 2. Co-Captain A2 creates a 3-bout Friendly Club War
    const createRes = await request(app)
      .post("/api/team-challenges")
      .set("Authorization", `Bearer ${tokenA2}`)
      .send({
        challengerTeamId: teamAId,
        opponentTeamId: teamBId,
        mode: "FRIENDLY",
        bouts: [
          { boutOrder: 1, arm: "RIGHT", challengerAthleteId: athleteA1Id, weightCategory: "85 kg" },
          { boutOrder: 2, arm: "LEFT", challengerAthleteId: athleteA2Id, weightCategory: "95 kg" },
          { boutOrder: 3, arm: "RIGHT", challengerAthleteId: athleteA3Id, weightCategory: "75 kg" },
        ],
      });

    expect(createRes.status).toBe(201);
    const challengeId = createRes.body.data.id;
    expect(createRes.body.data.status).toBe("PENDING_MIRROR");
    expect(createRes.body.data.bouts).toHaveLength(3);
    expect(createRes.body.data.bouts[0].challengerAthlete.eloRight).toBe(1520);
    expect(createRes.body.data.bouts[1].challengerAthlete.activeArmElo).toBe(1550);

    // Verify permanent profileQrCode is hidden from outside spectator
    const spectatorGet = await request(app)
      .get(`/api/team-challenges/${challengeId}`)
      .set("Authorization", `Bearer ${tokenSpectator}`);
    expect(spectatorGet.status).toBe(200);
    expect(spectatorGet.body.data.bouts[0].challengerAthlete.profileQrCode).toBeUndefined();

    // 3. Opponent Captain B1 counter-edits to drop Bout #3 and assign B1 & B2 to Bouts #1 and #2
    const bout1Id = createRes.body.data.bouts[0].id;
    const bout2Id = createRes.body.data.bouts[1].id;
    const bout3Id = createRes.body.data.bouts[2].id;

    const counterRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/counter-edit`)
      .set("Authorization", `Bearer ${tokenB1}`)
      .send({
        dropBoutIds: [bout3Id],
        updates: [
          { boutId: bout1Id, opponentAthleteId: athleteB1Id },
          { boutId: bout2Id, opponentAthleteId: athleteB2Id },
        ],
        notes: "Running 2-bout showcase card",
      });

    expect(counterRes.status).toBe(200);
    expect(counterRes.body.data.status).toBe("COUNTER_PROPOSED");
    expect(counterRes.body.data.activeBoutCount).toBe(2);

    // 4. Challenger Captain A1 approves the counter-proposal -> LINEUP_LOCKED
    const approveRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/approve-counter`)
      .set("Authorization", `Bearer ${tokenA1}`)
      .send({});
    expect(approveRes.status).toBe(200);
    expect(approveRes.body.data.status).toBe("LINEUP_LOCKED");

    // 5. Athlete Per-Bout Readiness Toggle (A1 marks READY; non-participant A3 is rejected with 403)
    const badReadiness = await request(app)
      .patch(`/api/team-challenges/${challengeId}/bouts/${bout1Id}/readiness`)
      .set("Authorization", `Bearer ${tokenA3}`)
      .send({ readiness: "READY" });
    expect(badReadiness.status).toBe(403);

    const goodReadiness = await request(app)
      .patch(`/api/team-challenges/${challengeId}/bouts/${bout1Id}/readiness`)
      .set("Authorization", `Bearer ${tokenA1}`)
      .send({ readiness: "READY" });
    expect(goodReadiness.status).toBe(200);
    expect(goodReadiness.body.data.bouts[0].challengerReadiness).toBe("READY");

    // 6. Canonical Captain-to-Captain Chat reuses exact same DIRECT conversation ID
    const chat1 = await request(app)
      .post(`/api/team-challenges/${challengeId}/captain-chat`)
      .set("Authorization", `Bearer ${tokenA1}`)
      .send({ targetCaptainUserId: userB1Id });
    expect(chat1.status).toBe(200);
    expect(chat1.body.data.conversationId).toBeTruthy();

    const chat2 = await request(app)
      .post(`/api/team-challenges/${challengeId}/captain-chat`)
      .set("Authorization", `Bearer ${tokenB1}`)
      .send({ targetCaptainUserId: userA1Id });
    expect(chat2.status).toBe(200);
    expect(chat2.body.data.conversationId).toBe(chat1.body.data.conversationId);

    // 7. Friendly 2-Captain Scorecard: Captain A1 submits -> Opponent Co-Captain B2 confirms
    const submitScoreRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/friendly-scorecard`)
      .set("Authorization", `Bearer ${tokenA1}`)
      .send({
        results: [
          { boutId: bout1Id, winnerSide: "CHALLENGER", scoreChallenger: 3, scoreOpponent: 1 },
          { boutId: bout2Id, winnerSide: "CHALLENGER", scoreChallenger: 3, scoreOpponent: 2 },
        ],
      });
    expect(submitScoreRes.status).toBe(200);
    expect(submitScoreRes.body.data.status).toBe("SCORECARD_PENDING");
    expect(submitScoreRes.body.data.challengerScore).toBe(2);
    expect(submitScoreRes.body.data.opponentScore).toBe(0);

    const confirmScoreRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/friendly-scorecard/confirm`)
      .set("Authorization", `Bearer ${tokenB2}`)
      .send({});
    expect(confirmScoreRes.status).toBe(200);
    expect(confirmScoreRes.body.data.status).toBe("COMPLETED");
    expect(confirmScoreRes.body.data.winnerTeamId).toBe(teamAId);
    expect(confirmScoreRes.body.data.challengerTeam.wins).toBe(1);
    expect(confirmScoreRes.body.data.opponentTeam.losses).toBe(1);

    // Individual athlete ELOs must NOT change in FRIENDLY mode
    const a1ProfileAfter = testDbStore.athleteProfiles.find((p) => p.id === athleteA1Id);
    expect(a1ProfileAfter.rightArmElo).toBe(1520);
  });

  it("enforces Certified Referee self-officiation guard, Profile QR verification, Official Scorepad ELO & 48h Override Team Record Reversal", async () => {
    // 1. Certified Referee Search excludes members of competing teams (userA2Id is excluded!)
    const certSearch = await request(app)
      .get(`/api/team-challenges/referees/certified?challengerTeamId=${teamAId}&opponentTeamId=${teamBId}`)
      .set("Authorization", `Bearer ${tokenA1}`);
    expect(certSearch.status).toBe(200);
    const returnedRefIds = certSearch.body.data.map((r: any) => r.userId);
    expect(returnedRefIds).toContain(refereeUserId);
    expect(returnedRefIds).not.toContain(userA2Id);

    // 2. Self-officiation Guard: attempting to create an OFFICIAL_RATED challenge with Captain A2 as referee fails with 403
    const selfRefAttempt = await request(app)
      .post("/api/team-challenges")
      .set("Authorization", `Bearer ${tokenA1}`)
      .send({
        challengerTeamId: teamAId,
        opponentTeamId: teamBId,
        mode: "OFFICIAL_RATED",
        refereeUserId: userA2Id,
        bouts: [{ arm: "RIGHT", challengerAthleteId: athleteA1Id, weightCategory: "85 kg" }],
      });
    expect(selfRefAttempt.status).toBe(403);

    // 3. Create 1-bout OFFICIAL_RATED Club War and mirror-match
    const createRes = await request(app)
      .post("/api/team-challenges")
      .set("Authorization", `Bearer ${tokenA1}`)
      .send({
        challengerTeamId: teamAId,
        opponentTeamId: teamBId,
        mode: "OFFICIAL_RATED",
        bouts: [{ boutOrder: 1, arm: "RIGHT", challengerAthleteId: athleteA1Id, weightCategory: "85 kg" }],
      });
    expect(createRes.status).toBe(201);
    const challengeId = createRes.body.data.id;
    const boutId = createRes.body.data.bouts[0].id;

    const mirrorRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/mirror-match`)
      .set("Authorization", `Bearer ${tokenB1}`)
      .send({
        assignments: [{ boutId, opponentAthleteId: athleteB1Id }],
      });
    expect(mirrorRes.status).toBe(200);
    expect(mirrorRes.body.data.status).toBe("LINEUP_LOCKED");

    // 4. Invite neutral certified referee -> referee responds ACCEPT -> 2-captain schedule confirm -> SCHEDULED
    const inviteRefRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/referee/invite`)
      .set("Authorization", `Bearer ${tokenA1}`)
      .send({ refereeUserId });
    expect(inviteRefRes.status).toBe(200);
    expect(inviteRefRes.body.data.refereeStatus).toBe("INVITED");

    const refAssignmentsBefore = await request(app)
      .get("/api/referee/assignments")
      .set("Authorization", `Bearer ${tokenReferee}`);
    expect(refAssignmentsBefore.status).toBe(200);
    expect(refAssignmentsBefore.body.data.invited).toHaveLength(1);

    const respondRefRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/referee/respond`)
      .set("Authorization", `Bearer ${tokenReferee}`)
      .send({ action: "ACCEPT" });
    expect(respondRefRes.status).toBe(200);
    expect(respondRefRes.body.data.refereeStatus).toBe("ACCEPTED");

    const propSched = await request(app)
      .post(`/api/team-challenges/${challengeId}/schedule/propose`)
      .set("Authorization", `Bearer ${tokenA1}`)
      .send({
        scheduledAt: new Date(Date.now() + 86400000).toISOString(),
        venue: "Qayyum Sports Complex Arena",
        city: "Peshawar",
      });
    expect(propSched.status).toBe(200);
    expect(propSched.body.data.status).toBe("SCHEDULE_PROPOSED");

    const confSched = await request(app)
      .post(`/api/team-challenges/${challengeId}/schedule/confirm`)
      .set("Authorization", `Bearer ${tokenB2}`)
      .send({});
    expect(confSched.status).toBe(200);
    expect(confSched.body.data.status).toBe("SCHEDULED");

    // 5. Permanent Profile QR Pre-Bout Verification by Referee
    const qrVerifyRed = await request(app)
      .post(`/api/team-challenges/${challengeId}/bouts/${boutId}/verify-qr`)
      .set("Authorization", `Bearer ${tokenReferee}`)
      .send({ qrPayload: `ARMSPHERE-ATHLETE-QR:${userA1Id}` });
    expect(qrVerifyRed.status).toBe(200);
    expect(qrVerifyRed.body.data.verified).toBe(true);
    expect(qrVerifyRed.body.data.corner).toBe("RED");
    expect(qrVerifyRed.body.data.badgeLabel).toBe(
      "Verified for Club War Bout #1 • Red Corner"
    );

    // 6. Referee certifies Official Bout Result (A1 defeats B1 3-1)
    const boutResultRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/bouts/${boutId}/result`)
      .set("Authorization", `Bearer ${tokenReferee}`)
      .send({
        winnerId: athleteA1Id,
        scoreLine: "3-1",
      });
    expect(boutResultRes.status).toBe(200);
    const originalMatchId = boutResultRes.body.matchId;
    expect(boutResultRes.body.data.status).toBe("COMPLETED");
    expect(boutResultRes.body.data.challengerScore).toBe(1);
    expect(boutResultRes.body.data.opponentScore).toBe(0);
    expect(boutResultRes.body.data.winnerTeamId).toBe(teamAId);
    expect(boutResultRes.body.data.challengerTeam.wins).toBe(1);
    expect(boutResultRes.body.data.opponentTeam.losses).toBe(1);

    // Athlete ELOs updated in OFFICIAL_RATED mode
    const a1AfterWin = testDbStore.athleteProfiles.find((p) => p.id === athleteA1Id);
    const b1AfterLoss = testDbStore.athleteProfiles.find((p) => p.id === athleteB1Id);
    expect(a1AfterWin.rightArmElo).toBeGreaterThan(1520);
    expect(b1AfterLoss.rightArmElo).toBeLessThan(1510);

    // Duplicate submission for the same bout returns 409 TEAM_CHALLENGE_BOUT_CONFLICT with canOverride: true
    const dupRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/bouts/${boutId}/result`)
      .set("Authorization", `Bearer ${tokenReferee}`)
      .send({
        winnerId: athleteA1Id,
        scoreLine: "3-1",
      });
    expect(dupRes.status).toBe(409);
    expect(dupRes.body.code).toBe("TEAM_CHALLENGE_BOUT_CONFLICT");
    expect(dupRes.body.canOverride).toBe(true);

    // 7. Referee executes 48-hour Atomic Override flipping winner to B1 (1-3)
    const overrideRes = await request(app)
      .post(`/api/team-challenges/${challengeId}/bouts/${boutId}/result`)
      .set("Authorization", `Bearer ${tokenReferee}`)
      .send({
        winnerId: athleteB1Id,
        scoreLine: "1-3",
        submissionMode: "OVERRIDE",
        targetMatchId: originalMatchId,
        overrideReason: "Video review confirmed elbow foul on pin 3; Bout awarded to Blue Corner.",
      });
    expect(overrideRes.status).toBe(200);
    expect(overrideRes.body.data.challengerScore).toBe(0);
    expect(overrideRes.body.data.opponentScore).toBe(1);
    expect(overrideRes.body.data.winnerTeamId).toBe(teamBId);

    // Team records atomically reversed old win/loss and applied new win/loss!
    expect(overrideRes.body.data.challengerTeam.wins).toBe(0);
    expect(overrideRes.body.data.challengerTeam.losses).toBe(1);
    expect(overrideRes.body.data.opponentTeam.wins).toBe(1);
    expect(overrideRes.body.data.opponentTeam.losses).toBe(0);

    // Individual athlete ELOs reversed and applied for B1 winning
    const a1AfterOverride = testDbStore.athleteProfiles.find((p) => p.id === athleteA1Id);
    const b1AfterOverride = testDbStore.athleteProfiles.find((p) => p.id === athleteB1Id);
    expect(a1AfterOverride.rightArmElo).toBeLessThan(1520);
    expect(b1AfterOverride.rightArmElo).toBeGreaterThan(1510);
  });
});
