import { db } from "../config/db.js";
import { matches, tournamentMatches } from "@armsphere/db-schema";
import {
  evaluateMatchResultSemantics,
  type MatchLifecycleCategory,
  type MatchTableSource,
  type ResultMethod,
  type ScoreOrientationStatus,
} from "../utils/matchResultSemantics.js";

export interface HistoricalConflictRecord {
  source: MatchTableSource;
  id: string;
  status: string | null;
  lifecycleCategory: MatchLifecycleCategory;
  athleteAId: string | null;
  athleteBId: string | null;
  winnerId: string | null;
  rawScoreLine: string | null;
  parsedScoreA: number | null;
  parsedScoreB: number | null;
  resultMethod: ResultMethod;
  scoreOrientationStatus: ScoreOrientationStatus;
  scoreWinnerMismatch: boolean;
  createdAt: string | null;
  recommendedAdminAction: "REVIEW_VIA_ADMIN_SCORE_CORRECTION_OR_OVERRIDE";
}

export interface HistoricalScoreConflictReport {
  generatedAt: string;
  readOnly: true;
  summary: {
    totalScanned: number;
    standardMatchesScanned: number;
    tournamentMatchesScanned: number;
    totalConflicts: number;
    officialResultConflicts: number;
    missingScoreLinesOnOfficialResults: number;
    byOrientationStatus: Record<ScoreOrientationStatus, number>;
    byResultMethod: Record<ResultMethod, number>;
  };
  conflicts: HistoricalConflictRecord[];
}

export function buildHistoricalScoreConflictReport(input: {
  standardMatches: Array<{
    id: string;
    challengerId?: string | null;
    opponentId?: string | null;
    winnerId?: string | null;
    scoreLine?: string | null;
    status?: string | null;
    createdAt?: Date | string | null;
  }>;
  tournamentMatches: Array<{
    id: string;
    athleteAId?: string | null;
    athleteBId?: string | null;
    winnerId?: string | null;
    scoreLine?: string | null;
    status?: string | null;
    createdAt?: Date | string | null;
  }>;
}): HistoricalScoreConflictReport {
  const byOrientationStatus: Record<ScoreOrientationStatus, number> = {
    CONSISTENT: 0,
    CONFLICT: 0,
    NON_NUMERIC: 0,
    MISSING: 0,
  };
  const byResultMethod: Record<ResultMethod, number> = {
    SCORE_LINE: 0,
    FORFEIT_INJURY: 0,
    WALKOVER: 0,
    BYE: 0,
    CANCELLED: 0,
    REFEREE_DECISION: 0,
    UNKNOWN: 0,
  };

  const conflicts: HistoricalConflictRecord[] = [];
  let officialResultConflicts = 0;
  let missingScoreLinesOnOfficialResults = 0;

  const inspectRow = (
    source: MatchTableSource,
    row: {
      id: string;
      athleteAId?: string | null;
      athleteBId?: string | null;
      winnerId?: string | null;
      scoreLine?: string | null;
      status?: string | null;
      createdAt?: Date | string | null;
    }
  ) => {
    const semantics = evaluateMatchResultSemantics({
      scoreLine: row.scoreLine ?? null,
      winnerId: row.winnerId ?? null,
      challengerId: row.athleteAId ?? null,
      opponentId: row.athleteBId ?? null,
      status: row.status ?? null,
      source,
    });

    byOrientationStatus[semantics.scoreOrientationStatus] += 1;
    byResultMethod[semantics.resultMethod] += 1;

    if (
      semantics.lifecycleCategory === "OFFICIAL_RESULT" &&
      semantics.scoreOrientationStatus === "MISSING"
    ) {
      missingScoreLinesOnOfficialResults += 1;
    }

    if (semantics.scoreWinnerMismatch || semantics.scoreOrientationStatus === "CONFLICT") {
      if (semantics.lifecycleCategory === "OFFICIAL_RESULT") {
        officialResultConflicts += 1;
      }
      conflicts.push({
        source,
        id: row.id,
        status: row.status ?? null,
        lifecycleCategory: semantics.lifecycleCategory,
        athleteAId: row.athleteAId ?? null,
        athleteBId: row.athleteBId ?? null,
        winnerId: row.winnerId ?? null,
        rawScoreLine: semantics.rawScoreLine,
        parsedScoreA: semantics.parsedScoreA,
        parsedScoreB: semantics.parsedScoreB,
        resultMethod: semantics.resultMethod,
        scoreOrientationStatus: semantics.scoreOrientationStatus,
        scoreWinnerMismatch: semantics.scoreWinnerMismatch,
        createdAt: row.createdAt ? new Date(row.createdAt).toISOString() : null,
        recommendedAdminAction: "REVIEW_VIA_ADMIN_SCORE_CORRECTION_OR_OVERRIDE",
      });
    }
  };

  for (const m of input.standardMatches) {
    inspectRow("MATCHES", {
      id: m.id,
      athleteAId: m.challengerId ?? null,
      athleteBId: m.opponentId ?? null,
      winnerId: m.winnerId ?? null,
      scoreLine: m.scoreLine ?? null,
      status: m.status ?? null,
      createdAt: m.createdAt ?? null,
    });
  }

  for (const tm of input.tournamentMatches) {
    inspectRow("TOURNAMENT_MATCHES", {
      id: tm.id,
      athleteAId: tm.athleteAId ?? null,
      athleteBId: tm.athleteBId ?? null,
      winnerId: tm.winnerId ?? null,
      scoreLine: tm.scoreLine ?? null,
      status: tm.status ?? null,
      createdAt: tm.createdAt ?? null,
    });
  }

  return {
    generatedAt: new Date().toISOString(),
    readOnly: true,
    summary: {
      totalScanned: input.standardMatches.length + input.tournamentMatches.length,
      standardMatchesScanned: input.standardMatches.length,
      tournamentMatchesScanned: input.tournamentMatches.length,
      totalConflicts: conflicts.length,
      officialResultConflicts,
      missingScoreLinesOnOfficialResults,
      byOrientationStatus,
      byResultMethod,
    },
    conflicts,
  };
}

/**
 * Read-only database diagnostic entrypoint. Never writes, mutates, or auto-corrects rows.
 * Run with: `bun run src/scripts/diagnoseMatchScoreConflicts.ts`
 */
export async function runReadOnlyMatchScoreConflictAudit(): Promise<HistoricalScoreConflictReport> {
  const [standardRows, tournamentRows] = await Promise.all([
    db
      .select({
        id: matches.id,
        challengerId: matches.challengerId,
        opponentId: matches.opponentId,
        winnerId: matches.winnerId,
        scoreLine: matches.scoreLine,
        status: matches.status,
        createdAt: matches.createdAt,
      })
      .from(matches),
    db
      .select({
        id: tournamentMatches.id,
        athleteAId: tournamentMatches.athleteAId,
        athleteBId: tournamentMatches.athleteBId,
        winnerId: tournamentMatches.winnerId,
        scoreLine: tournamentMatches.scoreLine,
        status: tournamentMatches.status,
        createdAt: tournamentMatches.createdAt,
      })
      .from(tournamentMatches),
  ]);

  return buildHistoricalScoreConflictReport({
    standardMatches: standardRows,
    tournamentMatches: tournamentRows,
  });
}

const isCliEntry =
  typeof process !== "undefined" &&
  process.argv[1] &&
  process.argv[1].endsWith("diagnoseMatchScoreConflicts.ts");

if (isCliEntry) {
  runReadOnlyMatchScoreConflictAudit()
    .then((report) => {
      console.log(JSON.stringify(report, null, 2));
      process.exit(0);
    })
    .catch((err) => {
      console.error("Failed to run read-only match score conflict diagnostic:", err);
      process.exit(1);
    });
}
