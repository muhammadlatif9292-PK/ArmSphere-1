/**
 * CI-01B: Canonical Tournament-Bout Enrichment Join Resolver
 *
 * Resolves the authoritative `tournament_matches` row for an enriched match record
 * without false cross-attribution to standalone/team-challenge bouts and using the
 * real schema columns (`athleteAId` / `athleteBId`, never `athlete1Id` / `athlete2Id`).
 */

export interface MatchRowForBoutJoin {
  id: string;
  challengerId?: string | null;
  opponentId?: string | null;
  arm?: string | null;
  winnerId?: string | null;
  scoreLine?: string | null;
  matchContext?: string | null;
  tournamentId?: string | null;
  roundNumber?: number | null;
  tournamentBoutId?: string | null;
  _recordSource?: string | null;
}

export interface TournamentMatchJoinRow {
  id: string;
  bracketId?: string | null;
  round?: number | null;
  athleteAId?: string | null;
  athleteBId?: string | null;
  winnerId?: string | null;
  scoreLine?: string | null;
  tableId?: string | null;
}

export interface BracketJoinRow {
  id: string;
  eventId?: string | null;
  arm?: string | null;
  division?: string | null;
  weightClass?: string | null;
}

export function resolveMatchedTournamentBout(
  row: MatchRowForBoutJoin,
  tmById: Map<string, TournamentMatchJoinRow>,
  candidateTournamentMatches: TournamentMatchJoinRow[],
  bracketById: Map<string, BracketJoinRow>
): TournamentMatchJoinRow | null {
  // 1. Explicit foreign-key link (`tournamentBoutId`) is authoritative.
  if (row.tournamentBoutId && String(row.tournamentBoutId).trim().length > 0) {
    return tmById.get(String(row.tournamentBoutId).trim()) ?? null;
  }

  // 2. Direct `tournament_matches` row identity (`tm.id === row.id`).
  if (row.id && tmById.has(row.id)) {
    return tmById.get(row.id) ?? null;
  }

  // 3. Fallback pair matching is strictly restricted to explicit TOURNAMENT-context rows.
  // Standalone and team-challenge matches must NEVER inherit an unrelated tournament bout
  // merely because the same two athletes met in a past bracket.
  const contextUpper = String(row.matchContext ?? "").trim().toUpperCase();
  const isTournamentContext =
    contextUpper === "TOURNAMENT" ||
    Boolean(row.tournamentId) ||
    row._recordSource === "TOURNAMENT_MATCHES";

  if (!isTournamentContext || !row.challengerId || !row.opponentId) {
    return null;
  }

  const rowArm = row.arm ? String(row.arm).trim().toUpperCase() : null;
  const rowRound =
    typeof row.roundNumber === "number" && Number.isFinite(row.roundNumber)
      ? row.roundNumber
      : null;

  const candidates = candidateTournamentMatches.filter((tm) => {
    const aId = tm.athleteAId ?? null;
    const bId = tm.athleteBId ?? null;
    if (!aId || !bId) return false;

    const samePair =
      (aId === row.challengerId && bId === row.opponentId) ||
      (aId === row.opponentId && bId === row.challengerId);
    if (!samePair) return false;

    const bracket = tm.bracketId ? bracketById.get(tm.bracketId) : undefined;

    // Event must match when tournamentId is known
    if (row.tournamentId) {
      if (!bracket?.eventId || bracket.eventId !== row.tournamentId) {
        return false;
      }
    }

    // Arm must match when both sides specify arm
    if (rowArm && bracket?.arm) {
      if (String(bracket.arm).trim().toUpperCase() !== rowArm) {
        return false;
      }
    }

    // Round must match when roundNumber is specified
    if (rowRound !== null && typeof tm.round === "number") {
      if (tm.round !== rowRound) {
        return false;
      }
    }

    return true;
  });

  if (candidates.length === 1) {
    return candidates[0];
  }

  if (candidates.length > 1) {
    // Disambiguate double-elimination rematches using winnerId + scoreLine only if unique
    const narrowed = candidates.filter((tm) => {
      const winnerMatches = !row.winnerId || !tm.winnerId || tm.winnerId === row.winnerId;
      const scoreMatches =
        !row.scoreLine || !tm.scoreLine || tm.scoreLine.trim() === row.scoreLine.trim();
      return winnerMatches && scoreMatches;
    });
    if (narrowed.length === 1) {
      return narrowed[0];
    }
  }

  return null;
}
