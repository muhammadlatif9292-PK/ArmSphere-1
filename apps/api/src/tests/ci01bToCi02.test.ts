import { describe, it, expect, beforeEach, vi } from "vitest";
import { testDbStore } from "./setup.js";
import request from "supertest";
import { app } from "../app.js";
import { MatchService } from "../services/match.js";
import { AthleteService } from "../services/athlete.js";
import { RankingsService } from "../services/rankings.js";
import { NotificationService } from "../services/notification.js";
import { runDueScheduledJobs, scheduleJob, SCHEDULED_JOB_TYPES } from "../services/scheduledJobs.js";
import { resolveMatchedTournamentBout } from "../utils/tournamentBoutJoin.js";
import { computeDeduplicatedCareerRecord, buildDeduplicatedHeadToHead } from "../utils/careerRecord.js";
import {
  resolveAthleteCountry,
  filterAndPaginateLeaderboard,
  parseLeaderboardCursor,
} from "../utils/leaderboardUtils.js";
import { UserRole } from "@armsphere/types";
import { generateAccessToken } from "@armsphere/cryptography";
import env from "../config/env.js";

describe("CI-01B, CI-01C, CI-01D & CI-02 Verification Suite", () => {
  const refUserId = "11111111-1111-4111-8111-111111111111";
  const athUserA = "22222222-2222-4222-8222-222222222222";
  const athUserB = "33333333-3333-4333-8333-333333333333";
  const athProfileA = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
  const athProfileB = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
  const eventId = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee";
  const bracketRightId = "12121212-1212-4121-8121-121212121212";
  const bracketLeftId = "13131313-1313-4131-8131-131313131313";
  const tourneyBoutRightId = "14141414-1414-4141-8141-141414141414";
  const tourneyBoutLeftId = "15151515-1515-4151-8151-151515151515";

  beforeEach(() => {
    RankingsService.clearCache();
    testDbStore.users.push(
      {
        id: refUserId,
        email: "ref@pk.test",
        username: "ref_pk",
        fullName: "Referee Tariq",
        role: UserRole.REFEREE,
        isActive: true,
      },
      {
        id: athUserA,
        email: "athA@pk.test",
        username: "ath_a",
        fullName: "Usman Khan",
        role: UserRole.ATHLETE,
        isActive: true,
      },
      {
        id: athUserB,
        email: "athB@pk.test",
        username: "ath_b",
        fullName: "Bilal Ahmed",
        role: UserRole.ATHLETE,
        isActive: true,
      }
    );

    testDbStore.athleteProfiles.push(
      {
        id: athProfileA,
        userId: athUserA,
        displayName: "Usman Khan",
        province: "Punjab",
        city: "Lahore",
        weightClass: "85kg",
        weight: 84,
        gender: "MALE",
        dateOfBirth: new Date("1995-04-10"),
        leftArmElo: 1520,
        rightArmElo: 1620,
        isSearchable: true,
        isDeleted: false,
      },
      {
        id: athProfileB,
        userId: athUserB,
        displayName: "Bilal Ahmed",
        province: "Sindh",
        city: "Karachi",
        weightClass: "85kg",
        weight: 83,
        gender: "MALE",
        dateOfBirth: new Date("1996-08-22"),
        leftArmElo: 1480,
        rightArmElo: 1490,
        isSearchable: true,
        isDeleted: false,
      }
    );

    testDbStore.events.push({
      id: eventId,
      name: "Pakistan National Armwrestling Open",
      province: "Punjab",
      city: "Lahore",
      venueName: "Nishtar Park Arena",
      status: "PUBLISHED",
    });

    testDbStore.brackets.push(
      {
        id: bracketRightId,
        eventId,
        name: "85kg Senior Right",
        division: "SENIOR",
        weightClass: "85kg",
        arm: "RIGHT",
        status: "ACTIVE",
      },
      {
        id: bracketLeftId,
        eventId,
        name: "85kg Senior Left",
        division: "SENIOR",
        weightClass: "85kg",
        arm: "LEFT",
        status: "ACTIVE",
      }
    );
  });

  // =========================================================================
  // CI-01B: Tournament-Bout Enrichment Join Correction
  // =========================================================================
  describe("CI-01B: Tournament-Bout Enrichment Join Correction", () => {
    it("never falsely attaches tournament metadata to a standalone match between the same two athletes", async () => {
      testDbStore.tournamentMatches.push({
        id: tourneyBoutRightId,
        bracketId: bracketRightId,
        round: 2,
        matchIndex: 1,
        bracketType: "PRIMARY",
        athleteAId: athProfileA,
        athleteBId: athProfileB,
        winnerId: athProfileA,
        scoreLine: "3-0",
        status: "COMPLETED",
        refereeId: refUserId,
        createdAt: new Date(),
        updatedAt: new Date(),
      });

      const standaloneMatchId = "16161616-1616-4161-8161-161616161616";
      testDbStore.matches.push({
        id: standaloneMatchId,
        challengerId: athProfileA,
        opponentId: athProfileB,
        arm: "RIGHT",
        refereeId: refUserId,
        winnerId: athProfileB,
        scoreLine: "1-3",
        status: "VERIFIED",
        matchContext: "STANDALONE",
        province: "Punjab",
        createdAt: new Date(),
        verifiedAt: new Date(),
      });

      const enriched = await MatchService.getMatchById(standaloneMatchId);
      expect(enriched.matchContext).toBe("STANDALONE");
      expect(enriched.isEventMatch).toBe(false);
      expect(enriched.eventId).toBeNull();
      expect(enriched.eventName).toBeNull();
      expect(enriched.bracketId).toBeNull();
      expect(enriched.tournamentBoutId).toBeNull();
    });

    it("resolves tournament bout using real athleteAId/athleteBId columns and arm/round constraints for TOURNAMENT-context matches", () => {
      const tmRight = {
        id: tourneyBoutRightId,
        bracketId: bracketRightId,
        round: 2,
        athleteAId: athProfileA,
        athleteBId: athProfileB,
        winnerId: athProfileA,
        scoreLine: "3-1",
      };
      const tmLeft = {
        id: tourneyBoutLeftId,
        bracketId: bracketLeftId,
        round: 2,
        athleteAId: athProfileA,
        athleteBId: athProfileB,
        winnerId: athProfileB,
        scoreLine: "1-3",
      };
      const tmById = new Map([
        [tmRight.id, tmRight],
        [tmLeft.id, tmLeft],
      ]);
      const bracketById = new Map([
        [bracketRightId, { id: bracketRightId, eventId, arm: "RIGHT", division: "SENIOR" }],
        [bracketLeftId, { id: bracketLeftId, eventId, arm: "LEFT", division: "SENIOR" }],
      ]);

      // Matches LEFT arm bout accurately instead of colliding with RIGHT arm bout
      const matched = resolveMatchedTournamentBout(
        {
          id: "mirror-match-left",
          challengerId: athProfileB, // reversed corner order still matches same pair
          opponentId: athProfileA,
          arm: "LEFT",
          matchContext: "TOURNAMENT",
          tournamentId: eventId,
          roundNumber: 2,
        },
        tmById,
        [tmRight, tmLeft],
        bracketById
      );
      expect(matched?.id).toBe(tourneyBoutLeftId);
    });
  });

  // =========================================================================
  // CI-01C: Athlete Career Record & H2H Deduplication + Bracket Arm Resolution
  // =========================================================================
  describe("CI-01C: Career Record & H2H Deduplication + Bracket Arm Resolution", () => {
    it("does not double-count a tournament bout mirrored in matches via tournamentBoutId and resolves LEFT arm from brackets", async () => {
      // 1. Right-arm tournament bout mirrored into `matches` with a different UUID and `tournamentBoutId`
      testDbStore.tournamentMatches.push(
        {
          id: tourneyBoutRightId,
          bracketId: bracketRightId,
          round: 1,
          matchIndex: 1,
          bracketType: "PRIMARY",
          athleteAId: athProfileA,
          athleteBId: athProfileB,
          winnerId: athProfileA,
          scoreLine: "3-1",
          status: "COMPLETED",
          refereeId: refUserId,
          createdAt: new Date(),
          updatedAt: new Date(),
        },
        // 2. Left-arm tournament bout ONLY in tournamentMatches (no `arm` column on tm; arm lives on bracketLeftId = LEFT!)
        {
          id: tourneyBoutLeftId,
          bracketId: bracketLeftId,
          round: 1,
          matchIndex: 1,
          bracketType: "PRIMARY",
          athleteAId: athProfileA,
          athleteBId: athProfileB,
          winnerId: athProfileA,
          scoreLine: "3-0",
          status: "COMPLETED",
          refereeId: refUserId,
          createdAt: new Date(),
          updatedAt: new Date(),
        },
        // 3. BYE advancement (athleteBId = null) -> must NOT count as a competitive win
        {
          id: "17171717-1717-4171-8171-171717171717",
          bracketId: bracketRightId,
          round: 1,
          matchIndex: 2,
          bracketType: "PRIMARY",
          athleteAId: athProfileA,
          athleteBId: null,
          winnerId: athProfileA,
          scoreLine: "BYE",
          status: "COMPLETED",
          createdAt: new Date(),
          updatedAt: new Date(),
        }
      );

      // Canonical mirror in `matches` for tourneyBoutRightId
      testDbStore.matches.push({
        id: "18181818-1818-4181-8181-181818181818",
        challengerId: athProfileA,
        opponentId: athProfileB,
        arm: "RIGHT",
        refereeId: refUserId,
        winnerId: athProfileA,
        scoreLine: "3-1",
        status: "VERIFIED",
        matchContext: "TOURNAMENT",
        tournamentId: eventId,
        tournamentBoutId: tourneyBoutRightId,
        createdAt: new Date(),
        verifiedAt: new Date(),
      });

      const profileA = await AthleteService.getProfileByUserId(athProfileA);
      expect(profileA.wins).toBe(2); // 1 Right (deduplicated!) + 1 Left (resolved from bracket!), BYE excluded
      expect(profileA.losses).toBe(0);
      expect(profileA.rightArmWins).toBe(1);
      expect(profileA.leftArmWins).toBe(1);

      // Head-to-Head must also deduplicate and resolve Left arm from bracket
      const compare = await AthleteService.compareAthletes(athProfileA, athProfileB);
      expect(compare.headToHead.totalEncounters).toBe(2);
      expect(compare.headToHead.athlete1Wins).toBe(2);
      expect(compare.headToHead.rightArmAthlete1Wins).toBe(1);
      expect(compare.headToHead.leftArmAthlete1Wins).toBe(1);

      // Match history listing must not emit duplicate cards for the mirrored bout
      const history = await MatchService.getAthleteMatches(athProfileA, { limit: 20, offset: 0 });
      expect(history.length).toBe(2);
    });

    it("pure helper excludes superseded matches and deduplicates cleanly", () => {
      const summary = computeDeduplicatedCareerRecord({
        candidateIds: [athProfileA],
        verifiedMatches: [
          {
            id: "m-old",
            arm: "RIGHT",
            winnerId: athProfileB,
            status: "VERIFIED",
            supersededByMatchId: "m-new",
          },
          {
            id: "m-new",
            arm: "RIGHT",
            winnerId: athProfileA,
            status: "VERIFIED",
            tournamentBoutId: "tm-1",
          },
        ],
        completedTourneyMatches: [
          {
            id: "tm-1",
            bracketId: "b-right",
            athleteAId: athProfileA,
            athleteBId: athProfileB,
            winnerId: athProfileA,
            status: "COMPLETED",
          },
          {
            id: "tm-2",
            bracketId: "b-left",
            athleteAId: athProfileA,
            athleteBId: athProfileB,
            winnerId: athProfileB,
            status: "COMPLETED",
          },
        ],
        bracketArmById: new Map([
          ["b-right", "RIGHT"],
          ["b-left", "LEFT"],
        ]),
      });

      expect(summary.wins).toBe(1);
      expect(summary.losses).toBe(1);
      expect(summary.rightArmWins).toBe(1);
      expect(summary.leftArmLosses).toBe(1);
      expect(summary.deduplicatedCount).toBe(1);
    });

    it("pure H2H helper preserves deduplication and arm attribution", () => {
      const h2h = buildDeduplicatedHeadToHead({
        athlete1Ids: [athProfileA],
        athlete2Ids: [athProfileB],
        sanctionedMatches: [
          {
            id: "m-1",
            challengerId: athProfileA,
            opponentId: athProfileB,
            winnerId: athProfileA,
            arm: "RIGHT",
            scoreLine: "3-0",
            status: "VERIFIED",
            tournamentBoutId: "tm-1",
          },
        ],
        tournamentMatches: [
          {
            id: "tm-1",
            bracketId: "b-right",
            athleteAId: athProfileA,
            athleteBId: athProfileB,
            winnerId: athProfileA,
            scoreLine: "3-0",
            status: "COMPLETED",
          },
          {
            id: "tm-2",
            bracketId: "b-left",
            athleteAId: athProfileA,
            athleteBId: athProfileB,
            winnerId: athProfileB,
            scoreLine: "0-3",
            status: "COMPLETED",
          },
        ],
        bracketArmById: new Map([
          ["b-right", "RIGHT"],
          ["b-left", "LEFT"],
        ]),
      });

      expect(h2h.combinedMatches.length).toBe(2);
      expect(h2h.rightArmAthlete1Wins).toBe(1);
      expect(h2h.leftArmAthlete2Wins).toBe(1);
    });
  });

  // =========================================================================
  // CI-01D: Leaderboard Filters, Country & Cursor-Safe Rankings
  // =========================================================================
  describe("CI-01D: Leaderboard Filters, Real Country & Cursor-Safe True Ranks", () => {
    beforeEach(() => {
      RankingsService.clearCache();
      testDbStore.athleteProfiles = [
        {
          id: "00000000-0000-4000-8000-000000000001",
          userId: "u-1",
          displayName: "Zainab Malik",
          province: "Punjab",
          weightClass: "65kg",
          weight: 63,
          gender: "FEMALE",
          dateOfBirth: new Date("1999-05-01"),
          leftArmElo: 1800,
          rightArmElo: 1850,
          isSearchable: true,
          isDeleted: false,
        },
        {
          id: "00000000-0000-4000-8000-000000000002",
          userId: "u-2",
          displayName: "Devon Ontario",
          province: "ON",
          weightClass: "105kg+",
          weight: 118,
          gender: "MALE",
          dateOfBirth: new Date("1988-02-14"),
          leftArmElo: 1750,
          rightArmElo: 1800,
          isSearchable: true,
          isDeleted: false,
        },
        {
          id: "00000000-0000-4000-8000-000000000003",
          userId: "u-3",
          displayName: "Hamza Junior",
          province: "Sindh",
          weightClass: "85kg",
          weight: 82,
          gender: "MALE",
          dateOfBirth: new Date("2008-06-15"),
          leftArmElo: 1650,
          rightArmElo: 1700,
          isSearchable: true,
          isDeleted: false,
        },
        {
          id: "00000000-0000-4000-8000-000000000004",
          userId: "u-4",
          displayName: "Tariq Lahore",
          province: "Punjab",
          weightClass: "85kg",
          weight: 84,
          gender: "MALE",
          dateOfBirth: new Date("1994-03-10"),
          leftArmElo: 1550,
          rightArmElo: 1600,
          isSearchable: true,
          isDeleted: false,
        },
        {
          id: "00000000-0000-4000-8000-000000000005",
          userId: "u-5",
          displayName: "Hidden Athlete",
          province: "Punjab",
          weightClass: "85kg",
          weight: 85,
          gender: "MALE",
          dateOfBirth: new Date("1994-03-10"),
          leftArmElo: 1999,
          rightArmElo: 1999,
          isSearchable: false,
          isDeleted: false,
        },
      ];
    });

    it("resolves Pakistan vs Canada accurately instead of hardcoding Canada, and filters by country", async () => {
      expect(resolveAthleteCountry({ province: "Punjab" })).toBe("Pakistan");
      expect(resolveAthleteCountry({ province: "ON" })).toBe("Canada");

      const pkBoard = await RankingsService.getLeaderboard({ arm: "RIGHT", country: "Pakistan" });
      expect(pkBoard.items.every((i) => i.country === "Pakistan")).toBe(true);
      expect(pkBoard.items.map((i) => i.displayName)).toEqual([
        "Zainab Malik",
        "Hamza Junior",
        "Tariq Lahore",
      ]);

      const caBoard = await RankingsService.getLeaderboard({ arm: "RIGHT", country: "Canada" });
      expect(caBoard.items.length).toBe(1);
      expect(caBoard.items[0].displayName).toBe("Devon Ontario");
      expect(caBoard.items[0].country).toBe("Canada");
    });

    it("filters by weightClass beyond top limit+1 rows, filters division accurately, and preserves true rank across cursor pages", async () => {
      // With limit=1 and weightClass='85kg', top 2 overall (Zainab 65kg, Devon 105kg+) would have
      // previously exhausted limit+1 before seeing Hamza & Tariq!
      const page1 = await RankingsService.getLeaderboard({
        arm: "RIGHT",
        weightClass: "85kg",
        limit: 1,
      });
      expect(page1.items.length).toBe(1);
      expect(page1.items[0].displayName).toBe("Hamza Junior");
      expect(page1.items[0].rank).toBe(1);
      expect(page1.totalCount).toBe(2);
      expect(page1.nextCursor).toBe("1700_00000000-0000-4000-8000-000000000003");

      const page2 = await RankingsService.getLeaderboard({
        arm: "RIGHT",
        weightClass: "85kg",
        limit: 1,
        cursor: page1.nextCursor,
      });
      expect(page2.items.length).toBe(1);
      expect(page2.items[0].displayName).toBe("Tariq Lahore");
      expect(page2.items[0].rank).toBe(2); // Cursor-safe true rank (NOT reset to 1!)
      expect(page2.nextCursor).toBeUndefined();

      // Division filtering: FEMALE and JUNIOR
      const femaleBoard = await RankingsService.getLeaderboard({ arm: "RIGHT", division: "FEMALE" });
      expect(femaleBoard.items.map((i) => i.displayName)).toEqual(["Zainab Malik"]);
      expect(femaleBoard.items[0].division).toBe("FEMALE");

      const juniorBoard = await RankingsService.getLeaderboard({ arm: "RIGHT", division: "JUNIOR" });
      expect(juniorBoard.items.map((i) => i.displayName)).toEqual(["Hamza Junior"]);
      expect(juniorBoard.items[0].division).toBe("JUNIOR");
    });

    it("rejects malformed pagination cursors with 400 BadRequestError", async () => {
      expect(parseLeaderboardCursor("not_a_valid_cursor")).toBeNull();

      const token = generateAccessToken(athUserA, "athA@pk.test", UserRole.ATHLETE, env.JWT_ACCESS_SECRET);
      const res = await request(app)
        .get("/rankings/leaderboard?arm=RIGHT&cursor=badcursor")
        .set("Authorization", `Bearer ${token}`);
      expect(res.status).toBe(400);
    });

    it("pure filterAndPaginateLeaderboard excludes non-searchable rows and sorts ties by ID", () => {
      const res = filterAndPaginateLeaderboard(
        [
          { id: "b", displayName: "B", leftArmElo: 1500, rightArmElo: 1500, province: "Punjab", isSearchable: true },
          { id: "a", displayName: "A", leftArmElo: 1500, rightArmElo: 1500, province: "Punjab", isSearchable: true },
          { id: "c", displayName: "C", leftArmElo: 1900, rightArmElo: 1900, province: "Punjab", isSearchable: false },
        ],
        { arm: "RIGHT", limit: 1, cursor: { elo: 1500, athleteId: "a" } }
      );
      expect(res.totalCount).toBe(2);
      expect(res.items.length).toBe(1);
      expect(res.items[0].id).toBe("b");
      expect(res.items[0].rank).toBe(2);
    });
  });

  // =========================================================================
  // CI-02: Notification Delivery Reliability & Fallback Receipts
  // =========================================================================
  describe("CI-02: Notification Reliability, Fallback & Receipt Reconciliation", () => {
    it("isolates push failure inside createNotification, records RETRY_SCHEDULED, and falls back to email", async () => {
      const pushSpy = vi
        .spyOn(NotificationService, "simulatePushSend")
        .mockRejectedValueOnce(new Error("FCM temporary 503"));
      const emailSpy = vi
        .spyOn(NotificationService, "simulateEmailSend")
        .mockResolvedValueOnce({ success: true, timestamp: new Date() });

      try {
        const created = await NotificationService.createNotification({
          userId: athUserA,
          title: "Match Verified",
          content: "Your bout result has been verified.",
          priority: "HIGH",
          category: "MATCH",
        });

        // Caller did NOT crash; in_app is delivered, push is RETRY_SCHEDULED, fallback email DELIVERED
        expect(created.deliveryReceipts.in_app).toBe("DELIVERED");
        expect(created.deliveryReceipts.push).toBe("RETRY_SCHEDULED");
        expect(created.deliveryReceipts.email).toBe("DELIVERED");
        expect(pushSpy).toHaveBeenCalledTimes(1);
        expect(emailSpy).toHaveBeenCalledTimes(1);
      } finally {
        pushSpy.mockRestore();
        emailSpy.mockRestore();
      }
    });

    it("reconciles notification push receipt to DELIVERED when PUSH_RETRY succeeds", async () => {
      const notifId = "19191919-1919-4191-8191-191919191919";
      testDbStore.notifications.push({
        id: notifId,
        userId: athUserA,
        title: "Bout Called",
        content: "Report to Table 1",
        priority: "CRITICAL",
        category: "TOURNAMENT",
        status: "UNREAD",
        deliveryReceipts: { in_app: "DELIVERED", push: "RETRY_SCHEDULED" },
        retryCount: 1,
        maxRetries: 3,
        createdAt: new Date(),
        updatedAt: new Date(),
      });

      await scheduleJob(SCHEDULED_JOB_TYPES.PUSH_RETRY, new Date(Date.now() - 1000), {
        userId: athUserA,
        title: "Bout Called",
        content: "Report to Table 1",
        metadata: { notificationId: notifId },
        attemptCount: 1,
      });

      await runDueScheduledJobs();

      const updatedNotif = testDbStore.notifications.find((n: any) => n.id === notifId);
      expect(updatedNotif?.deliveryReceipts?.push).toBe("DELIVERED");
    });
  });
});
