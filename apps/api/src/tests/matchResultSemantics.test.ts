import { describe, it, expect } from "vitest";
import {
  classifyMatchStatus,
  evaluateMatchResultSemantics,
  formatMatchScoreForNotification,
  isContestedMatchStatus,
  isOfficialResultStatus,
  normalizeSubmittedScoreLine,
} from "../utils/matchResultSemantics.js";
import { buildHistoricalScoreConflictReport } from "../scripts/diagnoseMatchScoreConflicts.js";

describe("CI-01A: Match Result Semantics & Lifecycle Classification", () => {
  describe("Real match-status lifecycle across all three registries", () => {
    it("classifies standard matches table statuses accurately", () => {
      expect(classifyMatchStatus("VERIFIED", "MATCHES")).toBe("OFFICIAL_RESULT");
      expect(classifyMatchStatus("COMPLETED", "MATCHES")).toBe("OFFICIAL_RESULT");
      expect(classifyMatchStatus("DISPUTED", "MATCHES")).toBe("CONTESTED");
      expect(classifyMatchStatus("PENDING_VERIFICATION", "MATCHES")).toBe("PENDING_OR_LIVE");
      expect(classifyMatchStatus("OVERRIDDEN", "MATCHES")).toBe("INVALID_OR_SUPERSEDED");
      expect(classifyMatchStatus("VOID", "MATCHES")).toBe("INVALID_OR_SUPERSEDED");
      expect(classifyMatchStatus("VOIDED", "MATCHES")).toBe("INVALID_OR_SUPERSEDED");
      expect(isOfficialResultStatus("VERIFIED", "MATCHES")).toBe(true);
      expect(isOfficialResultStatus("DISPUTED", "MATCHES")).toBe(false);
      expect(isContestedMatchStatus("DISPUTED", "MATCHES")).toBe(true);
    });

    it("classifies tournament_matches table statuses accurately", () => {
      expect(classifyMatchStatus("COMPLETED", "TOURNAMENT_MATCHES")).toBe("OFFICIAL_RESULT");
      expect(classifyMatchStatus("VERIFIED", "TOURNAMENT_MATCHES")).toBe("OFFICIAL_RESULT");
      expect(classifyMatchStatus("PENDING", "TOURNAMENT_MATCHES")).toBe("PENDING_OR_LIVE");
      expect(classifyMatchStatus("READY", "TOURNAMENT_MATCHES")).toBe("PENDING_OR_LIVE");
      expect(classifyMatchStatus("CALLED", "TOURNAMENT_MATCHES")).toBe("PENDING_OR_LIVE");
      expect(classifyMatchStatus("BYE", "TOURNAMENT_MATCHES")).toBe("NON_COMPETITIVE");
      expect(classifyMatchStatus("CANCELLED", "TOURNAMENT_MATCHES")).toBe("INVALID_OR_SUPERSEDED");
    });

    it("classifies team_challenge_bouts table statuses accurately", () => {
      expect(classifyMatchStatus("COMPLETED", "TEAM_CHALLENGE_BOUTS")).toBe("OFFICIAL_RESULT");
      expect(classifyMatchStatus("NOMINATED", "TEAM_CHALLENGE_BOUTS")).toBe("PENDING_OR_LIVE");
      expect(classifyMatchStatus("MATCHED", "TEAM_CHALLENGE_BOUTS")).toBe("PENDING_OR_LIVE");
      expect(classifyMatchStatus("DROPPED", "TEAM_CHALLENGE_BOUTS")).toBe("INVALID_OR_SUPERSEDED");
    });
  });

  describe("Result method taxonomy (UNKNOWN default, never fabricated REFEREE_DECISION)", () => {
    it("defaults missing or blank scorelines to UNKNOWN, never REFEREE_DECISION", () => {
      const missing = evaluateMatchResultSemantics({
        scoreLine: null,
        winnerId: "ath-a",
        challengerId: "ath-a",
        opponentId: "ath-b",
        status: "VERIFIED",
      });
      expect(missing.resultMethod).toBe("UNKNOWN");
      expect(missing.resultMethod).not.toBe("REFEREE_DECISION");
      expect(missing.scoreOrientationStatus).toBe("MISSING");
      expect(missing.parsedScoreA).toBeNull();
      expect(missing.parsedScoreB).toBeNull();
      expect(missing.scoreUnit).toBeNull();
      expect(missing.pinDominanceAvailable).toBe(false);

      const blank = evaluateMatchResultSemantics({
        scoreLine: "   ",
        winnerId: "ath-a",
        challengerId: "ath-a",
        opponentId: "ath-b",
        status: "COMPLETED",
        source: "TOURNAMENT_MATCHES",
      });
      expect(blank.resultMethod).toBe("UNKNOWN");
      expect(blank.rawScoreLine).toBeNull();
    });

    it("returns REFEREE_DECISION only when explicitly provided via winMethod", () => {
      const explicit = evaluateMatchResultSemantics({
        scoreLine: null,
        winnerId: "ath-a",
        challengerId: "ath-a",
        opponentId: "ath-b",
        status: "COMPLETED",
        winMethod: "REFEREE_DECISION",
      });
      expect(explicit.resultMethod).toBe("REFEREE_DECISION");
      expect(explicit.parsedScoreA).toBeNull();
      expect(explicit.parsedScoreB).toBeNull();
    });

    it("classifies explicit non-numeric outcomes without fabricating numeric scores", () => {
      const forfeit = evaluateMatchResultSemantics({
        scoreLine: "Forfeit / Injury",
        winnerId: "ath-a",
        challengerId: "ath-a",
        opponentId: "ath-b",
        status: "COMPLETED",
        source: "TOURNAMENT_MATCHES",
      });
      expect(forfeit.resultMethod).toBe("FORFEIT_INJURY");
      expect(forfeit.scoreOrientationStatus).toBe("NON_NUMERIC");
      expect(forfeit.parsedScoreA).toBeNull();
      expect(forfeit.parsedScoreB).toBeNull();
      expect(forfeit.pinDominanceAvailable).toBe(false);

      const walkover = evaluateMatchResultSemantics({
        scoreLine: "3-0 (W/O)",
        winnerId: "ath-b",
        challengerId: "ath-a",
        opponentId: "ath-b",
        status: "COMPLETED",
        source: "TOURNAMENT_MATCHES",
      });
      expect(walkover.resultMethod).toBe("WALKOVER");
      expect(walkover.scoreOrientationStatus).toBe("NON_NUMERIC");
      expect(walkover.parsedScoreA).toBeNull();
      expect(walkover.parsedScoreB).toBeNull();

      const bye = evaluateMatchResultSemantics({
        scoreLine: "BYE • AUTO-ADVANCE",
        winnerId: "ath-a",
        challengerId: "ath-a",
        opponentId: null,
        status: "BYE",
        source: "TOURNAMENT_MATCHES",
      });
      expect(bye.resultMethod).toBe("BYE");
      expect(bye.lifecycleCategory).toBe("NON_COMPETITIVE");
      expect(bye.parsedScoreA).toBeNull();

      const cancelled = evaluateMatchResultSemantics({
        scoreLine: "CANCELLED BY OPERATOR OVERRIDE",
        status: "CANCELLED",
        source: "TOURNAMENT_MATCHES",
      });
      expect(cancelled.resultMethod).toBe("CANCELLED");
      expect(cancelled.lifecycleCategory).toBe("INVALID_OR_SUPERSEDED");
    });
  });

  describe("Non-destructive conflict detection & pin telemetry separation", () => {
    it("flags REF #EDF8B437-style historical contradiction (Red win '2-3') without reversing scores", () => {
      const conflict = evaluateMatchResultSemantics({
        scoreLine: "2-3",
        winnerId: "red-latif",
        challengerId: "red-latif",
        opponentId: "blue-hamad",
        status: "VERIFIED",
        source: "MATCHES",
      });
      expect(conflict.rawScoreLine).toBe("2-3");
      expect(conflict.parsedScoreA).toBe(2);
      expect(conflict.parsedScoreB).toBe(3);
      expect(conflict.scoreOrientationStatus).toBe("CONFLICT");
      expect(conflict.scoreWinnerMismatch).toBe(true);
      expect(conflict.pinDominanceAvailable).toBe(false);
    });

    it("separates numeric bout points from pin dominance even on a 3-0 scoreline", () => {
      const sweep = evaluateMatchResultSemantics({
        scoreLine: "3-0",
        winnerId: "ath-a",
        challengerId: "ath-a",
        opponentId: "ath-b",
        status: "VERIFIED",
      });
      expect(sweep.parsedScoreA).toBe(3);
      expect(sweep.parsedScoreB).toBe(0);
      expect(sweep.scoreOrientationStatus).toBe("CONSISTENT");
      expect(sweep.scoreWinnerMismatch).toBe(false);
      expect(sweep.scoreUnit).toBe("BOUT_POINTS");
      expect(sweep.pinDominanceAvailable).toBe(false);
    });
  });

  describe("Canonical write validation & explicit scorePerspective transition", () => {
    it("accepts consistent corner-ordered scores for both Athlete A and Athlete B wins", () => {
      const winA = normalizeSubmittedScoreLine({
        scoreLine: "3-1",
        winnerId: "ath-a",
        athleteAId: "ath-a",
        athleteBId: "ath-b",
        scorePerspective: "CORNER_ORDERED",
      });
      expect(winA.canonicalScoreLine).toBe("3-1");
      expect(winA.scoreA).toBe(3);
      expect(winA.scoreB).toBe(1);

      const winB = normalizeSubmittedScoreLine({
        scoreLine: "1-3",
        winnerId: "ath-b",
        athleteAId: "ath-a",
        athleteBId: "ath-b",
      });
      expect(winB.canonicalScoreLine).toBe("1-3");
      expect(winB.scoreA).toBe(1);
      expect(winB.scoreB).toBe(3);
    });

    it("rejects contradictory corner-ordered scores without inferring perspective from winnerId", () => {
      expect(() =>
        normalizeSubmittedScoreLine({
          scoreLine: "2-3",
          winnerId: "ath-a",
          athleteAId: "ath-a",
          athleteBId: "ath-b",
        })
      ).toThrow(/contradicts winner/i);

      expect(() =>
        normalizeSubmittedScoreLine({
          scoreLine: "3-0",
          winnerId: "ath-b",
          athleteAId: "ath-a",
          athleteBId: "ath-b",
        })
      ).toThrow(/contradicts winner/i);
    });

    it("converts explicit WINNER_PERSPECTIVE submissions deterministically into canonical corner order", () => {
      const winB = normalizeSubmittedScoreLine({
        scoreLine: "3-1",
        winnerId: "ath-b",
        athleteAId: "ath-a",
        athleteBId: "ath-b",
        scorePerspective: "WINNER_PERSPECTIVE",
      });
      expect(winB.canonicalScoreLine).toBe("1-3");
      expect(winB.scoreA).toBe(1);
      expect(winB.scoreB).toBe(3);

      // Winner-perspective MUST list higher score first
      expect(() =>
        normalizeSubmittedScoreLine({
          scoreLine: "1-3",
          winnerId: "ath-b",
          athleteAId: "ath-a",
          athleteBId: "ath-b",
          scorePerspective: "WINNER_PERSPECTIVE",
        })
      ).toThrow(/winning score first/i);
    });

    it("keeps standalone MatchService.createMatch numeric-only while allowing explicit tournament non-numeric outcomes", () => {
      expect(() =>
        normalizeSubmittedScoreLine({
          scoreLine: "Forfeit / Injury",
          winnerId: "ath-a",
          athleteAId: "ath-a",
          athleteBId: "ath-b",
          allowNonNumeric: false,
        })
      ).toThrow(/Score line must be formatted/i);

      const tourneyWalkover = normalizeSubmittedScoreLine({
        scoreLine: "Walkover",
        winnerId: "ath-b",
        athleteAId: "ath-a",
        athleteBId: "ath-b",
        winMethod: "WALKOVER",
        allowNonNumeric: true,
      });
      expect(tourneyWalkover.resultMethod).toBe("WALKOVER");
      expect(tourneyWalkover.canonicalScoreLine).toBe("Walkover");
      expect(tourneyWalkover.scoreA).toBeNull();
      expect(tourneyWalkover.scoreB).toBeNull();
    });
  });

  describe("Notification formatting safety", () => {
    it("never formats null, empty, or conflicting scores as '(null)' or raw contradictions", () => {
      const missing = evaluateMatchResultSemantics({
        scoreLine: null,
        winnerId: "ath-a",
        challengerId: "ath-a",
        opponentId: "ath-b",
        status: "VERIFIED",
      });
      expect(formatMatchScoreForNotification(missing)).toBe("Official Result");

      const conflict = evaluateMatchResultSemantics({
        scoreLine: "2-3",
        winnerId: "ath-a",
        challengerId: "ath-a",
        opponentId: "ath-b",
        status: "VERIFIED",
      });
      expect(formatMatchScoreForNotification(conflict)).toBe("Official Winner Confirmed");

      const valid = evaluateMatchResultSemantics({
        scoreLine: "3-1",
        winnerId: "ath-a",
        challengerId: "ath-a",
        opponentId: "ath-b",
        status: "VERIFIED",
      });
      expect(formatMatchScoreForNotification(valid)).toBe("3-1");
    });
  });

  describe("Read-only historical conflict diagnostic report", () => {
    it("identifies conflicting historical records across both tables without mutating inputs", () => {
      const standardMatches = [
        {
          id: "m-consistent",
          challengerId: "a1",
          opponentId: "a2",
          winnerId: "a1",
          scoreLine: "3-1",
          status: "VERIFIED",
        },
        {
          id: "edf8b437",
          challengerId: "latif",
          opponentId: "hamad",
          winnerId: "latif",
          scoreLine: "2-3",
          status: "VERIFIED",
        },
      ];
      const tournamentMatches = [
        {
          id: "tm-legacy-winner-persp",
          athleteAId: "a1",
          athleteBId: "a2",
          winnerId: "a2",
          scoreLine: "3-0",
          status: "COMPLETED",
        },
        {
          id: "tm-missing",
          athleteAId: "a1",
          athleteBId: "a2",
          winnerId: "a1",
          scoreLine: null,
          status: "COMPLETED",
        },
      ];

      const report = buildHistoricalScoreConflictReport({
        standardMatches,
        tournamentMatches,
      });

      expect(report.readOnly).toBe(true);
      expect(report.summary.totalScanned).toBe(4);
      expect(report.summary.totalConflicts).toBe(2);
      expect(report.summary.officialResultConflicts).toBe(2);
      expect(report.summary.missingScoreLinesOnOfficialResults).toBe(1);
      expect(report.summary.byResultMethod.UNKNOWN).toBe(1);
      expect(report.summary.byResultMethod.REFEREE_DECISION).toBe(0);
      expect(report.conflicts.map((c) => c.id)).toEqual([
        "edf8b437",
        "tm-legacy-winner-persp",
      ]);

      // Guarantee original historical records were NEVER mutated or reversed
      expect(standardMatches[1].scoreLine).toBe("2-3");
      expect(tournamentMatches[0].scoreLine).toBe("3-0");
    });
  });
});
