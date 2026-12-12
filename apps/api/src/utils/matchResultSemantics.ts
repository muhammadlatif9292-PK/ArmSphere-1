import { BadRequestError } from "@armsphere/core";

export type MatchTableSource =
  | "MATCHES"
  | "TOURNAMENT_MATCHES"
  | "TEAM_CHALLENGE_BOUTS";

export type MatchLifecycleCategory =
  | "OFFICIAL_RESULT"
  | "CONTESTED"
  | "PENDING_OR_LIVE"
  | "NON_COMPETITIVE"
  | "INVALID_OR_SUPERSEDED"
  | "UNKNOWN";

export type ResultMethod =
  | "SCORE_LINE"
  | "FORFEIT_INJURY"
  | "WALKOVER"
  | "BYE"
  | "CANCELLED"
  | "REFEREE_DECISION"
  | "UNKNOWN";

export type ScoreOrientationStatus =
  | "CONSISTENT"
  | "CONFLICT"
  | "NON_NUMERIC"
  | "MISSING";

export type ScorePerspective = "CORNER_ORDERED" | "WINNER_PERSPECTIVE";

export type ScoreUnit = "BOUT_POINTS" | null;

export interface MatchResultSemantics {
  rawScoreLine: string | null;
  parsedScoreA: number | null;
  parsedScoreB: number | null;
  resultMethod: ResultMethod;
  scoreOrientationStatus: ScoreOrientationStatus;
  scoreWinnerMismatch: boolean;
  scoreUnit: ScoreUnit;
  pinDominanceAvailable: false;
  lifecycleCategory: MatchLifecycleCategory;
}

export interface EvaluateMatchResultInput {
  scoreLine?: string | null;
  winnerId?: string | null;
  challengerId?: string | null;
  opponentId?: string | null;
  status?: string | null;
  winMethod?: string | null;
  source?: MatchTableSource;
}

export interface NormalizeSubmittedScoreInput {
  scoreLine?: string | null;
  winnerId: string;
  athleteAId: string;
  athleteBId: string;
  scorePerspective?: ScorePerspective | string | null;
  winMethod?: string | null;
  allowNonNumeric?: boolean;
}

export interface NormalizedSubmittedScore {
  canonicalScoreLine: string | null;
  scoreA: number | null;
  scoreB: number | null;
  resultMethod: ResultMethod;
  appliedPerspective: ScorePerspective;
}

const PURE_NUMERIC_SCORE_REGEX = /^(\d+)\s*-\s*(\d+)$/;

/**
 * Classifies a match status string across all ArmSphere match registries
 * (`matches`, `tournament_matches`, `team_challenge_bouts`) without assuming
 * VERIFIED/COMPLETED are the only states.
 */
export function classifyMatchStatus(
  status?: string | null,
  source: MatchTableSource = "MATCHES"
): MatchLifecycleCategory {
  const normalized = String(status ?? "").trim().toUpperCase();
  if (!normalized) return "UNKNOWN";

  if (source === "MATCHES") {
    if (normalized === "VERIFIED" || normalized === "COMPLETED") {
      return "OFFICIAL_RESULT";
    }
    if (normalized === "DISPUTED") return "CONTESTED";
    if (normalized === "PENDING_VERIFICATION" || normalized === "PENDING") {
      return "PENDING_OR_LIVE";
    }
    if (
      normalized === "OVERRIDDEN" ||
      normalized === "VOID" ||
      normalized === "VOIDED" ||
      normalized === "CANCELLED"
    ) {
      return "INVALID_OR_SUPERSEDED";
    }
    if (normalized === "BYE") return "NON_COMPETITIVE";
    return "UNKNOWN";
  }

  if (source === "TOURNAMENT_MATCHES") {
    if (normalized === "COMPLETED" || normalized === "VERIFIED") {
      return "OFFICIAL_RESULT";
    }
    if (normalized === "DISPUTED") return "CONTESTED";
    if (
      normalized === "PENDING" ||
      normalized === "READY" ||
      normalized === "CALLED" ||
      normalized === "IN_PROGRESS"
    ) {
      return "PENDING_OR_LIVE";
    }
    if (normalized === "BYE") return "NON_COMPETITIVE";
    if (
      normalized === "CANCELLED" ||
      normalized === "VOID" ||
      normalized === "VOIDED" ||
      normalized === "OVERRIDDEN"
    ) {
      return "INVALID_OR_SUPERSEDED";
    }
    return "UNKNOWN";
  }

  // TEAM_CHALLENGE_BOUTS
  if (normalized === "COMPLETED" || normalized === "VERIFIED") {
    return "OFFICIAL_RESULT";
  }
  if (normalized === "DISPUTED") return "CONTESTED";
  if (
    normalized === "NOMINATED" ||
    normalized === "MATCHED" ||
    normalized === "PENDING" ||
    normalized === "SCHEDULED"
  ) {
    return "PENDING_OR_LIVE";
  }
  if (normalized === "DROPPED" || normalized === "CANCELLED" || normalized === "VOID") {
    return "INVALID_OR_SUPERSEDED";
  }
  return "UNKNOWN";
}

export function isOfficialResultStatus(
  status?: string | null,
  source: MatchTableSource = "MATCHES"
): boolean {
  return classifyMatchStatus(status, source) === "OFFICIAL_RESULT";
}

export function isContestedMatchStatus(
  status?: string | null,
  source: MatchTableSource = "MATCHES"
): boolean {
  return classifyMatchStatus(status, source) === "CONTESTED";
}

function parseExplicitWinMethod(winMethod?: string | null): ResultMethod | null {
  const normalized = String(winMethod ?? "")
    .trim()
    .toUpperCase()
    .replace(/[\s/-]+/g, "_");
  if (!normalized) return null;

  if (
    normalized === "FORFEIT_INJURY" ||
    normalized === "FORFEIT" ||
    normalized === "INJURY" ||
    normalized === "INJURY_FORFEIT"
  ) {
    return "FORFEIT_INJURY";
  }
  if (normalized === "WALKOVER" || normalized === "WO" || normalized === "W_O") {
    return "WALKOVER";
  }
  if (normalized === "BYE") return "BYE";
  if (normalized === "CANCELLED" || normalized === "CANCELED") return "CANCELLED";
  if (normalized === "REFEREE_DECISION") return "REFEREE_DECISION";
  if (normalized === "SCORE_LINE") return "SCORE_LINE";
  return null;
}

function classifyNonNumericScoreLine(rawScoreLine: string): ResultMethod | null {
  const lower = rawScoreLine.toLowerCase();
  if (/\bwalkover\b|\bw\/o\b|\(w\/o\)|\bw\.o\./i.test(lower)) {
    return "WALKOVER";
  }
  if (/\bforfeit\b|\binjury\b|\bretired\b|\bmedical\b/i.test(lower)) {
    return "FORFEIT_INJURY";
  }
  if (/\bbye\b|auto[\s-]*advance/i.test(lower)) {
    return "BYE";
  }
  if (/\bcancel(?:led|ed)?\b/i.test(lower)) {
    return "CANCELLED";
  }
  return null;
}

/**
 * Non-destructively evaluates a stored match record's scoreline, orientation,
 * result method, and lifecycle category.
 *
 * Guarantees:
 * - Never fabricates "3-0" or "0-0".
 * - Never infers REFEREE_DECISION from a missing scoreline (defaults to UNKNOWN).
 * - Never reverses parsedScoreA/parsedScoreB based on winnerId.
 * - Strictly separates aggregate bout points from pin telemetry (pinDominanceAvailable: false).
 */
export function evaluateMatchResultSemantics(
  input: EvaluateMatchResultInput
): MatchResultSemantics {
  const source = input.source ?? "MATCHES";
  const lifecycleCategory = classifyMatchStatus(input.status, source);
  const statusUpper = String(input.status ?? "").trim().toUpperCase();
  const trimmedRaw =
    input.scoreLine !== undefined && input.scoreLine !== null
      ? String(input.scoreLine).trim()
      : "";
  const rawScoreLine = trimmedRaw.length > 0 ? trimmedRaw : null;
  const explicitMethod = parseExplicitWinMethod(input.winMethod);

  // Explicit status-level non-competitive/cancelled outcomes
  if (statusUpper === "BYE") {
    return {
      rawScoreLine,
      parsedScoreA: null,
      parsedScoreB: null,
      resultMethod: "BYE",
      scoreOrientationStatus: rawScoreLine ? "NON_NUMERIC" : "MISSING",
      scoreWinnerMismatch: false,
      scoreUnit: null,
      pinDominanceAvailable: false,
      lifecycleCategory,
    };
  }

  if (statusUpper === "CANCELLED") {
    return {
      rawScoreLine,
      parsedScoreA: null,
      parsedScoreB: null,
      resultMethod: "CANCELLED",
      scoreOrientationStatus: rawScoreLine ? "NON_NUMERIC" : "MISSING",
      scoreWinnerMismatch: false,
      scoreUnit: null,
      pinDominanceAvailable: false,
      lifecycleCategory,
    };
  }

  // Missing scoreline -> NEVER infer REFEREE_DECISION; use explicit winMethod or UNKNOWN
  if (!rawScoreLine) {
    return {
      rawScoreLine: null,
      parsedScoreA: null,
      parsedScoreB: null,
      resultMethod: explicitMethod ?? "UNKNOWN",
      scoreOrientationStatus: "MISSING",
      scoreWinnerMismatch: false,
      scoreUnit: null,
      pinDominanceAvailable: false,
      lifecycleCategory,
    };
  }

  // Check explicit non-numeric markers first (e.g. "3-0 (W/O)", "Forfeit / Injury", "BYE • AUTO-ADVANCE")
  const nonNumericMarker = classifyNonNumericScoreLine(rawScoreLine);
  if (nonNumericMarker) {
    return {
      rawScoreLine,
      parsedScoreA: null,
      parsedScoreB: null,
      resultMethod: explicitMethod ?? nonNumericMarker,
      scoreOrientationStatus: "NON_NUMERIC",
      scoreWinnerMismatch: false,
      scoreUnit: null,
      pinDominanceAvailable: false,
      lifecycleCategory,
    };
  }

  // Pure numeric corner-ordered scoreline ("X-Y")
  const match = PURE_NUMERIC_SCORE_REGEX.exec(rawScoreLine);
  if (match) {
    const scoreA = Number.parseInt(match[1], 10);
    const scoreB = Number.parseInt(match[2], 10);

    const winnerId = input.winnerId ? String(input.winnerId).trim() : "";
    const challengerId = input.challengerId ? String(input.challengerId).trim() : "";
    const opponentId = input.opponentId ? String(input.opponentId).trim() : "";

    let scoreWinnerMismatch = false;
    let scoreOrientationStatus: ScoreOrientationStatus = "CONSISTENT";

    if (scoreA === scoreB) {
      // A tie is only expected on an unfinished/pending bout; on a decided bout it conflicts
      if (winnerId || lifecycleCategory === "OFFICIAL_RESULT") {
        scoreOrientationStatus = "CONFLICT";
        scoreWinnerMismatch = Boolean(winnerId);
      }
    } else if (winnerId) {
      if (challengerId && winnerId === challengerId && scoreA < scoreB) {
        scoreOrientationStatus = "CONFLICT";
        scoreWinnerMismatch = true;
      } else if (opponentId && winnerId === opponentId && scoreB < scoreA) {
        scoreOrientationStatus = "CONFLICT";
        scoreWinnerMismatch = true;
      }
    }

    return {
      rawScoreLine,
      parsedScoreA: scoreA,
      parsedScoreB: scoreB,
      resultMethod: explicitMethod ?? "SCORE_LINE",
      scoreOrientationStatus,
      scoreWinnerMismatch,
      scoreUnit: "BOUT_POINTS",
      pinDominanceAvailable: false,
      lifecycleCategory,
    };
  }

  // Unrecognized non-numeric string -> never fabricate numeric scores or REFEREE_DECISION
  return {
    rawScoreLine,
    parsedScoreA: null,
    parsedScoreB: null,
    resultMethod: explicitMethod ?? "UNKNOWN",
    scoreOrientationStatus: "NON_NUMERIC",
    scoreWinnerMismatch: false,
    scoreUnit: null,
    pinDominanceAvailable: false,
    lifecycleCategory,
  };
}

/**
 * Validates and normalizes newly submitted match scores into canonical
 * Corner-Ordered (`scoreA-scoreB`, Red/Challenger/Athlete A first,
 * Blue/Opponent/Athlete B second) format.
 *
 * Rules:
 * - Never infers scorePerspective from winnerId.
 * - Omitted scorePerspective defaults strictly to CORNER_ORDERED.
 * - WINNER_PERSPECTIVE requires explicit `scorePerspective: "WINNER_PERSPECTIVE"`
 *   and `firstScore > secondScore`, then converts deterministically to corner order.
 * - Rejects contradictory CORNER_ORDERED submissions (e.g. Athlete A winning with "2-3").
 */
export function normalizeSubmittedScoreLine(
  input: NormalizeSubmittedScoreInput
): NormalizedSubmittedScore {
  const {
    winnerId,
    athleteAId,
    athleteBId,
    allowNonNumeric = false,
  } = input;

  if (winnerId !== athleteAId && winnerId !== athleteBId) {
    throw new BadRequestError("Winner must be one of the match participants.");
  }

  const rawPerspective = String(input.scorePerspective ?? "").trim().toUpperCase();
  let appliedPerspective: ScorePerspective = "CORNER_ORDERED";
  if (rawPerspective.length > 0) {
    if (rawPerspective !== "CORNER_ORDERED" && rawPerspective !== "WINNER_PERSPECTIVE") {
      throw new BadRequestError(
        "Invalid scorePerspective. Must be 'CORNER_ORDERED' or 'WINNER_PERSPECTIVE'."
      );
    }
    appliedPerspective = rawPerspective;
  }

  const trimmedScore =
    input.scoreLine !== undefined && input.scoreLine !== null
      ? String(input.scoreLine).trim()
      : "";
  const explicitMethod = parseExplicitWinMethod(input.winMethod);
  const nonNumericMarker = trimmedScore ? classifyNonNumericScoreLine(trimmedScore) : null;

  // Handle explicit non-numeric outcomes (allowed only on workflows that support them, e.g. tournament results)
  if (
    nonNumericMarker ||
    (explicitMethod &&
      explicitMethod !== "SCORE_LINE" &&
      !PURE_NUMERIC_SCORE_REGEX.test(trimmedScore))
  ) {
    if (!allowNonNumeric) {
      throw new BadRequestError(
        "Score line must be formatted as 'X-Y' (e.g. '3-1')."
      );
    }
    const method = explicitMethod ?? nonNumericMarker ?? "UNKNOWN";
    const canonicalLabel =
      method === "FORFEIT_INJURY"
        ? "Forfeit / Injury"
        : method === "WALKOVER"
        ? "Walkover"
        : method === "REFEREE_DECISION"
        ? "Referee Decision"
        : trimmedScore || null;

    return {
      canonicalScoreLine: canonicalLabel,
      scoreA: null,
      scoreB: null,
      resultMethod: method,
      appliedPerspective,
    };
  }

  if (!trimmedScore) {
    if (allowNonNumeric) {
      return {
        canonicalScoreLine: null,
        scoreA: null,
        scoreB: null,
        resultMethod: explicitMethod ?? "UNKNOWN",
        appliedPerspective,
      };
    }
    throw new BadRequestError(
      "Score line must be formatted as 'X-Y' (e.g. '3-1')."
    );
  }

  const numericMatch = PURE_NUMERIC_SCORE_REGEX.exec(trimmedScore);
  if (!numericMatch) {
    throw new BadRequestError(
      "Score line must be formatted as 'X-Y' (e.g. '3-1')."
    );
  }

  const first = Number.parseInt(numericMatch[1], 10);
  const second = Number.parseInt(numericMatch[2], 10);

  if (first === second) {
    throw new BadRequestError(
      "Official match scoreline cannot be a tie (e.g. '3-3')."
    );
  }

  const isWinnerA = winnerId === athleteAId;

  if (appliedPerspective === "WINNER_PERSPECTIVE") {
    if (first <= second) {
      throw new BadRequestError(
        "Winner-perspective scoreline must list the winning score first (e.g. '3-1')."
      );
    }
    const scoreA = isWinnerA ? first : second;
    const scoreB = isWinnerA ? second : first;
    return {
      canonicalScoreLine: `${scoreA}-${scoreB}`,
      scoreA,
      scoreB,
      resultMethod: "SCORE_LINE",
      appliedPerspective,
    };
  }

  // CORNER_ORDERED (canonical default): first = Athlete A / Red, second = Athlete B / Blue
  if (isWinnerA && first < second) {
    throw new BadRequestError(
      `Corner-ordered scoreline '${first}-${second}' contradicts winner (Athlete A / Red must have the higher score). Pass scorePerspective: 'WINNER_PERSPECTIVE' only if submitting winner-first scores.`
    );
  }
  if (!isWinnerA && second < first) {
    throw new BadRequestError(
      `Corner-ordered scoreline '${first}-${second}' contradicts winner (Athlete B / Blue must have the higher score). Pass scorePerspective: 'WINNER_PERSPECTIVE' only if submitting winner-first scores.`
    );
  }

  return {
    canonicalScoreLine: `${first}-${second}`,
    scoreA: first,
    scoreB: second,
    resultMethod: "SCORE_LINE",
    appliedPerspective,
  };
}

/**
 * Formats a match outcome safely for in-app notification messages without ever
 * interpolating "(null)", "()", or a contradictory scoreline.
 */
export function formatMatchScoreForNotification(
  semantics: Pick<
    MatchResultSemantics,
    "rawScoreLine" | "resultMethod" | "scoreOrientationStatus" | "scoreWinnerMismatch"
  >
): string {
  if (
    semantics.resultMethod === "SCORE_LINE" &&
    semantics.scoreOrientationStatus === "CONSISTENT" &&
    !semantics.scoreWinnerMismatch &&
    semantics.rawScoreLine
  ) {
    return semantics.rawScoreLine;
  }
  if (semantics.scoreWinnerMismatch || semantics.scoreOrientationStatus === "CONFLICT") {
    return "Official Winner Confirmed";
  }
  switch (semantics.resultMethod) {
    case "FORFEIT_INJURY":
      return "Forfeit / Injury";
    case "WALKOVER":
      return "Walkover";
    case "BYE":
      return "Bye";
    case "CANCELLED":
      return "Cancelled";
    case "REFEREE_DECISION":
      return "Referee Decision";
    default:
      return "Official Result";
  }
}
