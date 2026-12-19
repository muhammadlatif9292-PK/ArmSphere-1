/**
 * CI-01C: Canonical Athlete Career Record & Head-to-Head Deduplication
 *
 * Guarantees that:
 * 1. Verified tournament bouts mirrored in `matches` via `tournamentBoutId` are NEVER
 *    double-counted alongside their source row in `tournament_matches`.
 * 2. Superseded / overridden / voided / incomplete BYE bouts are excluded from career counts.
 * 3. Tournament match arm (`LEFT` | `RIGHT`) is resolved from `brackets.arm` rather than
 *    defaulting left-arm tournament bouts to `RIGHT`.
 */

import { evaluateMatchResultSemantics } from "./matchResultSemantics.js";

const OFFICIAL_RECORD_STATUSES = new Set(["VERIFIED", "COMPLETED"]);

export interface CareerRecordSummary {
  wins: number;
  losses: number;
  rightArmWins: number;
  rightArmLosses: number;
  leftArmWins: number;
  leftArmLosses: number;
  winRate: number;
  winRateRight: number;
  winRateLeft: number;
  deduplicatedCount: number;
}

export function normalizeArm(arm?: string | null): "LEFT" | "RIGHT" {
  return String(arm ?? "RIGHT").trim().toUpperCase() === "LEFT" ? "LEFT" : "RIGHT";
}

function isOfficialNonSuperseded(row: any): boolean {
  if (!row) return false;
  const tier = String(row.verificationTier ?? "").trim().toUpperCase();
  if (tier === "PEER_UNVERIFIED") return false;
  const status = String(row.status ?? "").trim().toUpperCase();
  if (!OFFICIAL_RECORD_STATUSES.has(status)) return false;
  if (row.supersededByMatchId) return false;
  return true;
}

export function computeDeduplicatedCareerRecord(params: {
  candidateIds: string[];
  verifiedMatches: any[];
  completedTourneyMatches: any[];
  bracketArmById?: Map<string, string>;
}): CareerRecordSummary {
  const { candidateIds, verifiedMatches, completedTourneyMatches, bracketArmById } = params;
  const candidateSet = new Set(candidateIds.filter(Boolean));

  let wins = 0;
  let losses = 0;
  let rightArmWins = 0;
  let rightArmLosses = 0;
  let leftArmWins = 0;
  let leftArmLosses = 0;
  let deduplicatedCount = 0;

  const seenCanonicalIds = new Set<string>();

  for (const m of verifiedMatches ?? []) {
    if (!isOfficialNonSuperseded(m)) continue;
    if (!m.winnerId) continue;

    if (m.id) {
      if (seenCanonicalIds.has(m.id)) {
        deduplicatedCount++;
        continue;
      }
      seenCanonicalIds.add(m.id);
    }
    if (m.tournamentBoutId) {
      seenCanonicalIds.add(String(m.tournamentBoutId));
    }

    const arm = normalizeArm(m.arm);
    const isWinner = candidateSet.has(m.winnerId);
    if (isWinner) {
      wins++;
      if (arm === "LEFT") leftArmWins++;
      else rightArmWins++;
    } else {
      losses++;
      if (arm === "LEFT") leftArmLosses++;
      else rightArmLosses++;
    }
  }

  for (const tm of completedTourneyMatches ?? []) {
    if (!isOfficialNonSuperseded(tm)) continue;
    if (!tm.winnerId) continue;
    // Skip BYE advancements where one athlete slot is empty
    if (!tm.athleteAId || !tm.athleteBId) continue;

    if (tm.id && seenCanonicalIds.has(tm.id)) {
      deduplicatedCount++;
      continue;
    }
    if (tm.id) seenCanonicalIds.add(tm.id);

    const resolvedArm = normalizeArm(
      tm.arm ?? (tm.bracketId ? bracketArmById?.get(tm.bracketId) : undefined)
    );
    const isWinner = candidateSet.has(tm.winnerId);
    if (isWinner) {
      wins++;
      if (resolvedArm === "LEFT") leftArmWins++;
      else rightArmWins++;
    } else {
      losses++;
      if (resolvedArm === "LEFT") leftArmLosses++;
      else rightArmLosses++;
    }
  }

  const totalRight = rightArmWins + rightArmLosses;
  const totalLeft = leftArmWins + leftArmLosses;
  const totalAll = wins + losses;

  return {
    wins,
    losses,
    rightArmWins,
    rightArmLosses,
    leftArmWins,
    leftArmLosses,
    winRateRight: totalRight > 0 ? Math.round((rightArmWins / totalRight) * 1000) / 10 : 0,
    winRateLeft: totalLeft > 0 ? Math.round((leftArmWins / totalLeft) * 1000) / 10 : 0,
    winRate: totalAll > 0 ? Math.round((wins / totalAll) * 1000) / 10 : 0,
    deduplicatedCount,
  };
}

export interface DeduplicatedHeadToHeadResult {
  combinedMatches: any[];
  athlete1Wins: number;
  athlete2Wins: number;
  rightArmAthlete1Wins: number;
  rightArmAthlete2Wins: number;
  leftArmAthlete1Wins: number;
  leftArmAthlete2Wins: number;
}

export function buildDeduplicatedHeadToHead(params: {
  athlete1Ids: string[];
  athlete2Ids: string[];
  sanctionedMatches: any[];
  tournamentMatches: any[];
  bracketArmById?: Map<string, string>;
}): DeduplicatedHeadToHeadResult {
  const { athlete1Ids, athlete2Ids, sanctionedMatches, tournamentMatches, bracketArmById } = params;
  const a1Set = new Set(athlete1Ids.filter(Boolean));
  const a2Set = new Set(athlete2Ids.filter(Boolean));

  const seenCanonicalIds = new Set<string>();
  const combinedMatches: any[] = [];

  // Process canonical sanctioned `matches` first so any `tournamentBoutId` mirror claims precedence
  for (const m of sanctionedMatches ?? []) {
    if (!isOfficialNonSuperseded(m)) continue;
    if (m.id && seenCanonicalIds.has(m.id)) continue;
    if (m.id) seenCanonicalIds.add(m.id);
    if (m.tournamentBoutId) seenCanonicalIds.add(String(m.tournamentBoutId));

    const semantics = evaluateMatchResultSemantics({
      scoreLine: m.scoreLine ?? null,
      winnerId: m.winnerId,
      challengerId: m.challengerId,
      opponentId: m.opponentId,
      status: m.status,
      source: "MATCHES",
    });

    combinedMatches.push({
      id: m.id,
      winnerId: m.winnerId,
      challengerId: m.challengerId ?? null,
      opponentId: m.opponentId ?? null,
      athleteAId: m.challengerId ?? null,
      athleteBId: m.opponentId ?? null,
      arm: normalizeArm(m.arm),
      scoreLine: semantics.rawScoreLine,
      scoreA: semantics.parsedScoreA,
      scoreB: semantics.parsedScoreB,
      parsedScoreA: semantics.parsedScoreA,
      parsedScoreB: semantics.parsedScoreB,
      resultMethod: semantics.resultMethod,
      scoreOrientationStatus: semantics.scoreOrientationStatus,
      scoreWinnerMismatch: semantics.scoreWinnerMismatch,
      scoreUnit: semantics.scoreUnit,
      pinDominanceAvailable: semantics.pinDominanceAvailable,
      round: m.roundNumber ?? 1,
      tournamentBoutId: m.tournamentBoutId ?? null,
      bracketType: m.matchContext === "TOURNAMENT" || m.tournamentBoutId ? "TOURNAMENT" : "SANCTIONED_BOUT",
      date: m.verifiedAt || m.updatedAt || m.createdAt,
    });
  }

  for (const tm of tournamentMatches ?? []) {
    if (!isOfficialNonSuperseded(tm)) continue;
    if (!tm.athleteAId || !tm.athleteBId) continue;
    if (tm.id && seenCanonicalIds.has(tm.id)) continue;
    if (tm.id) seenCanonicalIds.add(tm.id);

    const resolvedArm = normalizeArm(
      tm.arm ?? (tm.bracketId ? bracketArmById?.get(tm.bracketId) : undefined)
    );
    const semantics = evaluateMatchResultSemantics({
      scoreLine: tm.scoreLine ?? null,
      winnerId: tm.winnerId,
      challengerId: tm.athleteAId,
      opponentId: tm.athleteBId,
      status: tm.status,
      source: "TOURNAMENT_MATCHES",
    });

    combinedMatches.push({
      id: tm.id,
      winnerId: tm.winnerId,
      athleteAId: tm.athleteAId ?? null,
      athleteBId: tm.athleteBId ?? null,
      arm: resolvedArm,
      scoreLine: semantics.rawScoreLine,
      scoreA: semantics.parsedScoreA,
      scoreB: semantics.parsedScoreB,
      parsedScoreA: semantics.parsedScoreA,
      parsedScoreB: semantics.parsedScoreB,
      resultMethod: semantics.resultMethod,
      scoreOrientationStatus: semantics.scoreOrientationStatus,
      scoreWinnerMismatch: semantics.scoreWinnerMismatch,
      scoreUnit: semantics.scoreUnit,
      pinDominanceAvailable: semantics.pinDominanceAvailable,
      round: tm.round ?? 1,
      tournamentBoutId: tm.id,
      bracketType: tm.bracketType || "TOURNAMENT",
      date: tm.updatedAt || tm.createdAt,
    });
  }

  combinedMatches.sort(
    (a, b) => new Date(b.date || 0).getTime() - new Date(a.date || 0).getTime()
  );

  let athlete1Wins = 0;
  let athlete2Wins = 0;
  let rightArmAthlete1Wins = 0;
  let rightArmAthlete2Wins = 0;
  let leftArmAthlete1Wins = 0;
  let leftArmAthlete2Wins = 0;

  for (const m of combinedMatches) {
    const arm = normalizeArm(m.arm);
    if (m.winnerId && a1Set.has(m.winnerId)) {
      athlete1Wins++;
      if (arm === "LEFT") leftArmAthlete1Wins++;
      else rightArmAthlete1Wins++;
    } else if (m.winnerId && a2Set.has(m.winnerId)) {
      athlete2Wins++;
      if (arm === "LEFT") leftArmAthlete2Wins++;
      else rightArmAthlete2Wins++;
    }
  }

  return {
    combinedMatches,
    athlete1Wins,
    athlete2Wins,
    rightArmAthlete1Wins,
    rightArmAthlete2Wins,
    leftArmAthlete1Wins,
    leftArmAthlete2Wins,
  };
}
