import { eq, and, or, desc, asc, inArray } from "drizzle-orm";
import { alias } from "drizzle-orm/pg-core";
import { db } from "../config/db.js";
import { 
  matches, 
  eloLedger, 
  athleteProfiles, 
  athleteClubs,
  teams,
  teamMembers,
  events,
  brackets,
  tournamentMatches,
  matchTables,
  users, 
  auditLogs,
  notifications,
  teamChallenges,
  teamChallengeBouts,
  athleteVerifications,
  refereeCertifications,
  userRoleGrants
} from "@armsphere/db-schema";
import { 
  NotFoundError, 
  BadRequestError, 
  ForbiddenError, 
  ConflictError, 
  logger 
} from "@armsphere/core";
import { UserRole } from "@armsphere/types";
import { RefereeCertificationService } from "./refereeCertification.js";
import { UserRoleService } from "./userRole.js";
import { RankingsService } from "./rankings.js";
import { auditLedgerService } from "./auditLedger.js";
import { TournamentService } from "./tournament.js";
import { TeamChallengeService } from "./teamChallenge.js";
import {
  evaluateMatchResultSemantics,
  formatMatchScoreForNotification,
  normalizeSubmittedScoreLine,
  type ScorePerspective,
} from "../utils/matchResultSemantics.js";
import { rootDbError } from '../utils/dbErrors.js';
import { resolveMatchedTournamentBout } from "../utils/tournamentBoutJoin.js";

export function computePairFingerprint(
  athleteAId: string,
  athleteBId: string,
  arm: string
): string {
  const a = String(athleteAId).trim();
  const b = String(athleteBId).trim();
  const minId = a < b ? a : b;
  const maxId = a < b ? b : a;
  return `${minId}:${maxId}:${String(arm).trim().toUpperCase()}`;
}

export class MatchIntegrityError extends ConflictError {
  statusCode: number;
  payload: Record<string, any>;

  constructor(statusCode: number, payload: Record<string, any>) {
    super(payload.message || "Match integrity conflict");
    this.name = "MatchIntegrityError";
    this.statusCode = statusCode;
    this.payload = payload;
  }
}

export interface CreateMatchInput {
  challengerId: string;
  opponentId: string;
  arm: "LEFT" | "RIGHT" | "left" | "right";
  winnerId: string;
  scoreLine: string;
  scorePerspective?: ScorePerspective | string;
  evidenceUrl?: string;
  province?: string;
  idempotencyKey?: string;
  matchContext?: "STANDALONE" | "TOURNAMENT" | "TEAM_CHALLENGE" | string;
  tournamentId?: string | null;
  divisionKey?: string | null;
  roundNumber?: number | null;
  tournamentBoutId?: string | null;
  teamChallengeBoutId?: string | null;
  submissionMode?: "NORMAL" | "OVERRIDE" | "NEXT_ROUND" | string;
  targetMatchId?: string | null;
  overrideReason?: string | null;
}

const INACTIVE_MATCH_STATUSES = new Set(["OVERRIDDEN", "VOID", "VOIDED"]);
const OVERRIDE_WINDOW_MS = 48 * 60 * 60 * 1000; // 48 hours
export const OPPONENT_COOLDOWN_MS = 144 * 60 * 60 * 1000; // 6 days (144 hours)
export const PACING_COOLDOWN_MS = 15 * 60 * 1000; // 15 minutes
export const DAILY_WINDOW_MS = 24 * 60 * 60 * 1000; // 24 hours
export const ATHLETE_DAILY_STANDALONE_CAP = 3;
const REFEREE_DAILY_STANDALONE_CAP = 10;

function isActiveMatchStatus(status?: string | null): boolean {
  if (!status) return true;
  return !INACTIVE_MATCH_STATUSES.has(String(status).toUpperCase());
}

function getMatchTimestampMs(m: any): number {
  const raw = m?.createdAt ?? m?.verifiedAt ?? m?.updatedAt;
  if (!raw) return 0;
  const t = raw instanceof Date ? raw.getTime() : new Date(raw).getTime();
  return Number.isNaN(t) ? 0 : t;
}

export class MatchService {
  /**
   * Submit/Ingest a new competitive match with context-aware duplicate locks,
   * 48-hour override window interception, 6-day per-arm opponent cooldowns,
   * 15-minute pacing, daily caps, and atomic referee overrides.
   */
  static async createMatch(refereeId: string, input: CreateMatchInput, idempotencyKey?: string) {
    // 1. Convert arm to uppercase for standardization
    const armUpper = input.arm.toUpperCase() as "LEFT" | "RIGHT";
    if (armUpper !== "LEFT" && armUpper !== "RIGHT") {
      throw new BadRequestError("Invalid arm field. Must be 'LEFT' or 'RIGHT'.");
    }

    // 2. Validate challenger and opponent aren't the same
    if (input.challengerId === input.opponentId) {
      throw new BadRequestError("Challenger and Opponent cannot be the same athlete profile.");
    }

    // 3. Validate winner is one of the participants
    if (input.winnerId !== input.challengerId && input.winnerId !== input.opponentId) {
      throw new BadRequestError("Winner must be either the Challenger or the Opponent.");
    }

    // 4. Validate scoreLine format & canonical corner-ordered direction (numeric-only for standalone/rated matches)
    const normalizedScore = normalizeSubmittedScoreLine({
      scoreLine: input.scoreLine,
      winnerId: input.winnerId,
      athleteAId: input.challengerId,
      athleteBId: input.opponentId,
      scorePerspective: input.scorePerspective,
      allowNonNumeric: false,
    });
    const scoreA = normalizedScore.scoreA!;
    const scoreB = normalizedScore.scoreB!;
    input = { ...input, scoreLine: normalizedScore.canonicalScoreLine! };

    // Normalize context & submissionMode
    const effectiveIdempotencyKey =
      (idempotencyKey || input.idempotencyKey || "").trim() || undefined;
    const rawContext = (input.matchContext || "").trim().toUpperCase();
    const matchContext: "STANDALONE" | "TOURNAMENT" | "TEAM_CHALLENGE" =
      rawContext === "TOURNAMENT" || rawContext === "TEAM_CHALLENGE" || rawContext === "STANDALONE"
        ? (rawContext as any)
        : input.tournamentId || input.tournamentBoutId
        ? "TOURNAMENT"
        : input.teamChallengeBoutId
        ? "TEAM_CHALLENGE"
        : "STANDALONE";

    const rawMode = (input.submissionMode || "NORMAL").trim().toUpperCase();
    const submissionMode: "NORMAL" | "OVERRIDE" | "NEXT_ROUND" =
      rawMode === "OVERRIDE" || rawMode === "NEXT_ROUND" ? (rawMode as any) : "NORMAL";

    const pairFingerprint = computePairFingerprint(
      input.challengerId,
      input.opponentId,
      armUpper
    );

    // 5. Idempotency short-circuit check (only for active matches and non-override replays)
    if (effectiveIdempotencyKey) {
      const [existingMatch] = await db
        .select()
        .from(matches)
        .where(eq(matches.idempotencyKey, effectiveIdempotencyKey))
        .limit(1);

      if (existingMatch && isActiveMatchStatus(existingMatch.status)) {
        return existingMatch;
      }
    }

    // 6. Fetch profiles to verify they exist
    const [challengerProfile] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.id, input.challengerId))
      .limit(1);

    if (!challengerProfile) {
      throw new NotFoundError("Challenger athlete profile not found");
    }

    const [opponentProfile] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.id, input.opponentId))
      .limit(1);

    if (!opponentProfile) {
      throw new NotFoundError("Opponent athlete profile not found");
    }

    // 6b. Integrity check: a referee cannot officiate their own rated match
    if (challengerProfile.userId === refereeId || opponentProfile.userId === refereeId) {
      throw new ForbiddenError("Referees cannot officiate their own rated match.");
    }

    // 7. Verify referee is registered and holds an authorized role.
    const [refereeUser] = await db
      .select()
      .from(users)
      .where(eq(users.id, refereeId))
      .limit(1);

    if (!refereeUser) {
      throw new NotFoundError("Referee user profile not found");
    }

    const AUTHORIZED_SUBMITTER_ROLES = [
      UserRole.REFEREE,
      UserRole.PROVINCIAL_DIRECTOR,
      UserRole.NATIONAL_DIRECTOR,
      UserRole.SYSTEM_ADMIN,
    ];
    const hasAuthorizedRole =
      AUTHORIZED_SUBMITTER_ROLES.includes(refereeUser.role as UserRole) ||
      (await UserRoleService.hasActiveRole(refereeId, AUTHORIZED_SUBMITTER_ROLES));
    if (!hasAuthorizedRole) {
      throw new ForbiddenError(
        "Only referees, directors, or system administrators may submit match results."
      );
    }

    // Active certification check: referees submitting official match records must hold active certification
    if (refereeUser.role === UserRole.REFEREE) {
      await RefereeCertificationService.assertActiveCertification(refereeId);
    }

    const actorJurisdiction =
      ((refereeUser as any).province as string | null | undefined) ??
      ((refereeUser as any).regionalCoverage as string | null | undefined) ??
      null;
    const authoritativeProvince =
      challengerProfile.province ??
      opponentProfile.province ??
      actorJurisdiction ??
      null;

    if (input.province && input.province.trim().length > 0) {
      const requestedProvince = input.province.trim();
      if (
        authoritativeProvince &&
        requestedProvince.toLowerCase() !== authoritativeProvince.trim().toLowerCase()
      ) {
        throw new ForbiddenError(
          `Cannot override authoritative match province (${authoritativeProvince}) with client-supplied province (${requestedProvince}).`
        );
      }
      if (
        actorJurisdiction &&
        requestedProvince.toLowerCase() !== actorJurisdiction.trim().toLowerCase()
      ) {
        throw new ForbiddenError(
          `Cannot submit a match for province (${requestedProvince}) outside official jurisdiction (${actorJurisdiction}).`
        );
      }
    }

    if (refereeUser.role === UserRole.PROVINCIAL_DIRECTOR) {
      if (
        !actorJurisdiction ||
        !authoritativeProvince ||
        actorJurisdiction.trim().toLowerCase() !== authoritativeProvince.trim().toLowerCase()
      ) {
        throw new ForbiddenError(
          `Provincial directors can only submit matches within their assigned province (${actorJurisdiction || "unassigned"}).`
        );
      }
    }

    const matchProvince = authoritativeProvince;

    // 7b. If TEAM_CHALLENGE, verify Official Rated Club War bout, accepted referee assignment, and active status
    let verifiedTeamChallengeBout: any = null;
    let verifiedTeamChallenge: any = null;
    if (matchContext === "TEAM_CHALLENGE" && input.teamChallengeBoutId) {
      const [boutRow] = await db
        .select()
        .from(teamChallengeBouts)
        .where(eq(teamChallengeBouts.id, input.teamChallengeBoutId))
        .limit(1);
      if (!boutRow) {
        throw new NotFoundError("Club War bout not found.");
      }

      const [challengeRow] = await db
        .select()
        .from(teamChallenges)
        .where(eq(teamChallenges.id, boutRow.challengeId))
        .limit(1);
      if (!challengeRow) {
        throw new NotFoundError("Parent Club War challenge not found.");
      }

      if (challengeRow.mode !== "OFFICIAL_RATED") {
        throw new BadRequestError(
          "Official referee scorepad match ingestion is only valid for OFFICIAL_RATED Club Wars."
        );
      }

      const DIRECTOR_OVERRIDE_ROLES = [
        UserRole.PROVINCIAL_DIRECTOR,
        UserRole.NATIONAL_DIRECTOR,
        UserRole.SYSTEM_ADMIN,
      ];
      const isDirectorOverride = DIRECTOR_OVERRIDE_ROLES.includes(
        refereeUser.role as UserRole
      );

      if (
        !isDirectorOverride &&
        (challengeRow.refereeUserId !== refereeId ||
          challengeRow.refereeStatus !== "ACCEPTED")
      ) {
        throw new ForbiddenError(
          "Only the assigned and accepted certified referee for this Official Club War may submit bout results."
        );
      }

      if (
        !["LINEUP_LOCKED", "SCHEDULE_PROPOSED", "SCHEDULED", "IN_PROGRESS", "COMPLETED"].includes(
          challengeRow.status
        )
      ) {
        throw new ConflictError(
          `Cannot submit Official Club War bout results while challenge status is ${challengeRow.status}.`
        );
      }

      verifiedTeamChallengeBout = boutRow;
      verifiedTeamChallenge = challengeRow;
    }

    // 8. Handle OVERRIDE submission mode via Atomic Override Transaction
    if (submissionMode === "OVERRIDE") {
      return await MatchService.executeAtomicOverride({
        refereeId,
        refereeUser,
        input,
        armUpper,
        matchContext,
        pairFingerprint,
        matchProvince,
        effectiveIdempotencyKey,
        challengerProfile,
        opponentProfile,
      });
    }

    // 9. Context-Aware Integrity, Duplicate Lock, 48h Window & Cooldown Enforcement
    // Peer-unverified casual matches never interfere with Official Sanctioned cooldowns or records.
    const allMatches = await db.select().from(matches);
    const activeMatches = allMatches.filter(
      (m: any) =>
        isActiveMatchStatus(m.status) &&
        String(m.verificationTier || "OFFICIAL_SANCTIONED").toUpperCase() !== "PEER_UNVERIFIED"
    );
    const nowMs = Date.now();
    const armLabel = armUpper === "LEFT" ? "Left Arm" : "Right Arm";
    const otherArmLabel = armUpper === "LEFT" ? "Right Arm" : "Left Arm";

    const buildExistingMatchSummary = (existing: any) => {
      const existingChallengerIsA = existing.challengerId === challengerProfile.id;
      const aName = existingChallengerIsA
        ? challengerProfile.displayName
        : opponentProfile.displayName;
      const bName = existingChallengerIsA
        ? opponentProfile.displayName
        : challengerProfile.displayName;
      const winnerName =
        existing.winnerId === challengerProfile.id
          ? challengerProfile.displayName
          : existing.winnerId === opponentProfile.id
          ? opponentProfile.displayName
          : "Winner";
      const createdAtIso =
        existing.createdAt instanceof Date
          ? existing.createdAt.toISOString()
          : existing.createdAt
          ? new Date(existing.createdAt).toISOString()
          : new Date().toISOString();
      return {
        id: existing.id,
        athleteAId: existing.challengerId,
        athleteBId: existing.opponentId,
        athleteAName: aName,
        athleteBName: bName,
        arm: String(existing.arm || armUpper).toUpperCase(),
        score: existing.scoreLine,
        scoreLine: existing.scoreLine,
        winnerId: existing.winnerId,
        winnerName,
        submittedAt: createdAtIso,
        matchContext: existing.matchContext || "STANDALONE",
        tournamentId: existing.tournamentId || null,
        divisionKey: existing.divisionKey || null,
        roundNumber: existing.roundNumber ?? null,
        tournamentBoutId: existing.tournamentBoutId || null,
        teamChallengeBoutId: existing.teamChallengeBoutId || null,
      };
    };

    const matchesSamePairAndArm = (m: any): boolean => {
      const mFp =
        m.pairFingerprint ||
        computePairFingerprint(m.challengerId, m.opponentId, String(m.arm || "RIGHT"));
      return mFp === pairFingerprint;
    };

    if (matchContext === "STANDALONE") {
      const activeStandalone = activeMatches
        .filter((m: any) => (m.matchContext || "STANDALONE").toUpperCase() === "STANDALONE")
        .sort((a: any, b: any) => getMatchTimestampMs(b) - getMatchTimestampMs(a));

      const samePairSameArm = activeStandalone.filter(matchesSamePairAndArm);
      const mostRecentPairMatch = samePairSameArm[0];

      if (mostRecentPairMatch) {
        const elapsedMs = Math.max(0, nowMs - getMatchTimestampMs(mostRecentPairMatch));

        // Step 9a: 48-Hour Override Window Check FIRST
        if (elapsedMs <= OVERRIDE_WINDOW_MS) {
          const message = `A ${armLabel} match between ${challengerProfile.displayName} and ${opponentProfile.displayName} was already recorded within the last 48 hours.`;
          throw new MatchIntegrityError(409, {
            code: "RECENT_MATCH_CONFLICT",
            canOverride: true,
            canRecordNextRound: false,
            withinOverrideWindow: true,
            existingMatch: buildExistingMatchSummary(mostRecentPairMatch),
            message,
            detail: message,
          });
        }

        // Step 9b: 6-Day (144-Hour) Per-Hand Same-Opponent Cooldown
        if (elapsedMs < OPPONENT_COOLDOWN_MS) {
          const unlocksAtMs = getMatchTimestampMs(mostRecentPairMatch) + OPPONENT_COOLDOWN_MS;
          const retryAfterSeconds = Math.max(1, Math.ceil((unlocksAtMs - nowMs) / 1000));
          const days = Math.floor(retryAfterSeconds / 86400);
          const hours = Math.max(1, Math.ceil((retryAfterSeconds % 86400) / 3600));
          const durationText = days > 0 ? `${days}d ${hours}h` : `${hours}h`;
          const message = `${armLabel} cooldown active between ${challengerProfile.displayName} and ${opponentProfile.displayName}. Unlocks in ${durationText} (${otherArmLabel} remains open).`;
          throw new MatchIntegrityError(429, {
            code: "OPPONENT_ARM_COOLDOWN",
            canOverride: false,
            canRecordNextRound: false,
            withinOverrideWindow: false,
            retryAfterSeconds,
            unlocksAt: new Date(unlocksAtMs).toISOString(),
            existingMatch: buildExistingMatchSummary(mostRecentPairMatch),
            message,
            detail: message,
          });
        }
      }

      // Step 9c: 15-Minute Pacing Gap (per athlete, per hand, standalone only)
      const sameArmStandalone = activeStandalone.filter(
        (m: any) => String(m.arm || "RIGHT").toUpperCase() === armUpper
      );

      for (const participant of [challengerProfile, opponentProfile]) {
        const latestForAthlete = sameArmStandalone.find(
          (m: any) => m.challengerId === participant.id || m.opponentId === participant.id
        );
        if (latestForAthlete) {
          const elapsedMs = Math.max(0, nowMs - getMatchTimestampMs(latestForAthlete));
          if (elapsedMs < PACING_COOLDOWN_MS) {
            const unlocksAtMs = getMatchTimestampMs(latestForAthlete) + PACING_COOLDOWN_MS;
            const retryAfterSeconds = Math.max(1, Math.ceil((unlocksAtMs - nowMs) / 1000));
            const minsLeft = Math.max(1, Math.ceil(retryAfterSeconds / 60));
            const message = `${armLabel} 15-minute recovery pacing active for ${participant.displayName}. Ready in ${minsLeft}m (${otherArmLabel} remains open).`;
            throw new MatchIntegrityError(429, {
              code: "ATHLETE_PACING_COOLDOWN",
              canOverride: false,
              canRecordNextRound: false,
              withinOverrideWindow: false,
              retryAfterSeconds,
              unlocksAt: new Date(unlocksAtMs).toISOString(),
              message,
              detail: message,
            });
          }
        }
      }

      // Step 9d: Max 3 standalone rated matches per day per hand per athlete
      for (const participant of [challengerProfile, opponentProfile]) {
        const dailyForAthlete = sameArmStandalone.filter(
          (m: any) =>
            (m.challengerId === participant.id || m.opponentId === participant.id) &&
            nowMs - getMatchTimestampMs(m) <= DAILY_WINDOW_MS
        );
        if (dailyForAthlete.length >= ATHLETE_DAILY_STANDALONE_CAP) {
          const oldestInWindow = dailyForAthlete[dailyForAthlete.length - 1];
          const unlocksAtMs = getMatchTimestampMs(oldestInWindow) + DAILY_WINDOW_MS;
          const retryAfterSeconds = Math.max(1, Math.ceil((unlocksAtMs - nowMs) / 1000));
          const message = `Daily standalone limit reached: ${participant.displayName} has already completed ${ATHLETE_DAILY_STANDALONE_CAP} ${armLabel} standalone matches in the last 24 hours (${otherArmLabel} remains open).`;
          throw new MatchIntegrityError(429, {
            code: "ATHLETE_DAILY_CAP",
            canOverride: false,
            canRecordNextRound: false,
            withinOverrideWindow: false,
            retryAfterSeconds,
            unlocksAt: new Date(unlocksAtMs).toISOString(),
            message,
            detail: message,
          });
        }
      }

      // Step 9e: Max 10 unattached standalone Quick Entry matches per day per referee
      const dailyForReferee = activeStandalone.filter(
        (m: any) =>
          m.refereeId === refereeId && nowMs - getMatchTimestampMs(m) <= DAILY_WINDOW_MS
      );
      if (dailyForReferee.length >= REFEREE_DAILY_STANDALONE_CAP) {
        const oldestInWindow = dailyForReferee[dailyForReferee.length - 1];
        const unlocksAtMs = getMatchTimestampMs(oldestInWindow) + DAILY_WINDOW_MS;
        const retryAfterSeconds = Math.max(1, Math.ceil((unlocksAtMs - nowMs) / 1000));
        const message = `Daily standalone officiating limit reached (${REFEREE_DAILY_STANDALONE_CAP} standalone Quick Entry matches per 24 hours). Sanctioned tournament bouts remain unrestricted.`;
        throw new MatchIntegrityError(429, {
          code: "REFEREE_DAILY_CAP",
          canOverride: false,
          canRecordNextRound: false,
          withinOverrideWindow: false,
          retryAfterSeconds,
          unlocksAt: new Date(unlocksAtMs).toISOString(),
          message,
          detail: message,
        });
      }
    } else if (matchContext === "TOURNAMENT") {
      // Case 2 — TOURNAMENT Sanctioned Elimination Matches
      // Exempt from 6-day cooldown, 15-min gap, and daily athlete/referee caps.
      const activeTournamentMatches = activeMatches
        .filter((m: any) => (m.matchContext || "").toUpperCase() === "TOURNAMENT")
        .sort((a: any, b: any) => getMatchTimestampMs(b) - getMatchTimestampMs(a));

      // 1. Check exact same tournamentBoutId lock
      const sameBoutMatch = input.tournamentBoutId
        ? activeTournamentMatches.find(
            (m: any) =>
              m.tournamentBoutId === input.tournamentBoutId &&
              (!input.tournamentId || !m.tournamentId || m.tournamentId === input.tournamentId)
          )
        : undefined;

      // 2. Check same (tournamentId, divisionKey, roundNumber, pairFingerprint)
      const sameRoundPairMatch =
        input.tournamentId && input.roundNumber !== undefined && input.roundNumber !== null
          ? activeTournamentMatches.find(
              (m: any) =>
                m.tournamentId === input.tournamentId &&
                (input.divisionKey ? m.divisionKey === input.divisionKey : true) &&
                Number(m.roundNumber) === Number(input.roundNumber) &&
                matchesSamePairAndArm(m)
            )
          : undefined;

      // 3. Check same pair in same tournament/division within 48h (potential rematch / next round)
      const sameTourneyPairMatch = activeTournamentMatches.find(
        (m: any) =>
          (!input.tournamentId || m.tournamentId === input.tournamentId) &&
          (!input.divisionKey || !m.divisionKey || m.divisionKey === input.divisionKey) &&
          matchesSamePairAndArm(m) &&
          nowMs - getMatchTimestampMs(m) <= OVERRIDE_WINDOW_MS
      );

      const conflictingMatch = sameBoutMatch || sameRoundPairMatch || sameTourneyPairMatch;
      if (conflictingMatch) {
        const within48h =
          nowMs - getMatchTimestampMs(conflictingMatch) <= OVERRIDE_WINDOW_MS;
        const isSameBout = Boolean(
          input.tournamentBoutId &&
            conflictingMatch.tournamentBoutId &&
            input.tournamentBoutId === conflictingMatch.tournamentBoutId
        );
        const isSameRound = Boolean(
          input.roundNumber !== undefined &&
            input.roundNumber !== null &&
            conflictingMatch.roundNumber !== undefined &&
            conflictingMatch.roundNumber !== null &&
            Number(input.roundNumber) === Number(conflictingMatch.roundNumber)
        );
        const canRecordNextRound = !isSameBout && !isSameRound;

        if (submissionMode === "NEXT_ROUND") {
          if (!canRecordNextRound) {
            const message =
              "Cannot record as Next-Round Match: this submission targets the exact same tournament bout or round. Use Override Result to correct the existing bout.";
            throw new MatchIntegrityError(409, {
              code: "TOURNAMENT_MATCH_CONFLICT",
              canOverride: within48h,
              canRecordNextRound: false,
              withinOverrideWindow: within48h,
              existingMatch: buildExistingMatchSummary(conflictingMatch),
              message,
              detail: message,
            });
          }
          // Genuinely a distinct round/bout (e.g. Winners Bracket -> Losers/Grand Finals): proceed!
        } else {
          const message = isSameBout || isSameRound
            ? `A result for this ${armLabel} tournament bout between ${challengerProfile.displayName} and ${opponentProfile.displayName} was already recorded.`
            : `A ${armLabel} tournament match between ${challengerProfile.displayName} and ${opponentProfile.displayName} was already recorded in this division. Override the previous result or confirm this is a Next-Round Match.`;
          throw new MatchIntegrityError(409, {
            code: "TOURNAMENT_MATCH_CONFLICT",
            canOverride: within48h,
            canRecordNextRound,
            withinOverrideWindow: within48h,
            existingMatch: buildExistingMatchSummary(conflictingMatch),
            message,
            detail: message,
          });
        }
      }
    } else if (matchContext === "TEAM_CHALLENGE") {
      // Case 3 — TEAM_CHALLENGE Official Club War Bouts
      if (input.teamChallengeBoutId) {
        const existingTeamBout = activeMatches.find(
          (m: any) => m.teamChallengeBoutId === input.teamChallengeBoutId
        );
        if (existingTeamBout) {
          const within48h =
            nowMs - getMatchTimestampMs(existingTeamBout) <= OVERRIDE_WINDOW_MS;
          const message = `A result for this Team Challenge bout between ${challengerProfile.displayName} and ${opponentProfile.displayName} was already recorded.`;
          throw new MatchIntegrityError(409, {
            code: "TEAM_CHALLENGE_BOUT_CONFLICT",
            canOverride: within48h,
            canRecordNextRound: false,
            withinOverrideWindow: within48h,
            existingMatch: buildExistingMatchSummary(existingTeamBout),
            message,
            detail: message,
          });
        }
      }
    }

    // 10a. Official Rated Club War Bout -> Atomic Verified Match, ELO Ledger & Fight Card Score Sync
    if (
      matchContext === "TEAM_CHALLENGE" &&
      verifiedTeamChallengeBout &&
      verifiedTeamChallenge
    ) {
      return await db.transaction(async (tx) => {
        const now = new Date();
        const sortedIds = [challengerProfile.id, opponentProfile.id].sort();
        const lockedRows = await Promise.all(
          sortedIds.map((id) =>
            tx
              .select()
              .from(athleteProfiles)
              .where(eq(athleteProfiles.id, id))
              .for("update")
              .limit(1)
          )
        );
        const lockedChallenger =
          lockedRows.find(([ap]) => ap?.id === input.challengerId)?.[0] ||
          challengerProfile;
        const lockedOpponent =
          lockedRows.find(([ap]) => ap?.id === input.opponentId)?.[0] ||
          opponentProfile;

        const ratingC =
          armUpper === "LEFT"
            ? lockedChallenger.leftArmElo
            : lockedChallenger.rightArmElo;
        const ratingO =
          armUpper === "LEFT"
            ? lockedOpponent.leftArmElo
            : lockedOpponent.rightArmElo;

        const allMatchesInTx = await tx.select().from(matches);
        const countVerified = (athleteId: string) =>
          allMatchesInTx.filter(
            (m: any) =>
              String(m.arm || "").toUpperCase() === armUpper &&
              m.status === "VERIFIED" &&
              (m.challengerId === athleteId || m.opponentId === athleteId)
          ).length;

        const getK = (matchesCount: number, elo: number) => {
          if (matchesCount < 10) return 64;
          if (elo >= 2200) return 16;
          return 32;
        };

        const kC = getK(countVerified(input.challengerId), ratingC);
        const kO = getK(countVerified(input.opponentId), ratingO);

        const expectedC = 1 / (1 + Math.pow(10, (ratingO - ratingC) / 400));
        const expectedO = 1 / (1 + Math.pow(10, (ratingC - ratingO) / 400));

        const isWinnerChallenger = input.winnerId === input.challengerId;
        const actualC = isWinnerChallenger ? 1 : 0;
        const actualO = isWinnerChallenger ? 0 : 1;

        const deltaC = Math.round(kC * (actualC - expectedC));
        const deltaO = Math.round(kO * (actualO - expectedO));

        const newRatingC = Math.max(1000, ratingC + deltaC);
        const newRatingO = Math.max(1000, ratingO + deltaO);

        const effOverallC =
          typeof (armUpper === "LEFT" ? lockedChallenger.overallLeftArmElo : lockedChallenger.overallRightArmElo) === "number" &&
          !((armUpper === "LEFT" ? lockedChallenger.overallLeftArmElo : lockedChallenger.overallRightArmElo) === 1000 && ratingC !== 1000)
            ? (armUpper === "LEFT" ? lockedChallenger.overallLeftArmElo : lockedChallenger.overallRightArmElo)
            : ratingC;
        const effOverallO =
          typeof (armUpper === "LEFT" ? lockedOpponent.overallLeftArmElo : lockedOpponent.overallRightArmElo) === "number" &&
          !((armUpper === "LEFT" ? lockedOpponent.overallLeftArmElo : lockedOpponent.overallRightArmElo) === 1000 && ratingO !== 1000)
            ? (armUpper === "LEFT" ? lockedOpponent.overallLeftArmElo : lockedOpponent.overallRightArmElo)
            : ratingO;
        const newOverallC = Math.max(1000, effOverallC + deltaC);
        const newOverallO = Math.max(1000, effOverallO + deltaO);

        if (armUpper === "LEFT") {
          await tx
            .update(athleteProfiles)
            .set({ leftArmElo: newRatingC, overallLeftArmElo: newOverallC, updatedAt: now })
            .where(eq(athleteProfiles.id, input.challengerId));
          await tx
            .update(athleteProfiles)
            .set({ leftArmElo: newRatingO, overallLeftArmElo: newOverallO, updatedAt: now })
            .where(eq(athleteProfiles.id, input.opponentId));
        } else {
          await tx
            .update(athleteProfiles)
            .set({ rightArmElo: newRatingC, overallRightArmElo: newOverallC, updatedAt: now })
            .where(eq(athleteProfiles.id, input.challengerId));
          await tx
            .update(athleteProfiles)
            .set({ rightArmElo: newRatingO, overallRightArmElo: newOverallO, updatedAt: now })
            .where(eq(athleteProfiles.id, input.opponentId));
        }

        const [verifiedMatch] = await tx
          .insert(matches)
          .values({
            challengerId: input.challengerId,
            opponentId: input.opponentId,
            arm: armUpper,
            refereeId,
            winnerId: input.winnerId,
            scoreLine: input.scoreLine,
            status: "VERIFIED",
            evidenceUrl: input.evidenceUrl || null,
            idempotencyKey: effectiveIdempotencyKey || null,
            province: matchProvince,
            matchContext: "TEAM_CHALLENGE",
            tournamentId: null,
            divisionKey: verifiedTeamChallengeBout.weightCategory || input.divisionKey || null,
            roundNumber: verifiedTeamChallengeBout.boutOrder ?? input.roundNumber ?? null,
            tournamentBoutId: null,
            teamChallengeBoutId: verifiedTeamChallengeBout.id,
            pairFingerprint,
            athleteAEloBefore: ratingC,
            athleteAEloAfter: newRatingC,
            athleteAEloDelta: deltaC,
            athleteBEloBefore: ratingO,
            athleteBEloAfter: newRatingO,
            athleteBEloDelta: deltaO,
            verifiedAt: now,
          })
          .returning();

        await tx.insert(eloLedger).values({
          matchId: verifiedMatch.id,
          athleteId: input.challengerId,
          arm: armUpper,
          previousElo: ratingC,
          newElo: newRatingC,
          eloDelta: deltaC,
        });

        await tx.insert(eloLedger).values({
          matchId: verifiedMatch.id,
          athleteId: input.opponentId,
          arm: armUpper,
          previousElo: ratingO,
          newElo: newRatingO,
          eloDelta: deltaO,
        });

        const winnerSide =
          input.winnerId === verifiedTeamChallengeBout.challengerAthleteId
            ? "CHALLENGER"
            : "OPPONENT";
        const isInputOrderSameAsBout =
          input.challengerId === verifiedTeamChallengeBout.challengerAthleteId;
        const boutScoreChallenger = isInputOrderSameAsBout ? scoreA : scoreB;
        const boutScoreOpponent = isInputOrderSameAsBout ? scoreB : scoreA;

        await tx
          .update(teamChallengeBouts)
          .set({
            status: "COMPLETED",
            matchId: verifiedMatch.id,
            winnerSide,
            winnerAthleteId: input.winnerId,
            scoreChallenger: boutScoreChallenger,
            scoreOpponent: boutScoreOpponent,
            updatedAt: now,
          })
          .where(eq(teamChallengeBouts.id, verifiedTeamChallengeBout.id));

        const allBouts = await tx
          .select()
          .from(teamChallengeBouts)
          .where(eq(teamChallengeBouts.challengeId, verifiedTeamChallenge.id));

        const activeBouts = allBouts.filter((b: any) => b.status !== "DROPPED");
        const challengerScore = activeBouts.filter(
          (b: any) => b.status === "COMPLETED" && b.winnerSide === "CHALLENGER"
        ).length;
        const opponentScore = activeBouts.filter(
          (b: any) => b.status === "COMPLETED" && b.winnerSide === "OPPONENT"
        ).length;
        const allCompleted =
          activeBouts.length > 0 &&
          activeBouts.every((b: any) => b.status === "COMPLETED");

        const winnerTeamId = allCompleted
          ? challengerScore > opponentScore
            ? verifiedTeamChallenge.challengerTeamId
            : opponentScore > challengerScore
            ? verifiedTeamChallenge.opponentTeamId
            : null
          : null;

        const wasAlreadyCompleted =
          verifiedTeamChallenge.status === "COMPLETED";

        await tx
          .update(teamChallenges)
          .set({
            challengerScore,
            opponentScore,
            status: allCompleted ? "COMPLETED" : "IN_PROGRESS",
            winnerTeamId: allCompleted ? winnerTeamId : null,
            completedAt: allCompleted ? now : null,
            updatedAt: now,
          })
          .where(eq(teamChallenges.id, verifiedTeamChallenge.id));

        if (allCompleted && !wasAlreadyCompleted) {
          await TeamChallengeService.applyTeamRecordDeltaInTx(
            tx,
            verifiedTeamChallenge.challengerTeamId,
            verifiedTeamChallenge.opponentTeamId,
            winnerTeamId,
            1
          );
        }

        await tx.insert(auditLogs).values({
          userId: refereeId,
          action: "MATCH_SUBMITTED",
          details: {
            matchId: verifiedMatch.id,
            challengerId: verifiedMatch.challengerId,
            opponentId: verifiedMatch.opponentId,
            matchContext: "TEAM_CHALLENGE",
            teamChallengeBoutId: verifiedTeamChallengeBout.id,
            teamChallengeId: verifiedTeamChallenge.id,
            deltaC,
            deltaO,
          },
        });

        RankingsService.clearCache();

        logger.info(
          {
            matchId: verifiedMatch.id,
            teamChallengeId: verifiedTeamChallenge.id,
            teamChallengeBoutId: verifiedTeamChallengeBout.id,
          },
          "Official Club War bout match verified and team score synced"
        );

        return verifiedMatch;
      });
    }

    // 10. Insert match record with PENDING_VERIFICATION status by default
    const [match] = await db
      .insert(matches)
      .values({
        challengerId: input.challengerId,
        opponentId: input.opponentId,
        arm: armUpper,
        refereeId,
        winnerId: input.winnerId,
        scoreLine: input.scoreLine,
        status: "PENDING_VERIFICATION",
        evidenceUrl: input.evidenceUrl || null,
        idempotencyKey: effectiveIdempotencyKey || null,
        province: matchProvince,
        matchContext,
        tournamentId: input.tournamentId || null,
        divisionKey: input.divisionKey || null,
        roundNumber: input.roundNumber ?? null,
        tournamentBoutId: input.tournamentBoutId || null,
        teamChallengeBoutId: input.teamChallengeBoutId || null,
        pairFingerprint,
      })
      .returning();

    // 11. Write audit log entry
    await db.insert(auditLogs).values({
      userId: refereeId,
      action: "MATCH_SUBMITTED",
      details: {
        matchId: match.id,
        challengerId: match.challengerId,
        opponentId: match.opponentId,
        matchContext,
        tournamentId: match.tournamentId,
        roundNumber: match.roundNumber,
      },
    });

    logger.info({ matchId: match.id, matchContext }, "Match submitted and ingested successfully");

    return match;
  }

  /**
   * Atomic Override Transaction (48-Hour Window)
   * Never hard-deletes matches: reverses original ELO deltas, marks original match OVERRIDDEN,
   * inserts replacement VERIFIED match linked via overridesMatchId/supersededByMatchId,
   * applies new ELO deltas once, syncs tournament bracket progression if linked,
   * and appends an immutable SHA-256 hash-chained MATCH_OVERRIDE audit event.
   */
  static async executeAtomicOverride(params: {
    refereeId: string;
    refereeUser: any;
    input: CreateMatchInput;
    armUpper: "LEFT" | "RIGHT";
    matchContext: "STANDALONE" | "TOURNAMENT" | "TEAM_CHALLENGE";
    pairFingerprint: string;
    matchProvince: string | null;
    effectiveIdempotencyKey?: string;
    challengerProfile: any;
    opponentProfile: any;
  }) {
    const {
      refereeId,
      refereeUser,
      input,
      armUpper,
      matchContext,
      pairFingerprint,
      matchProvince,
      effectiveIdempotencyKey,
      challengerProfile,
      opponentProfile,
    } = params;

    const reason = (input.overrideReason || "").trim();
    if (reason.length < 5) {
      throw new BadRequestError(
        "A written override reason of at least 5 characters is required to override an official match result."
      );
    }

    let linkedBracketIdToReconcile: string | null = null;
    let auditPayloadToLog: Record<string, any> | null = null;
    let newMatchEntityId: string | null = null;

    const overrideResult = await db.transaction(async (tx) => {
      // 1. Locate and lock target match (SELECT ... FOR UPDATE)
      let targetMatch: any = null;
      if (input.targetMatchId) {
        const [found] = await tx
          .select()
          .from(matches)
          .where(eq(matches.id, input.targetMatchId))
          .for("update")
          .limit(1);
        targetMatch = found || null;
      }

      if (!targetMatch) {
        // Fallback lookup by tournamentBoutId, teamChallengeBoutId, or pairFingerprint within 48h
        const allCandidateRows = await tx.select().from(matches);
        const candidates = allCandidateRows
          .filter((m: any) => {
            if (!isActiveMatchStatus(m.status)) return false;
            if (input.tournamentBoutId && m.tournamentBoutId === input.tournamentBoutId) {
              return true;
            }
            if (input.teamChallengeBoutId && m.teamChallengeBoutId === input.teamChallengeBoutId) {
              return true;
            }
            const mFp =
              m.pairFingerprint ||
              computePairFingerprint(m.challengerId, m.opponentId, String(m.arm || "RIGHT"));
            return mFp === pairFingerprint;
          })
          .sort((a: any, b: any) => getMatchTimestampMs(b) - getMatchTimestampMs(a));
        targetMatch = candidates[0] || null;
      }

      if (!targetMatch) {
        throw new NotFoundError("Target match to override was not found.");
      }

      if (targetMatch.status === "OVERRIDDEN") {
        throw new ConflictError("This match has already been overridden.");
      }
      if (targetMatch.status === "VOID" || targetMatch.status === "VOIDED") {
        throw new ConflictError("Cannot override a voided match.");
      }

      const now = new Date();
      const nowMs = now.getTime();
      const targetCreatedMs = getMatchTimestampMs(targetMatch);
      if (nowMs - targetCreatedMs > OVERRIDE_WINDOW_MS) {
        throw new ForbiddenError(
          "The 48-hour referee override window has expired for this match. Contact Federation Administration for historical arbitration."
        );
      }

      // 2. Lock both athlete profiles in deterministic ID order
      const sortedAthleteIds = [challengerProfile.id, opponentProfile.id].sort();
      const lockedRows = await Promise.all(
        sortedAthleteIds.map((id) =>
          tx
            .select()
            .from(athleteProfiles)
            .where(eq(athleteProfiles.id, id))
            .for("update")
            .limit(1)
        )
      );
      const lockedChallenger =
        lockedRows.find(([ap]) => ap?.id === input.challengerId)?.[0] || challengerProfile;
      const lockedOpponent =
        lockedRows.find(([ap]) => ap?.id === input.opponentId)?.[0] || opponentProfile;

      // 3. Exact Reversal of Original Match ELO Deltas (if old match had ELO applied)
      const oldArm = String(targetMatch.arm || armUpper).toUpperCase() as "LEFT" | "RIGHT";
      const oldLedgerRows = await tx
        .select()
        .from(eloLedger)
        .where(eq(eloLedger.matchId, targetMatch.id));

      const oldChallengerLedger = oldLedgerRows.find(
        (l: any) => l.athleteId === targetMatch.challengerId
      );
      const oldOpponentLedger = oldLedgerRows.find(
        (l: any) => l.athleteId === targetMatch.opponentId
      );

      const oldDeltaForChallenger =
        targetMatch.challengerId === input.challengerId
          ? (targetMatch.athleteAEloDelta ?? oldChallengerLedger?.eloDelta ?? 0)
          : (targetMatch.athleteBEloDelta ?? oldOpponentLedger?.eloDelta ?? 0);

      const oldDeltaForOpponent =
        targetMatch.opponentId === input.opponentId
          ? (targetMatch.athleteBEloDelta ?? oldOpponentLedger?.eloDelta ?? 0)
          : (targetMatch.athleteAEloDelta ?? oldChallengerLedger?.eloDelta ?? 0);

      const currentChallengerElo =
        oldArm === "LEFT" ? lockedChallenger.leftArmElo : lockedChallenger.rightArmElo;
      const currentOpponentElo =
        oldArm === "LEFT" ? lockedOpponent.leftArmElo : lockedOpponent.rightArmElo;

      const hadEloApplied =
        targetMatch.status === "VERIFIED" ||
        oldLedgerRows.length > 0 ||
        targetMatch.athleteAEloDelta !== null && targetMatch.athleteAEloDelta !== undefined;

      const restoredChallengerElo = hadEloApplied
        ? Math.max(1000, currentChallengerElo - Number(oldDeltaForChallenger || 0))
        : currentChallengerElo;
      const restoredOpponentElo = hadEloApplied
        ? Math.max(1000, currentOpponentElo - Number(oldDeltaForOpponent || 0))
        : currentOpponentElo;

      // Remove old match's active eloLedger rows so career ledger & stats never double-count
      if (oldLedgerRows.length > 0) {
        await tx.delete(eloLedger).where(eq(eloLedger.matchId, targetMatch.id));
      }

      // 4. Mark old match as OVERRIDDEN first so partial unique indexes on active bouts are satisfied
      await tx
        .update(matches)
        .set({
          status: "OVERRIDDEN",
          overriddenAt: now,
          overrideReason: reason,
          overriddenByUserId: refereeId,
          updatedAt: now,
        })
        .where(eq(matches.id, targetMatch.id));

      // 5. Calculate new ELO deltas from restored pre-bout ratings
      const allMatchesInTx = await tx.select().from(matches);
      const countVerifiedForAthlete = (athleteId: string) =>
        allMatchesInTx.filter(
          (m: any) =>
            m.id !== targetMatch.id &&
            String(m.arm || "").toUpperCase() === armUpper &&
            m.status === "VERIFIED" &&
            (m.challengerId === athleteId || m.opponentId === athleteId)
        ).length + 1;

      const getK = (matchesCount: number, elo: number) => {
        if (matchesCount < 10) return 64;
        if (elo >= 2200) return 16;
        return 32;
      };

      const ratingC = restoredChallengerElo;
      const ratingO = restoredOpponentElo;
      const kC = getK(countVerifiedForAthlete(input.challengerId), ratingC);
      const kO = getK(countVerifiedForAthlete(input.opponentId), ratingO);

      const expectedC = 1 / (1 + Math.pow(10, (ratingO - ratingC) / 400));
      const expectedO = 1 / (1 + Math.pow(10, (ratingC - ratingO) / 400));

      const isWinnerChallenger = input.winnerId === input.challengerId;
      const actualC = isWinnerChallenger ? 1 : 0;
      const actualO = isWinnerChallenger ? 0 : 1;

      const deltaC = Math.round(kC * (actualC - expectedC));
      const deltaO = Math.round(kO * (actualO - expectedO));

      const newRatingC = Math.max(1000, ratingC + deltaC);
      const newRatingO = Math.max(1000, ratingO + deltaO);

      // 6. Update both athletes' Official & Overall ELO on the matching arm
      const netDeltaC = newRatingC - currentChallengerElo;
      const netDeltaO = newRatingO - currentOpponentElo;
      const rawOvC =
        armUpper === "LEFT" ? lockedChallenger.overallLeftArmElo : lockedChallenger.overallRightArmElo;
      const rawOvO =
        armUpper === "LEFT" ? lockedOpponent.overallLeftArmElo : lockedOpponent.overallRightArmElo;
      const curOvC = typeof rawOvC === "number" && !(rawOvC === 1000 && currentChallengerElo !== 1000) ? rawOvC : currentChallengerElo;
      const curOvO = typeof rawOvO === "number" && !(rawOvO === 1000 && currentOpponentElo !== 1000) ? rawOvO : currentOpponentElo;
      const nextOvC = Math.max(1000, curOvC + netDeltaC);
      const nextOvO = Math.max(1000, curOvO + netDeltaO);

      if (armUpper === "LEFT") {
        await tx
          .update(athleteProfiles)
          .set({ leftArmElo: newRatingC, overallLeftArmElo: nextOvC, updatedAt: now })
          .where(eq(athleteProfiles.id, input.challengerId));
        await tx
          .update(athleteProfiles)
          .set({ leftArmElo: newRatingO, overallLeftArmElo: nextOvO, updatedAt: now })
          .where(eq(athleteProfiles.id, input.opponentId));
      } else {
        await tx
          .update(athleteProfiles)
          .set({ rightArmElo: newRatingC, overallRightArmElo: nextOvC, updatedAt: now })
          .where(eq(athleteProfiles.id, input.challengerId));
        await tx
          .update(athleteProfiles)
          .set({ rightArmElo: newRatingO, overallRightArmElo: nextOvO, updatedAt: now })
          .where(eq(athleteProfiles.id, input.opponentId));
      }

      const effectiveContext =
        (targetMatch.matchContext as any) || matchContext || "STANDALONE";
      const effectiveTournamentId =
        input.tournamentId ?? targetMatch.tournamentId ?? null;
      const effectiveDivisionKey =
        input.divisionKey ?? targetMatch.divisionKey ?? null;
      const effectiveRoundNumber =
        input.roundNumber ?? targetMatch.roundNumber ?? null;
      const effectiveTournamentBoutId =
        input.tournamentBoutId ?? targetMatch.tournamentBoutId ?? null;
      const effectiveTeamChallengeBoutId =
        input.teamChallengeBoutId ?? targetMatch.teamChallengeBoutId ?? null;

      // 7. Insert replacement match (status = VERIFIED, linked via overridesMatchId)
      const [newMatch] = await tx
        .insert(matches)
        .values({
          challengerId: input.challengerId,
          opponentId: input.opponentId,
          arm: armUpper,
          refereeId,
          winnerId: input.winnerId,
          scoreLine: input.scoreLine,
          status: "VERIFIED",
          evidenceUrl: input.evidenceUrl ?? targetMatch.evidenceUrl ?? null,
          idempotencyKey: effectiveIdempotencyKey || null,
          province: matchProvince ?? targetMatch.province ?? null,
          matchContext: effectiveContext,
          tournamentId: effectiveTournamentId,
          divisionKey: effectiveDivisionKey,
          roundNumber: effectiveRoundNumber,
          tournamentBoutId: effectiveTournamentBoutId,
          teamChallengeBoutId: effectiveTeamChallengeBoutId,
          pairFingerprint,
          athleteAEloBefore: ratingC,
          athleteAEloAfter: newRatingC,
          athleteAEloDelta: deltaC,
          athleteBEloBefore: ratingO,
          athleteBEloAfter: newRatingO,
          athleteBEloDelta: deltaO,
          overridesMatchId: targetMatch.id,
          overrideReason: reason,
          verifiedAt: now,
        })
        .returning();

      // 8. Link oldMatch.supersededByMatchId = newMatch.id
      await tx
        .update(matches)
        .set({
          supersededByMatchId: newMatch.id,
          updatedAt: now,
        })
        .where(eq(matches.id, targetMatch.id));

      // 9. Insert ELO Ledger entries for replacement match
      await tx.insert(eloLedger).values({
        matchId: newMatch.id,
        athleteId: input.challengerId,
        arm: armUpper,
        previousElo: ratingC,
        newElo: newRatingC,
        eloDelta: deltaC,
      });

      await tx.insert(eloLedger).values({
        matchId: newMatch.id,
        athleteId: input.opponentId,
        arm: armUpper,
        previousElo: ratingO,
        newElo: newRatingO,
        eloDelta: deltaO,
      });

      // 10. Sync Tournament Bracket Progression if linked to a tournament bout
      if (effectiveTournamentBoutId) {
        const [tm] = await tx
          .select()
          .from(tournamentMatches)
          .where(eq(tournamentMatches.id, effectiveTournamentBoutId))
          .limit(1);
        if (tm) {
          await tx
            .update(tournamentMatches)
            .set({
              winnerId: input.winnerId,
              scoreLine: input.scoreLine,
              status: "COMPLETED",
              updatedAt: now,
            })
            .where(eq(tournamentMatches.id, tm.id));
          linkedBracketIdToReconcile = tm.bracketId || null;
        }
      }

      // 10b. Sync Official Club War Bout & Team Score / W-L-D Record if linked to a teamChallengeBoutId
      if (effectiveTeamChallengeBoutId) {
        const [boutRow] = await tx
          .select()
          .from(teamChallengeBouts)
          .where(eq(teamChallengeBouts.id, effectiveTeamChallengeBoutId))
          .limit(1);

        if (boutRow) {
          const [challengeRow] = await tx
            .select()
            .from(teamChallenges)
            .where(eq(teamChallenges.id, boutRow.challengeId))
            .limit(1);

          const [parsedScoreA, parsedScoreB] = input.scoreLine
            .split("-")
            .map((n) => Number.parseInt(n, 10));
          const isInputOrderSameAsBout =
            input.challengerId === boutRow.challengerAthleteId;
          const boutScoreChallenger = isInputOrderSameAsBout
            ? parsedScoreA
            : parsedScoreB;
          const boutScoreOpponent = isInputOrderSameAsBout
            ? parsedScoreB
            : parsedScoreA;
          const newWinnerSide =
            input.winnerId === boutRow.challengerAthleteId
              ? "CHALLENGER"
              : "OPPONENT";

          await tx
            .update(teamChallengeBouts)
            .set({
              matchId: newMatch.id,
              winnerSide: newWinnerSide,
              winnerAthleteId: input.winnerId,
              scoreChallenger: boutScoreChallenger,
              scoreOpponent: boutScoreOpponent,
              status: "COMPLETED",
              updatedAt: now,
            })
            .where(eq(teamChallengeBouts.id, boutRow.id));

          if (challengeRow) {
            const allBouts = await tx
              .select()
              .from(teamChallengeBouts)
              .where(eq(teamChallengeBouts.challengeId, challengeRow.id));

            const activeBouts = allBouts.filter(
              (b: any) => b.status !== "DROPPED"
            );
            const newChallengerScore = activeBouts.filter(
              (b: any) =>
                b.status === "COMPLETED" && b.winnerSide === "CHALLENGER"
            ).length;
            const newOpponentScore = activeBouts.filter(
              (b: any) =>
                b.status === "COMPLETED" && b.winnerSide === "OPPONENT"
            ).length;

            const allCompleted =
              activeBouts.length > 0 &&
              activeBouts.every((b: any) => b.status === "COMPLETED");

            const newWinnerTeamId = allCompleted
              ? newChallengerScore > newOpponentScore
                ? challengeRow.challengerTeamId
                : newOpponentScore > newChallengerScore
                ? challengeRow.opponentTeamId
                : null
              : null;

            const oldWinnerTeamId = challengeRow.winnerTeamId ?? null;
            if (
              challengeRow.status === "COMPLETED" &&
              oldWinnerTeamId !== newWinnerTeamId
            ) {
              // Reverse old team W/L/D delta and apply new team W/L/D delta atomically
              await TeamChallengeService.applyTeamRecordDeltaInTx(
                tx,
                challengeRow.challengerTeamId,
                challengeRow.opponentTeamId,
                oldWinnerTeamId,
                -1
              );
              await TeamChallengeService.applyTeamRecordDeltaInTx(
                tx,
                challengeRow.challengerTeamId,
                challengeRow.opponentTeamId,
                newWinnerTeamId,
                1
              );
            }

            await tx
              .update(teamChallenges)
              .set({
                challengerScore: newChallengerScore,
                opponentScore: newOpponentScore,
                winnerTeamId:
                  challengeRow.status === "COMPLETED" || allCompleted
                    ? newWinnerTeamId
                    : challengeRow.winnerTeamId,
                status: allCompleted ? "COMPLETED" : challengeRow.status,
                updatedAt: now,
              })
              .where(eq(teamChallenges.id, challengeRow.id));
          }
        }
      }

      const previousWinnerName =
        targetMatch.winnerId === lockedChallenger.id
          ? lockedChallenger.displayName
          : targetMatch.winnerId === lockedOpponent.id
          ? lockedOpponent.displayName
          : "Previous Winner";
      const newWinnerName =
        input.winnerId === lockedChallenger.id
          ? lockedChallenger.displayName
          : lockedOpponent.displayName;
      const refereeName =
        refereeUser?.fullName || refereeUser?.username || "Certified Referee";

      auditPayloadToLog = {
        refereeId,
        refereeName,
        oldMatchId: targetMatch.id,
        newMatchId: newMatch.id,
        matchContext: effectiveContext,
        tournamentId: effectiveTournamentId,
        divisionKey: effectiveDivisionKey,
        roundNumber: effectiveRoundNumber,
        tournamentBoutId: effectiveTournamentBoutId,
        teamChallengeBoutId: effectiveTeamChallengeBoutId,
        arm: armUpper,
        athleteAId: lockedChallenger.id,
        athleteAName: lockedChallenger.displayName,
        athleteBId: lockedOpponent.id,
        athleteBName: lockedOpponent.displayName,
        previousScore: targetMatch.scoreLine,
        previousWinnerId: targetMatch.winnerId,
        previousWinnerName,
        newScore: input.scoreLine,
        newWinnerId: input.winnerId,
        newWinnerName,
        eloReversalDelta: {
          athleteA: -Number(oldDeltaForChallenger || 0),
          athleteB: -Number(oldDeltaForOpponent || 0),
        },
        newEloDelta: {
          athleteA: deltaC,
          athleteB: deltaO,
        },
        athleteAEloBefore: ratingC,
        athleteAEloAfter: newRatingC,
        athleteBEloBefore: ratingO,
        athleteBEloAfter: newRatingO,
        overrideReason: reason,
        overriddenAt: now.toISOString(),
      };
      newMatchEntityId = newMatch.id;

      await tx.insert(auditLogs).values({
        userId: refereeId,
        action: "MATCH_OVERRIDE",
        details: auditPayloadToLog,
      });

      RankingsService.clearCache();

      return newMatch;
    });

    // Reconcile tournament bracket progression if linked
    if (linkedBracketIdToReconcile) {
      try {
        await TournamentService.reconcileBracketMatches(linkedBracketIdToReconcile);
      } catch (err) {
        logger.warn(
          { err, bracketId: linkedBracketIdToReconcile },
          "Non-fatal warning reconciling bracket after match override"
        );
      }
    }

    // Append immutable SHA-256 hash-chained audit event
    if (auditPayloadToLog && newMatchEntityId) {
      await auditLedgerService.logEvent({
        actorId: refereeId,
        entityType: "MATCH",
        entityId: newMatchEntityId,
        action: "MATCH_OVERRIDE",
        payload: auditPayloadToLog,
      });
    }

    return overrideResult;
  }

  /**
   * Enrich raw match rows with athlete names, avatars, weight classes,
   * team/club affiliations, referee identity, ELO ledger deltas, and tournament/venue context.
   */
  static async enrichMatchRecords(rows: any[], targetAthleteId?: string) {
    if (!rows || rows.length === 0) return [];

    // CI-02: Collect exact referenced IDs so we never perform unbounded full-table scans
    const athleteIdSet = new Set<string>();
    const userIdSet = new Set<string>();
    const matchIdSet = new Set<string>();
    const overrideMatchIdSet = new Set<string>();
    const directTmIdSet = new Set<string>();
    const directBracketIdSet = new Set<string>();
    const directEventIdSet = new Set<string>();
    const tourneyFallbackAthleteIdSet = new Set<string>();

    if (targetAthleteId) athleteIdSet.add(targetAthleteId);

    for (const r of rows) {
      if (r.id) {
        matchIdSet.add(r.id);
        directTmIdSet.add(r.id);
      }
      if (r.challengerId) athleteIdSet.add(r.challengerId);
      if (r.opponentId) athleteIdSet.add(r.opponentId);
      if (r.refereeId) userIdSet.add(r.refereeId);
      if (r.overriddenByUserId) userIdSet.add(r.overriddenByUserId);
      if (r.overridesMatchId) overrideMatchIdSet.add(r.overridesMatchId);
      if (r.supersededByMatchId) overrideMatchIdSet.add(r.supersededByMatchId);
      if (r.tournamentBoutId) directTmIdSet.add(String(r.tournamentBoutId));
      if (r.bracketId) directBracketIdSet.add(String(r.bracketId));
      if (r.tournamentId) directEventIdSet.add(String(r.tournamentId));

      const contextUpper = String(r.matchContext ?? "").trim().toUpperCase();
      if (
        !r.tournamentBoutId &&
        (contextUpper === "TOURNAMENT" || Boolean(r.tournamentId) || r._recordSource === "TOURNAMENT_MATCHES")
      ) {
        if (r.challengerId) tourneyFallbackAthleteIdSet.add(r.challengerId);
        if (r.opponentId) tourneyFallbackAthleteIdSet.add(r.opponentId);
      }
    }

    const athleteIds = Array.from(athleteIdSet);
    const matchIds = Array.from(matchIdSet);
    const overrideMatchIds = Array.from(overrideMatchIdSet);
    const directTmIds = Array.from(directTmIdSet);
    const tourneyFallbackAthleteIds = Array.from(tourneyFallbackAthleteIdSet);

    // Phase 1: Scoped parallel lookups
    const [
      scopedProfiles,
      scopedTeamMembers,
      scopedLedgers,
      scopedOverrideMatches,
      directTournamentMatches,
      fallbackTournamentMatches,
    ] = await Promise.all([
      athleteIds.length > 0
        ? Promise.resolve(
            db
              .select()
              .from(athleteProfiles)
              .where(
                or(
                  inArray(athleteProfiles.id, athleteIds),
                  inArray(athleteProfiles.userId, athleteIds)
                )
              )
          ).catch(() => [] as any[])
        : Promise.resolve([] as any[]),
      athleteIds.length > 0
        ? Promise.resolve(
            db
              .select()
              .from(teamMembers)
              .where(inArray(teamMembers.athleteId, athleteIds))
          ).catch(() => [] as any[])
        : Promise.resolve([] as any[]),
      matchIds.length > 0
        ? Promise.resolve(
            db
              .select()
              .from(eloLedger)
              .where(inArray(eloLedger.matchId, matchIds))
          ).catch(() => [] as any[])
        : Promise.resolve([] as any[]),
      overrideMatchIds.length > 0
        ? Promise.resolve(
            db
              .select()
              .from(matches)
              .where(inArray(matches.id, overrideMatchIds))
          ).catch(() => [] as any[])
        : Promise.resolve([] as any[]),
      directTmIds.length > 0
        ? Promise.resolve(
            db
              .select()
              .from(tournamentMatches)
              .where(inArray(tournamentMatches.id, directTmIds))
          ).catch(() => [] as any[])
        : Promise.resolve([] as any[]),
      tourneyFallbackAthleteIds.length > 0
        ? Promise.resolve(
            db
              .select()
              .from(tournamentMatches)
              .where(
                or(
                  inArray(tournamentMatches.athleteAId, tourneyFallbackAthleteIds),
                  inArray(tournamentMatches.athleteBId, tourneyFallbackAthleteIds)
                )
              )
          ).catch(() => [] as any[])
        : Promise.resolve([] as any[]),
    ]);

    // Merge unique tournament matches
    const tmById = new Map<string, any>();
    for (const tm of [...directTournamentMatches, ...fallbackTournamentMatches]) {
      if (tm?.id) tmById.set(tm.id, tm);
    }
    const candidateTournamentMatches = Array.from(tmById.values());

    // Collect Phase 2 IDs
    const clubIdSet = new Set<string>();
    for (const p of scopedProfiles) {
      if (p?.clubId) clubIdSet.add(p.clubId);
      if (p?.id) athleteIdSet.add(p.id);
    }
    const teamIdSet = new Set<string>();
    for (const tm of scopedTeamMembers) {
      if (tm?.teamId) teamIdSet.add(tm.teamId);
    }
    const bracketIdSet = new Set<string>(directBracketIdSet);
    const tableIdSet = new Set<string>();
    for (const tm of candidateTournamentMatches) {
      if (tm?.bracketId) bracketIdSet.add(tm.bracketId);
      if (tm?.tableId) tableIdSet.add(tm.tableId);
    }
    for (const om of scopedOverrideMatches) {
      if (om?.overriddenByUserId) userIdSet.add(om.overriddenByUserId);
    }

    const clubIds = Array.from(clubIdSet);
    const teamIds = Array.from(teamIdSet);
    const bracketIds = Array.from(bracketIdSet);
    const tableIds = Array.from(tableIdSet);
    const userIds = Array.from(userIdSet);

    // Phase 2: Scoped parallel lookups for clubs, teams, brackets, tables, users
    const [scopedClubs, scopedTeams, scopedBrackets, scopedTables, scopedUsers] =
      await Promise.all([
        clubIds.length > 0
          ? Promise.resolve(
              db
                .select()
                .from(athleteClubs)
                .where(inArray(athleteClubs.id, clubIds))
            ).catch(() => [] as any[])
          : Promise.resolve([] as any[]),
        teamIds.length > 0
          ? Promise.resolve(
              db.select().from(teams).where(inArray(teams.id, teamIds))
            ).catch(() => [] as any[])
          : Promise.resolve([] as any[]),
        bracketIds.length > 0
          ? Promise.resolve(
              db.select().from(brackets).where(inArray(brackets.id, bracketIds))
            ).catch(() => [] as any[])
          : Promise.resolve([] as any[]),
        tableIds.length > 0
          ? Promise.resolve(
              db
                .select()
                .from(matchTables)
                .where(inArray(matchTables.id, tableIds))
            ).catch(() => [] as any[])
          : Promise.resolve([] as any[]),
        userIds.length > 0
          ? Promise.resolve(
              db.select().from(users).where(inArray(users.id, userIds))
            ).catch(() => [] as any[])
          : Promise.resolve([] as any[]),
      ]);

    // Phase 3: Scoped events lookup from direct tournamentId + resolved brackets
    const eventIdSet = new Set<string>(directEventIdSet);
    for (const b of scopedBrackets) {
      if (b?.eventId) eventIdSet.add(b.eventId);
    }
    const eventIds = Array.from(eventIdSet);
    const scopedEvents =
      eventIds.length > 0
        ? await Promise.resolve(
            db.select().from(events).where(inArray(events.id, eventIds))
          ).catch(() => [] as any[])
        : [];

    // O(1) lookup maps
    const profileById = new Map<string, any>();
    const profileByUserId = new Map<string, any>();
    for (const p of scopedProfiles) {
      if (p?.id) profileById.set(p.id, p);
      if (p?.userId) profileByUserId.set(p.userId, p);
    }
    const clubById = new Map<string, any>();
    for (const c of scopedClubs) {
      if (c?.id && !c.isDeleted) clubById.set(c.id, c);
    }
    const teamById = new Map<string, any>();
    for (const t of scopedTeams) {
      if (t?.id && !t.isDeleted) teamById.set(t.id, t);
    }
    const teamIdByAthleteId = new Map<string, string>();
    for (const tm of scopedTeamMembers) {
      if (tm?.athleteId && tm?.teamId && !teamIdByAthleteId.has(tm.athleteId)) {
        teamIdByAthleteId.set(tm.athleteId, tm.teamId);
      }
    }
    const userById = new Map<string, any>();
    for (const u of scopedUsers) {
      if (u?.id) userById.set(u.id, u);
    }
    const ledgerByKey = new Map<string, any>();
    for (const l of scopedLedgers) {
      if (l?.matchId && l?.athleteId) {
        ledgerByKey.set(`${l.matchId}:${l.athleteId}`, l);
      }
    }
    const bracketById = new Map<string, any>();
    for (const b of scopedBrackets) {
      if (b?.id) bracketById.set(b.id, b);
    }
    const eventById = new Map<string, any>();
    for (const e of scopedEvents) {
      if (e?.id) eventById.set(e.id, e);
    }
    const tableById = new Map<string, any>();
    for (const t of scopedTables) {
      if (t?.id) tableById.set(t.id, t);
    }
    const overrideMatchById = new Map<string, any>();
    for (const om of scopedOverrideMatches) {
      if (om?.id) overrideMatchById.set(om.id, om);
    }

    // Batch competitor verification & referee certification flags (fail-open for mocked tests)
    const competitorUserIds = Array.from(
      new Set(
        scopedProfiles
          .map((p: any) => p?.userId)
          .filter((id: any) => typeof id === "string" && id.length > 0)
      )
    ) as string[];
    const compUserMap = new Map<string, { role?: string | null; phoneStatus?: string | null }>();
    const compIdentityMap = new Map<string, string>();
    const compActiveRefSet = new Set<string>();
    const compGrantRolesMap = new Map<string, Set<string>>();

    if (competitorUserIds.length > 0) {
      try {
        const [cuRows, cvRows, ccRows, cgRows] = await Promise.all([
          Promise.resolve(
            db
              .select({
                id: users.id,
                role: users.role,
                phoneVerificationStatus: users.phoneVerificationStatus,
              })
              .from(users)
              .where(inArray(users.id, competitorUserIds))
          ).catch(() => [] as any[]),
          Promise.resolve(
            db
              .select({
                athleteId: athleteVerifications.athleteId,
                status: athleteVerifications.status,
              })
              .from(athleteVerifications)
              .where(inArray(athleteVerifications.athleteId, competitorUserIds))
          ).catch(() => [] as any[]),
          Promise.resolve(
            db
              .select({
                userId: refereeCertifications.userId,
                status: refereeCertifications.status,
                expiresAt: refereeCertifications.expiresAt,
              })
              .from(refereeCertifications)
              .where(inArray(refereeCertifications.userId, competitorUserIds))
          ).catch(() => [] as any[]),
          Promise.resolve(
            db
              .select({
                userId: userRoleGrants.userId,
                role: userRoleGrants.role,
                status: userRoleGrants.status,
              })
              .from(userRoleGrants)
              .where(inArray(userRoleGrants.userId, competitorUserIds))
          ).catch(() => [] as any[]),
        ]);
        for (const u of cuRows as any[]) {
          if (u?.id) compUserMap.set(u.id, { role: u.role, phoneStatus: u.phoneVerificationStatus });
        }
        for (const v of cvRows as any[]) {
          if (v?.athleteId && v?.status) compIdentityMap.set(v.athleteId, String(v.status).toUpperCase());
        }
        const now = new Date();
        for (const c of ccRows as any[]) {
          if (c?.userId && String(c.status || "").toUpperCase() === "ACTIVE" && (!c.expiresAt || new Date(c.expiresAt) > now)) {
            compActiveRefSet.add(c.userId);
          }
        }
        for (const g of cgRows as any[]) {
          if (g?.userId && String(g.status || "").toUpperCase() === "ACTIVE" && g.role) {
            const set = compGrantRolesMap.get(g.userId) ?? new Set<string>();
            set.add(String(g.role).toUpperCase());
            compGrantRolesMap.set(g.userId, set);
          }
        }
      } catch (_) {}
    }

    const resolveCompFlags = (profile: any) => {
      const uid = profile?.userId as string | undefined;
      if (!uid) {
        return { isVerified: false, isCertifiedReferee: false, isRefereeOnlyOfficial: false };
      }
      const uInfo = compUserMap.get(uid);
      const isVerified =
        String(uInfo?.phoneStatus || "").toUpperCase() === "VERIFIED" &&
        compIdentityMap.get(uid) === "VERIFIED";
      const roles = compGrantRolesMap.get(uid) ?? new Set<string>();
      const baseRole = String(uInfo?.role || "ATHLETE").toUpperCase();
      const isCertifiedReferee =
        compActiveRefSet.has(uid) || roles.has("REFEREE") || baseRole === "REFEREE";
      const isRefereeOnlyOfficial =
        isCertifiedReferee &&
        baseRole === "REFEREE" &&
        !roles.has("ATHLETE") &&
        !isVerified;
      return { isVerified, isCertifiedReferee, isRefereeOnlyOfficial };
    };

    const resolveAffiliation = (profile: any, fallbackAthleteId?: string): string | null => {
      const pid = profile?.id ?? fallbackAthleteId;
      if (pid) {
        const teamId = teamIdByAthleteId.get(pid);
        if (teamId) {
          const team = teamById.get(teamId);
          if (team?.name) return String(team.name);
        }
      }
      if (profile?.clubId) {
        const club = clubById.get(profile.clubId);
        if (club?.name) return String(club.name);
      }
      return null;
    };

    return rows.map((r: any) => {
      const challenger =
        (r.challengerId ? profileById.get(r.challengerId) ?? profileByUserId.get(r.challengerId) : null) ??
        null;
      const opponent =
        (r.opponentId ? profileById.get(r.opponentId) ?? profileByUserId.get(r.opponentId) : null) ??
        null;

      const challengerName =
        (r.challengerName && String(r.challengerName).trim().length > 0
          ? String(r.challengerName)
          : null) ??
        challenger?.displayName ??
        "Challenger";
      const opponentName =
        (r.opponentName && String(r.opponentName).trim().length > 0
          ? String(r.opponentName)
          : null) ??
        opponent?.displayName ??
        "Opponent";

      const challengerTeamName = resolveAffiliation(challenger, r.challengerId);
      const opponentTeamName = resolveAffiliation(opponent, r.opponentId);

      const refereeUser = r.refereeId ? userById.get(r.refereeId) ?? null : null;
      const refereeName =
        refereeUser?.fullName ||
        refereeUser?.username ||
        "Certified Official";
      const refereeRole = refereeUser?.role || "REFEREE";

      const semantics = evaluateMatchResultSemantics({
        scoreLine: r.scoreLine,
        winnerId: r.winnerId,
        challengerId: r.challengerId,
        opponentId: r.opponentId,
        status: r.status,
        winMethod: (r as any).winMethod ?? null,
        source: (r as any)._recordSource ?? "MATCHES",
      });
      const scoreA = semantics.parsedScoreA;
      const scoreB = semantics.parsedScoreB;

      const winnerName =
        r.winnerId === r.challengerId
          ? challengerName
          : r.winnerId === r.opponentId
          ? opponentName
          : null;

      const challengerLedger =
        r.id && r.challengerId ? ledgerByKey.get(`${r.id}:${r.challengerId}`) ?? null : null;
      const opponentLedger =
        r.id && r.opponentId ? ledgerByKey.get(`${r.id}:${r.opponentId}`) ?? null : null;
      const targetLedger =
        r.id && targetAthleteId ? ledgerByKey.get(`${r.id}:${targetAthleteId}`) ?? null : null;

      // CI-01B: Exact non-ambiguous tournament bout join (never matches standalone bouts or non-existent athlete1Id/athlete2Id)
      const matchedTournamentBout = resolveMatchedTournamentBout(
        r,
        tmById,
        candidateTournamentMatches,
        bracketById
      );
      const resolvedBracketId = matchedTournamentBout?.bracketId ?? r.bracketId ?? null;
      const bracket = resolvedBracketId ? bracketById.get(resolvedBracketId) ?? null : null;
      const resolvedEventId = r.tournamentId || bracket?.eventId || null;
      const event = resolvedEventId ? eventById.get(resolvedEventId) ?? null : null;
      const table = matchedTournamentBout?.tableId
        ? tableById.get(matchedTournamentBout.tableId) ?? null
        : null;

      const effectiveProvince =
        r.province ??
        event?.province ??
        challenger?.province ??
        opponent?.province ??
        null;
      const effectiveCity =
        event?.city ??
        challenger?.city ??
        opponent?.city ??
        effectiveProvince ??
        "Pakistan";
      const effectiveVenue =
        event?.venueName ??
        event?.venue ??
        (effectiveProvince
          ? `${effectiveProvince} Arena`
          : "Sanctioned Championship Arena");
      const weightClass =
        r.divisionKey ??
        bracket?.division ??
        challenger?.weightClass ??
        opponent?.weightClass ??
        "Open";

      const armUpper = String(r.arm ?? bracket?.arm ?? "RIGHT").toUpperCase();
      const challengerCurrentElo =
        armUpper === "LEFT"
          ? challenger?.leftArmElo ?? 1000
          : challenger?.rightArmElo ?? 1000;
      const opponentCurrentElo =
        armUpper === "LEFT"
          ? opponent?.leftArmElo ?? 1000
          : opponent?.rightArmElo ?? 1000;

      const overriddenMatch = r.overridesMatchId
        ? overrideMatchById.get(r.overridesMatchId) ?? null
        : null;
      const supersedingMatch = r.supersededByMatchId
        ? overrideMatchById.get(r.supersededByMatchId) ?? null
        : null;
      const effectiveOverriddenByUserId =
        r.overriddenByUserId ?? overriddenMatch?.overriddenByUserId ?? null;
      const overriddenByUser = effectiveOverriddenByUserId
        ? userById.get(effectiveOverriddenByUserId) ?? null
        : null;

      const { _recordSource, ...cleanRow } = r;

      const challengerFlags = resolveCompFlags(challenger);
      const opponentFlags = resolveCompFlags(opponent);

      return {
        ...cleanRow,
        challengerName,
        opponentName,
        athleteAId: r.challengerId,
        athleteBId: r.opponentId,
        athleteAName: challengerName,
        athleteBName: opponentName,
        challengerAvatar: challenger?.profilePhoto ?? null,
        opponentAvatar: opponent?.profilePhoto ?? null,
        athleteAAvatar: challenger?.profilePhoto ?? null,
        athleteBAvatar: opponent?.profilePhoto ?? null,
        challengerIsVerified: challengerFlags.isVerified,
        opponentIsVerified: opponentFlags.isVerified,
        challengerIsCertifiedReferee: challengerFlags.isCertifiedReferee,
        opponentIsCertifiedReferee: opponentFlags.isCertifiedReferee,
        challengerIsRefereeOnlyOfficial: challengerFlags.isRefereeOnlyOfficial,
        opponentIsRefereeOnlyOfficial: opponentFlags.isRefereeOnlyOfficial,
        athleteAIsVerified: challengerFlags.isVerified,
        athleteBIsVerified: opponentFlags.isVerified,
        athleteAIsCertifiedReferee: challengerFlags.isCertifiedReferee,
        athleteBIsCertifiedReferee: opponentFlags.isCertifiedReferee,
        athleteAIsRefereeOnlyOfficial: challengerFlags.isRefereeOnlyOfficial,
        athleteBIsRefereeOnlyOfficial: opponentFlags.isRefereeOnlyOfficial,
        challengerWeightClass: challenger?.weightClass ?? null,
        opponentWeightClass: opponent?.weightClass ?? null,
        athleteAWeightClass: challenger?.weightClass ?? null,
        athleteBWeightClass: opponent?.weightClass ?? null,
        challengerProvince: challenger?.province ?? null,
        opponentProvince: opponent?.province ?? null,
        challengerCity: challenger?.city ?? null,
        opponentCity: opponent?.city ?? null,
        challengerTeamName,
        opponentTeamName,
        athleteATeamName: challengerTeamName,
        athleteBTeamName: opponentTeamName,
        challengerElo:
          r.athleteAEloAfter ?? challengerLedger?.newElo ?? challengerCurrentElo,
        opponentElo:
          r.athleteBEloAfter ?? opponentLedger?.newElo ?? opponentCurrentElo,
        challengerEloDelta:
          r.athleteAEloDelta ?? challengerLedger?.eloDelta ?? null,
        challengerPreviousElo:
          r.athleteAEloBefore ?? challengerLedger?.previousElo ?? null,
        challengerNewElo:
          r.athleteAEloAfter ?? challengerLedger?.newElo ?? null,
        opponentEloDelta:
          r.athleteBEloDelta ?? opponentLedger?.eloDelta ?? null,
        opponentPreviousElo:
          r.athleteBEloBefore ?? opponentLedger?.previousElo ?? null,
        opponentNewElo:
          r.athleteBEloAfter ?? opponentLedger?.newElo ?? null,
        refereeName,
        refereeRole,
        scoreLine: semantics.rawScoreLine,
        scoreA,
        scoreB,
        parsedScoreA: semantics.parsedScoreA,
        parsedScoreB: semantics.parsedScoreB,
        resultMethod: semantics.resultMethod,
        scoreOrientationStatus: semantics.scoreOrientationStatus,
        scoreWinnerMismatch: semantics.scoreWinnerMismatch,
        scoreUnit: semantics.scoreUnit,
        pinDominanceAvailable: semantics.pinDominanceAvailable,
        lifecycleCategory: semantics.lifecycleCategory,
        winnerName,
        weightClass,
        division: weightClass,
        matchContext: r.matchContext ?? (event ? "TOURNAMENT" : "STANDALONE"),
        verificationTier: r.verificationTier ?? "OFFICIAL_SANCTIONED",
        isPeerUnverified:
          String(r.verificationTier ?? "OFFICIAL_SANCTIONED").toUpperCase() ===
          "PEER_UNVERIFIED",
        initiatedByUserId: r.initiatedByUserId ?? null,
        awaitingActionByUserId: r.awaitingActionByUserId ?? null,
        lastProposalByUserId: r.lastProposalByUserId ?? null,
        lastProposalNote: r.lastProposalNote ?? null,
        formatRounds: r.formatRounds ?? null,
        counterRound: r.counterRound ?? 0,
        maxCounterRounds: 3,
        expiresAt: r.expiresAt ?? null,
        peerConfirmedAt: r.peerConfirmedAt ?? null,
        tournamentId: r.tournamentId ?? event?.id ?? null,
        divisionKey: r.divisionKey ?? bracket?.division ?? null,
        roundNumber: r.roundNumber ?? matchedTournamentBout?.round ?? null,
        tournamentBoutId: r.tournamentBoutId ?? matchedTournamentBout?.id ?? null,
        teamChallengeBoutId: r.teamChallengeBoutId ?? null,
        pairFingerprint:
          r.pairFingerprint ??
          computePairFingerprint(r.challengerId, r.opponentId, armUpper),
        overridesMatchId: r.overridesMatchId ?? null,
        supersededByMatchId: r.supersededByMatchId ?? null,
        overrideReason:
          r.overrideReason ??
          overriddenMatch?.overrideReason ??
          supersedingMatch?.overrideReason ??
          null,
        overriddenAt:
          r.overriddenAt ?? overriddenMatch?.overriddenAt ?? null,
        overriddenByUserId: effectiveOverriddenByUserId,
        overriddenByRefereeName:
          overriddenByUser?.fullName ??
          overriddenByUser?.username ??
          (r.overridesMatchId || r.status === "OVERRIDDEN" ? refereeName : null),
        previousScore: overriddenMatch?.scoreLine ?? null,
        replacedByScore: supersedingMatch?.scoreLine ?? null,
        isEventMatch: Boolean(event),
        eventId: event?.id ?? null,
        eventName: event?.name ?? null,
        tournamentName: event?.name ?? null,
        bracketId: bracket?.id ?? null,
        bracketDivision: bracket?.division ?? null,
        round: r.roundNumber ?? matchedTournamentBout?.round ?? null,
        tableName: table?.name ?? null,
        venueName: effectiveVenue,
        city: effectiveCity,
        province: r.province ?? effectiveProvince,
        ...(targetLedger
          ? {
              eloDelta: targetLedger.eloDelta,
              previousElo: targetLedger.previousElo,
              newElo: targetLedger.newElo,
            }
          : {}),
      };
    });
  }

  /**
   * Fetch match by ID
   */
  static async getMatchById(matchId: string) {
    let [match] = await db
      .select()
      .from(matches)
      .where(eq(matches.id, matchId))
      .limit(1);

    if (!match) {
      try {
        const [tm] = await db
          .select()
          .from(tournamentMatches)
          .where(eq(tournamentMatches.id, matchId))
          .limit(1);
        if (tm && tm.athleteAId && tm.athleteBId) {
          let arm = "RIGHT";
          let eventId: string | null = null;
          let divisionKey: string | null = null;
          if (tm.bracketId) {
            const [b] = await db
              .select()
              .from(brackets)
              .where(eq(brackets.id, tm.bracketId))
              .limit(1);
            if (b?.arm) arm = String(b.arm).toUpperCase();
            if (b?.eventId) eventId = b.eventId;
            if (b?.division) divisionKey = b.division;
          }
          match = {
            id: tm.id,
            challengerId: tm.athleteAId,
            opponentId: tm.athleteBId,
            arm,
            refereeId: tm.refereeId,
            winnerId: tm.winnerId,
            scoreLine: tm.scoreLine ?? null,
            status:
              tm.status === "COMPLETED" || tm.status === "VERIFIED"
                ? "VERIFIED"
                : tm.status,
            evidenceUrl: null,
            province: tm.province ?? null,
            matchContext: "TOURNAMENT",
            tournamentId: eventId,
            divisionKey,
            roundNumber: tm.round ?? null,
            tournamentBoutId: tm.id,
            bracketId: tm.bracketId ?? null,
            _recordSource: "TOURNAMENT_MATCHES",
            createdAt: tm.createdAt,
            verifiedAt: tm.updatedAt || tm.createdAt,
          } as any;
        }
      } catch {}
    }

    if (!match) {
      throw new NotFoundError("Match not found");
    }

    const { idempotencyKey, ...publicMatch } = match as any;
    const [enriched] = await MatchService.enrichMatchRecords([publicMatch]);
    return enriched ?? publicMatch;
  }

  /**
   * Verify match and calculate/apply ELO ratings inside an ACID transaction with pessimistic sorting locks
   */
  static async verifyMatch(matchId: string, reviewerId: string) {
    await RefereeCertificationService.assertActiveCertification(reviewerId);

    // Look up the reviewer's real role from the database — not from a JWT
    // claim alone (a stale or forged token shouldn't be implicitly trusted;
    // same defense-in-depth reasoning as Step C's submission check).
    const [reviewerUser] = await db.select().from(users).where(eq(users.id, reviewerId)).limit(1);
    if (!reviewerUser) {
      throw new NotFoundError("Reviewer user not found");
    }

    try {
      return await db.transaction(async (tx) => {
        // 1. Fetch match for update — SELECT ... FOR UPDATE genuinely locks
        // the row for the duration of this transaction.
        const [match] = await tx
          .select()
          .from(matches)
          .where(eq(matches.id, matchId))
          .for("update")
          .limit(1);

        if (!match) {
          throw new NotFoundError("Match not found");
        }

        const AUTHORIZED_VERIFIER_ROLES = [
          UserRole.REFEREE,
          UserRole.PROVINCIAL_DIRECTOR,
          UserRole.NATIONAL_DIRECTOR,
          UserRole.SYSTEM_ADMIN,
        ];
        if (!AUTHORIZED_VERIFIER_ROLES.includes(reviewerUser.role as UserRole)) {
          throw new ForbiddenError("Only referees, directors, or system administrators may verify match outcomes.");
        }

        if (reviewerUser.role === UserRole.REFEREE && match.refereeId !== reviewerId) {
          throw new ForbiddenError(
            "Only the referee assigned to this match may verify it. Directors or system administrators may override."
          );
        }

        if (String(match.verificationTier || "OFFICIAL_SANCTIONED").toUpperCase() === "PEER_UNVERIFIED") {
          throw new BadRequestError("Peer-confirmed unrefereed matches cannot be promoted to Official Verified ELO.");
        }
        if (match.status === "VERIFIED") {
          throw new ConflictError("Match has already been verified.");
        }
        if (match.status === "OVERRIDDEN") {
          throw new ConflictError("Cannot verify an overridden match.");
        }
        if (match.status === "VOID" || match.status === "VOIDED") {
          throw new ConflictError("Cannot verify a voided match.");
        }

        // 2. Perform pessimistic locking of athlete rows in alphabetical ID order
        const sortedAthleteIds = [match.challengerId, match.opponentId].sort();
        const athleteLockPromises = sortedAthleteIds.map((id) =>
          tx
            .select()
            .from(athleteProfiles)
            .where(eq(athleteProfiles.id, id))
            .for("update")
            .limit(1)
        );
        const lockedAthletes = await Promise.all(athleteLockPromises);

        const challenger = lockedAthletes.find(([ap]) => ap.id === match.challengerId)?.[0];
        const opponent = lockedAthletes.find(([ap]) => ap.id === match.opponentId)?.[0];

        if (!challenger || !opponent) {
          throw new NotFoundError("Competitor profile not found");
        }

        if (reviewerUser.role === UserRole.PROVINCIAL_DIRECTOR) {
          const actorJurisdiction =
            ((reviewerUser as any).province as string | null | undefined) ??
            ((reviewerUser as any).regionalCoverage as string | null | undefined) ??
            null;
          const matchProvince = challenger.province ?? opponent.province ?? match.province ?? null;
          if (!actorJurisdiction || !matchProvince || actorJurisdiction.trim().toLowerCase() !== matchProvince.trim().toLowerCase()) {
            throw new ForbiddenError(
              `Provincial directors can only verify matches within their assigned province (${actorJurisdiction || "unassigned"}).`
            );
          }
        }

        // 3. Update match status to VERIFIED
        const now = new Date();
        let [updatedMatch] = await tx
          .update(matches)
          .set({
            status: "VERIFIED",
            verifiedAt: now,
            updatedAt: now,
          })
          .where(eq(matches.id, matchId))
          .returning();

        // 4. Calculate ELO updates
        const arm = match.arm.toUpperCase() as "LEFT" | "RIGHT";
        const isWinnerChallenger = match.winnerId === match.challengerId;

        const ratingC = arm === "LEFT" ? challenger.leftArmElo : challenger.rightArmElo;
        const ratingO = arm === "LEFT" ? opponent.leftArmElo : opponent.rightArmElo;

        // Count previous verified matches for each competitor to compute K-factor
        const challengerMatches = await tx
          .select()
          .from(matches)
          .where(
            and(
              eq(matches.arm, arm),
              eq(matches.status, "VERIFIED"),
              or(
                eq(matches.challengerId, match.challengerId),
                eq(matches.opponentId, match.challengerId)
              )
            )
          );
        
        const opponentMatches = await tx
          .select()
          .from(matches)
          .where(
            and(
              eq(matches.arm, arm),
              eq(matches.status, "VERIFIED"),
              or(
                eq(matches.challengerId, match.opponentId),
                eq(matches.opponentId, match.opponentId)
              )
            )
          );

        const matchesCountC = challengerMatches.length;
        const matchesCountO = opponentMatches.length;

        const getK = (matchesCount: number, elo: number) => {
          if (matchesCount < 10) return 64;
          if (elo >= 2200) return 16;
          return 32;
        };

        const kC = getK(matchesCountC, ratingC);
        const kO = getK(matchesCountO, ratingO);

        // Expected scores
        const expectedC = 1 / (1 + Math.pow(10, (ratingO - ratingC) / 400));
        const expectedO = 1 / (1 + Math.pow(10, (ratingC - ratingO) / 400));

        const actualC = isWinnerChallenger ? 1 : 0;
        const actualO = isWinnerChallenger ? 0 : 1;

        // Rating deltas
        const deltaC = Math.round(kC * (actualC - expectedC));
        const deltaO = Math.round(kO * (actualO - expectedO));

        const newRatingC = Math.max(1000, ratingC + deltaC);
        const newRatingO = Math.max(1000, ratingO + deltaO);

        // Snapshot exact ELO before/after/delta columns onto the match row for reversal integrity
        const [snapshotUpdatedMatch] = await tx
          .update(matches)
          .set({
            athleteAEloBefore: ratingC,
            athleteAEloAfter: newRatingC,
            athleteAEloDelta: deltaC,
            athleteBEloBefore: ratingO,
            athleteBEloAfter: newRatingO,
            athleteBEloDelta: deltaO,
          })
          .where(eq(matches.id, matchId))
          .returning();
        if (snapshotUpdatedMatch) {
          updatedMatch = snapshotUpdatedMatch;
        }

        // 5. Update athletes (Official sanctioned matches advance BOTH Official and Overall ELO)
        const rawOvC = arm === "LEFT" ? challenger.overallLeftArmElo : challenger.overallRightArmElo;
        const rawOvO = arm === "LEFT" ? opponent.overallLeftArmElo : opponent.overallRightArmElo;
        const curOvC = typeof rawOvC === "number" && !(rawOvC === 1000 && ratingC !== 1000) ? rawOvC : ratingC;
        const curOvO = typeof rawOvO === "number" && !(rawOvO === 1000 && ratingO !== 1000) ? rawOvO : ratingO;
        const newOverallC = Math.max(1000, curOvC + deltaC);
        const newOverallO = Math.max(1000, curOvO + deltaO);

        if (arm === "LEFT") {
          await tx
            .update(athleteProfiles)
            .set({
              leftArmElo: newRatingC,
              overallLeftArmElo: newOverallC,
              updatedAt: now,
            })
            .where(eq(athleteProfiles.id, match.challengerId));

          await tx
            .update(athleteProfiles)
            .set({
              leftArmElo: newRatingO,
              overallLeftArmElo: newOverallO,
              updatedAt: now,
            })
            .where(eq(athleteProfiles.id, match.opponentId));
        } else {
          await tx
            .update(athleteProfiles)
            .set({
              rightArmElo: newRatingC,
              overallRightArmElo: newOverallC,
              updatedAt: now,
            })
            .where(eq(athleteProfiles.id, match.challengerId));

          await tx
            .update(athleteProfiles)
            .set({
              rightArmElo: newRatingO,
              overallRightArmElo: newOverallO,
              updatedAt: now,
            })
            .where(eq(athleteProfiles.id, match.opponentId));
        }

        // 6. Record inside the ELO Ledger
        await tx.insert(eloLedger).values({
          matchId,
          athleteId: match.challengerId,
          arm,
          previousElo: ratingC,
          newElo: newRatingC,
          eloDelta: deltaC,
        });

        await tx.insert(eloLedger).values({
          matchId,
          athleteId: match.opponentId,
          arm,
          previousElo: ratingO,
          newElo: newRatingO,
          eloDelta: deltaO,
        });

        // 7. Write audit log
        await tx.insert(auditLogs).values({
          userId: reviewerId,
          action: "MATCH_VERIFIED",
          details: { matchId, deltaC, deltaO, newRatingC, newRatingO },
        });

        RankingsService.clearCache();

        // 8. Dispatch Match Verified & ELO Rating Notifications to both Winner and Loser
        try {
          const winnerProfile = isWinnerChallenger ? challenger : opponent;
          const loserProfile = isWinnerChallenger ? opponent : challenger;
          const deltaWinner = isWinnerChallenger ? deltaC : deltaO;
          const deltaLoser = isWinnerChallenger ? deltaO : deltaC;
          const newRatingWinner = isWinnerChallenger ? newRatingC : newRatingO;
          const newRatingLoser = isWinnerChallenger ? newRatingO : newRatingC;

          const notificationSemantics = evaluateMatchResultSemantics({
            scoreLine: match.scoreLine,
            winnerId: match.winnerId,
            challengerId: match.challengerId,
            opponentId: match.opponentId,
            status: "VERIFIED",
            source: "MATCHES",
          });
          const notificationScoreLabel = formatMatchScoreForNotification(notificationSemantics);

          const winnerTitle = "Victory Confirmed: Match Verified";
          const winnerContent = `Official result: You defeated ${loserProfile.displayName} (${notificationScoreLabel}). Rating update: +${Math.abs(deltaWinner)} ELO (New Rating: ${newRatingWinner}).`;

          const loserTitle = "Match Concluded: Result Verified";
          const loserContent = `Official result against ${winnerProfile.displayName} (${notificationScoreLabel}). Rating update: ${deltaLoser} ELO (New Rating: ${newRatingLoser}).`;

          if (winnerProfile?.userId) {
            await tx.insert(notifications).values({
              userId: winnerProfile.userId,
              title: winnerTitle,
              content: winnerContent,
              priority: "HIGH",
              category: "MATCH",
              status: "UNREAD",
              metadata: {
                matchId,
                outcome: "WIN",
                arm,
                scoreLine: match.scoreLine,
                opponentId: loserProfile.id,
                opponentName: loserProfile.displayName,
                eloDelta: deltaWinner,
                newElo: newRatingWinner,
              },
              deliveryReceipts: { in_app: "DELIVERED" },
              retryCount: 0,
              maxRetries: 3,
            });
          }

          if (loserProfile?.userId) {
            await tx.insert(notifications).values({
              userId: loserProfile.userId,
              title: loserTitle,
              content: loserContent,
              priority: "HIGH",
              category: "MATCH",
              status: "UNREAD",
              metadata: {
                matchId,
                outcome: "LOSS",
                arm,
                scoreLine: match.scoreLine,
                opponentId: winnerProfile.id,
                opponentName: winnerProfile.displayName,
                eloDelta: deltaLoser,
                newElo: newRatingLoser,
              },
              deliveryReceipts: { in_app: "DELIVERED" },
              retryCount: 0,
              maxRetries: 3,
            });
          }
        } catch (notifyErr) {
          logger.warn({ err: notifyErr, matchId }, "Non-fatal error dispatching match verification notifications");
        }

        logger.info({ matchId }, "Match verified and ratings adjusted successfully inside transaction");

        return {
          match: updatedMatch,
          changes: {
            challenger: { previousElo: ratingC, newElo: newRatingC, eloDelta: deltaC },
            opponent: { previousElo: ratingO, newElo: newRatingO, eloDelta: deltaO },
          }
        };
      });
    } catch (err: any) {
      const dbErr = rootDbError(err);
      if (dbErr?.code === "23505" || /unique constraint/i.test(String(dbErr?.message || ""))) {
        throw new ConflictError("Match has already been verified.");
      }
      throw err;
    }
  }

  /**
   * Dispute an ingested match, flagging it for federation arbitration
   */
  static async disputeMatch(matchId: string, actorId: string, reason: string) {
    const [match] = await db
      .select()
      .from(matches)
      .where(eq(matches.id, matchId))
      .limit(1);

    if (!match) {
      throw new NotFoundError("Match not found");
    }

    if (match.status === "DISPUTED") {
      throw new ConflictError("Match is already in dispute.");
    }
    if (match.status === "VOID") {
      throw new ConflictError("Voided matches cannot be disputed.");
    }

    const [actorUser] = await db.select().from(users).where(eq(users.id, actorId)).limit(1);
    if (!actorUser) {
      throw new NotFoundError("Actor user not found");
    }

    const OVERRIDE_ROLES = [UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN];
    const isOverrideRole = OVERRIDE_ROLES.includes(actorUser.role as UserRole);
    const isAssignedReferee = match.refereeId === actorId;

    let isParticipant = false;
    if (!isOverrideRole && !isAssignedReferee) {
      const [actorProfile] = await db
        .select()
        .from(athleteProfiles)
        .where(eq(athleteProfiles.userId, actorId))
        .limit(1);
      isParticipant = !!actorProfile && (actorProfile.id === match.challengerId || actorProfile.id === match.opponentId);
    }

    if (!isOverrideRole && !isAssignedReferee && !isParticipant) {
      throw new ForbiddenError(
        "Only a match participant, the assigned referee, or a director/administrator may dispute this match."
      );
    }

    if (isOverrideRole && actorUser.role === UserRole.PROVINCIAL_DIRECTOR) {
      const actorJurisdiction =
        ((actorUser as any).province as string | null | undefined) ??
        ((actorUser as any).regionalCoverage as string | null | undefined) ??
        null;
      const [challenger] = await db
        .select({ province: athleteProfiles.province })
        .from(athleteProfiles)
        .where(eq(athleteProfiles.id, match.challengerId))
        .limit(1);
      const matchProvince = challenger?.province ?? match.province ?? null;
      if (!actorJurisdiction || !matchProvince || actorJurisdiction.trim().toLowerCase() !== matchProvince.trim().toLowerCase()) {
        throw new ForbiddenError(
          `Provincial directors can only dispute matches within their assigned province (${actorJurisdiction || "unassigned"}).`
        );
      }
    }

    const [updatedMatch] = await db
      .update(matches)
      .set({ status: "DISPUTED", updatedAt: new Date() })
      .where(eq(matches.id, matchId))
      .returning();

    await db.insert(auditLogs).values({
      userId: actorId,
      action: "MATCH_DISPUTED",
      details: { matchId, reason, previousStatus: match.status },
    });

    logger.warn({ matchId, actorId }, `Match has been marked as DISPUTED: ${reason}`);

    return updatedMatch;
  }

  /**
   * Void a verified match, rolling back ratings and replaying subsequent updates chronologically (historical series reconstruction)
   */
  static async voidMatch(matchId: string, actorId: string, reason: string) {
    return await db.transaction(async (tx) => {
      // 1. Fetch match for rollback — real row lock, same reasoning as
      // verifyMatch (Step B): a concurrent void/verify/correct on the same
      // match must not interleave with this ELO-reversal transaction.
      const [match] = await tx
        .select()
        .from(matches)
        .where(eq(matches.id, matchId))
        .for("update")
        .limit(1);

      if (!match) {
        throw new NotFoundError("Match not found");
      }

      if (match.status === "VOID") {
        throw new ConflictError("Match is already voided.");
      }

      const [actorUser] = await tx.select().from(users).where(eq(users.id, actorId)).limit(1);
      if (!actorUser) {
        throw new NotFoundError("Actor user not found");
      }

      const VOID_ROLES = [UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN];
      if (!VOID_ROLES.includes(actorUser.role as UserRole)) {
        throw new ForbiddenError("Only provincial directors, national directors, or system administrators may void matches.");
      }

      if (actorUser.role === UserRole.PROVINCIAL_DIRECTOR) {
        const actorJurisdiction =
          ((actorUser as any).province as string | null | undefined) ??
          ((actorUser as any).regionalCoverage as string | null | undefined) ??
          null;
        const [challenger] = await tx
          .select({ province: athleteProfiles.province })
          .from(athleteProfiles)
          .where(eq(athleteProfiles.id, match.challengerId))
          .limit(1);
        const matchProvince = challenger?.province ?? match.province ?? null;
        if (!actorJurisdiction || !matchProvince || actorJurisdiction.trim().toLowerCase() !== matchProvince.trim().toLowerCase()) {
          throw new ForbiddenError(
            `Provincial directors can only void matches within their assigned province (${actorJurisdiction || "unassigned"}).`
          );
        }
      }

      const existingMatchLedger = await tx
        .select()
        .from(eloLedger)
        .where(eq(eloLedger.matchId, matchId));
      const wasVerified = match.status === "VERIFIED" || existingMatchLedger.length > 0;

      // 2. Transition status to VOID
      const [voidedMatch] = await tx
        .update(matches)
        .set({ status: "VOID", updatedAt: new Date() })
        .where(eq(matches.id, matchId))
        .returning();

      // Write audit trail
      await tx.insert(auditLogs).values({
        userId: actorId,
        action: "MATCH_VOIDED",
        details: { matchId, reason },
      });

      if (wasVerified) {
        logger.info({ matchId }, "Initiating chronological ELO recalculation series repair");

        const arm = match.arm.toUpperCase() as "LEFT" | "RIGHT";

        // Gather all verified subsequent matches for these competitors chronologically
        const allVerifiedMatches = await tx
          .select()
          .from(matches)
          .where(
            and(
              eq(matches.arm, arm),
              eq(matches.status, "VERIFIED"),
              or(
                eq(matches.challengerId, match.challengerId),
                eq(matches.opponentId, match.challengerId),
                eq(matches.challengerId, match.opponentId),
                eq(matches.opponentId, match.opponentId)
              )
            )
          )
          .orderBy(asc(matches.createdAt));

        const voidedTimestamp = (match.verifiedAt ?? match.createdAt)?.getTime?.() ?? 0;
        const subsequentMatches = allVerifiedMatches.filter((sm) => {
          if (sm.id === matchId) return false;
          const smTime = (sm.verifiedAt ?? sm.createdAt)?.getTime?.() ?? 0;
          return smTime >= voidedTimestamp;
        });

        // Reverse subsequent matches' ledger entries in reverse chronological order first
        for (let i = subsequentMatches.length - 1; i >= 0; i--) {
          const sm = subsequentMatches[i];
          const smEntries = await tx.select().from(eloLedger).where(eq(eloLedger.matchId, sm.id));
          for (const entry of smEntries) {
            const [athlete] = await tx
              .select()
              .from(athleteProfiles)
              .where(eq(athleteProfiles.id, entry.athleteId))
              .for("update")
              .limit(1);
            if (athlete) {
              const restoredElo = entry.previousElo ?? Math.max(1000, (arm === "LEFT" ? athlete.leftArmElo : athlete.rightArmElo) - entry.eloDelta);
              if (arm === "LEFT") {
                await tx.update(athleteProfiles).set({ leftArmElo: Math.max(1000, restoredElo) }).where(eq(athleteProfiles.id, entry.athleteId));
              } else {
                await tx.update(athleteProfiles).set({ rightArmElo: Math.max(1000, restoredElo) }).where(eq(athleteProfiles.id, entry.athleteId));
              }
            }
          }
          await tx.delete(eloLedger).where(eq(eloLedger.matchId, sm.id));
        }

        // Query and reverse the ledger entries associated with the voided match itself
        const ledgerEntries = await tx
          .select()
          .from(eloLedger)
          .where(eq(eloLedger.matchId, matchId));

        for (const entry of ledgerEntries) {
          const [athlete] = await tx
            .select()
            .from(athleteProfiles)
            .where(eq(athleteProfiles.id, entry.athleteId))
            .for("update")
            .limit(1);

          if (athlete) {
            const restoredElo = entry.previousElo ?? Math.max(1000, (arm === "LEFT" ? athlete.leftArmElo : athlete.rightArmElo) - entry.eloDelta);
            if (arm === "LEFT") {
              await tx
                .update(athleteProfiles)
                .set({ leftArmElo: Math.max(1000, restoredElo) })
                .where(eq(athleteProfiles.id, entry.athleteId));
            } else {
              await tx
                .update(athleteProfiles)
                .set({ rightArmElo: Math.max(1000, restoredElo) })
                .where(eq(athleteProfiles.id, entry.athleteId));
            }
          }
        }

        // Delete the rolled back ledger entries for the voided match
        await tx.delete(eloLedger).where(eq(eloLedger.matchId, matchId));

        // Re-calculate and replay the subsequent matches in chronological sequence
        if (subsequentMatches.length > 0) {
          const getK = (matchesCount: number, elo: number) => {
            if (matchesCount < 10) return 64;
            if (elo >= 2200) return 16;
            return 32;
          };

          for (const sm of subsequentMatches) {
            const [smChallenger] = await tx.select().from(athleteProfiles).where(eq(athleteProfiles.id, sm.challengerId)).limit(1);
            const [smOpponent] = await tx.select().from(athleteProfiles).where(eq(athleteProfiles.id, sm.opponentId)).limit(1);
            if (!smChallenger || !smOpponent) continue;

            const ratingC = arm === "LEFT" ? smChallenger.leftArmElo : smChallenger.rightArmElo;
            const ratingO = arm === "LEFT" ? smOpponent.leftArmElo : smOpponent.rightArmElo;

            const smTime = (sm.verifiedAt ?? sm.createdAt)?.getTime?.() ?? 0;
            const priorCountC = allVerifiedMatches.filter(
              (m) =>
                m.id !== matchId &&
                m.id !== sm.id &&
                (m.challengerId === sm.challengerId || m.opponentId === sm.challengerId) &&
                ((m.verifiedAt ?? m.createdAt)?.getTime?.() ?? 0) <= smTime
            ).length + 1;
            const priorCountO = allVerifiedMatches.filter(
              (m) =>
                m.id !== matchId &&
                m.id !== sm.id &&
                (m.challengerId === sm.opponentId || m.opponentId === sm.opponentId) &&
                ((m.verifiedAt ?? m.createdAt)?.getTime?.() ?? 0) <= smTime
            ).length + 1;

            const kC = getK(priorCountC, ratingC);
            const kO = getK(priorCountO, ratingO);

            const expectedC = 1 / (1 + Math.pow(10, (ratingO - ratingC) / 400));
            const expectedO = 1 / (1 + Math.pow(10, (ratingC - ratingO) / 400));

            const isWinnerChallenger = sm.winnerId === sm.challengerId;
            const actualC = isWinnerChallenger ? 1 : 0;
            const actualO = isWinnerChallenger ? 0 : 1;

            const deltaC = Math.round(kC * (actualC - expectedC));
            const deltaO = Math.round(kO * (actualO - expectedO));

            const newRatingC = Math.max(1000, ratingC + deltaC);
            const newRatingO = Math.max(1000, ratingO + deltaO);

            if (arm === "LEFT") {
              await tx.update(athleteProfiles).set({ leftArmElo: newRatingC, updatedAt: new Date() }).where(eq(athleteProfiles.id, sm.challengerId));
              await tx.update(athleteProfiles).set({ leftArmElo: newRatingO, updatedAt: new Date() }).where(eq(athleteProfiles.id, sm.opponentId));
            } else {
              await tx.update(athleteProfiles).set({ rightArmElo: newRatingC, updatedAt: new Date() }).where(eq(athleteProfiles.id, sm.challengerId));
              await tx.update(athleteProfiles).set({ rightArmElo: newRatingO, updatedAt: new Date() }).where(eq(athleteProfiles.id, sm.opponentId));
            }

            await tx.insert(eloLedger).values({
              matchId: sm.id,
              athleteId: sm.challengerId,
              arm,
              previousElo: ratingC,
              newElo: newRatingC,
              eloDelta: deltaC,
            });
            await tx.insert(eloLedger).values({
              matchId: sm.id,
              athleteId: sm.opponentId,
              arm,
              previousElo: ratingO,
              newElo: newRatingO,
              eloDelta: deltaO,
            });
          }

          logger.info({ matchIds: subsequentMatches.map((sm) => sm.id) }, "Historical series voided and replayed successfully");
        }
      }

      return voidedMatch;
    });
  }

  /**
   * Fetch recent verified/completed matches with pagination
   */
  static async getRecentMatches(options: { limit: number; offset: number }) {
    const { limit, offset } = options;
    const challenger = alias(athleteProfiles, "challenger");
    const opponent = alias(athleteProfiles, "opponent");

    const rows = await db
      .select({
        id: matches.id,
        challengerId: matches.challengerId,
        opponentId: matches.opponentId,
        challengerName: challenger.displayName,
        opponentName: opponent.displayName,
        arm: matches.arm,
        refereeId: matches.refereeId,
        winnerId: matches.winnerId,
        scoreLine: matches.scoreLine,
        status: matches.status,
        verificationTier: matches.verificationTier,
        initiatedByUserId: matches.initiatedByUserId,
        awaitingActionByUserId: matches.awaitingActionByUserId,
        lastProposalByUserId: matches.lastProposalByUserId,
        lastProposalNote: matches.lastProposalNote,
        formatRounds: matches.formatRounds,
        counterRound: matches.counterRound,
        expiresAt: matches.expiresAt,
        peerConfirmedAt: matches.peerConfirmedAt,
        evidenceUrl: matches.evidenceUrl,
        province: matches.province,
        matchContext: matches.matchContext,
        tournamentId: matches.tournamentId,
        divisionKey: matches.divisionKey,
        roundNumber: matches.roundNumber,
        tournamentBoutId: matches.tournamentBoutId,
        teamChallengeBoutId: matches.teamChallengeBoutId,
        pairFingerprint: matches.pairFingerprint,
        athleteAEloBefore: matches.athleteAEloBefore,
        athleteAEloAfter: matches.athleteAEloAfter,
        athleteAEloDelta: matches.athleteAEloDelta,
        athleteBEloBefore: matches.athleteBEloBefore,
        athleteBEloAfter: matches.athleteBEloAfter,
        athleteBEloDelta: matches.athleteBEloDelta,
        overridesMatchId: matches.overridesMatchId,
        supersededByMatchId: matches.supersededByMatchId,
        overrideReason: matches.overrideReason,
        overriddenAt: matches.overriddenAt,
        overriddenByUserId: matches.overriddenByUserId,
        createdAt: matches.createdAt,
        verifiedAt: matches.verifiedAt,
      })
      .from(matches)
      .leftJoin(challenger, eq(matches.challengerId, challenger.id))
      .leftJoin(opponent, eq(matches.opponentId, opponent.id))
      .where(inArray(matches.status, ["VERIFIED", "CONFIRMED_PEER"]))
      .orderBy(desc(matches.verifiedAt))
      .limit(limit)
      .offset(offset);

    const combinedRows: any[] = [...rows];
    if (combinedRows.length < limit) {
      try {
        const seenIds = new Set<string>();
        for (const r of combinedRows) {
          if (r.id) seenIds.add(r.id);
          if (r.tournamentBoutId) seenIds.add(String(r.tournamentBoutId));
        }
        const scopedTourney = await db
          .select()
          .from(tournamentMatches)
          .where(inArray(tournamentMatches.status, ["COMPLETED", "VERIFIED"]))
          .orderBy(desc(tournamentMatches.updatedAt))
          .limit(limit + seenIds.size);

        const completedTourney = scopedTourney
          .filter(
            (tm: any) =>
              (tm.status === "COMPLETED" || tm.status === "VERIFIED") &&
              tm.athleteAId &&
              tm.athleteBId &&
              !seenIds.has(tm.id)
          )
          .sort(
            (a: any, b: any) =>
              new Date(b.updatedAt || b.createdAt || 0).getTime() -
              new Date(a.updatedAt || a.createdAt || 0).getTime()
          );

        const neededBracketIds = Array.from(
          new Set(completedTourney.map((tm: any) => tm.bracketId).filter(Boolean))
        ) as string[];
        const bracketRows =
          neededBracketIds.length > 0
            ? await db.select().from(brackets).where(inArray(brackets.id, neededBracketIds))
            : [];
        const bracketById = new Map<string, any>(bracketRows.map((b: any) => [b.id, b]));

        for (const tm of completedTourney) {
          if (combinedRows.length >= limit) break;
          const b = tm.bracketId ? bracketById.get(tm.bracketId) : null;
          combinedRows.push({
            id: tm.id,
            challengerId: tm.athleteAId,
            opponentId: tm.athleteBId,
            challengerName: null,
            opponentName: null,
            arm: b?.arm ? String(b.arm).toUpperCase() : "RIGHT",
            refereeId: tm.refereeId ?? null,
            winnerId: tm.winnerId ?? null,
            scoreLine: tm.scoreLine ?? null,
            status: "VERIFIED",
            evidenceUrl: null,
            province: tm.province ?? null,
            matchContext: "TOURNAMENT",
            tournamentId: b?.eventId ?? null,
            divisionKey: b?.division ?? null,
            roundNumber: tm.round ?? null,
            tournamentBoutId: tm.id,
            bracketId: tm.bracketId ?? null,
            _recordSource: "TOURNAMENT_MATCHES",
            createdAt: tm.createdAt,
            verifiedAt: tm.updatedAt || tm.createdAt,
          });
        }
      } catch {}
    }

    return await MatchService.enrichMatchRecords(combinedRows);
  }

  /**
   * Fetch paginated match history for a specific athlete
   */
  static async getAthleteMatches(athleteId: string, options: { limit: number; offset: number }) {
    const { limit, offset } = options;

    const [profile] = await db
      .select({ id: athleteProfiles.id })
      .from(athleteProfiles)
      .where(and(or(eq(athleteProfiles.id, athleteId), eq(athleteProfiles.userId, athleteId)), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!profile) {
      throw new NotFoundError("Athlete profile not found");
    }

    const targetProfileId = profile.id;
    const challenger = alias(athleteProfiles, "challenger");
    const opponent = alias(athleteProfiles, "opponent");

    const rows = await db
      .select({
        id: matches.id,
        challengerId: matches.challengerId,
        opponentId: matches.opponentId,
        challengerName: challenger.displayName,
        opponentName: opponent.displayName,
        arm: matches.arm,
        refereeId: matches.refereeId,
        winnerId: matches.winnerId,
        scoreLine: matches.scoreLine,
        status: matches.status,
        verificationTier: matches.verificationTier,
        initiatedByUserId: matches.initiatedByUserId,
        awaitingActionByUserId: matches.awaitingActionByUserId,
        lastProposalByUserId: matches.lastProposalByUserId,
        lastProposalNote: matches.lastProposalNote,
        formatRounds: matches.formatRounds,
        counterRound: matches.counterRound,
        expiresAt: matches.expiresAt,
        peerConfirmedAt: matches.peerConfirmedAt,
        evidenceUrl: matches.evidenceUrl,
        province: matches.province,
        matchContext: matches.matchContext,
        tournamentId: matches.tournamentId,
        divisionKey: matches.divisionKey,
        roundNumber: matches.roundNumber,
        tournamentBoutId: matches.tournamentBoutId,
        teamChallengeBoutId: matches.teamChallengeBoutId,
        pairFingerprint: matches.pairFingerprint,
        athleteAEloBefore: matches.athleteAEloBefore,
        athleteAEloAfter: matches.athleteAEloAfter,
        athleteAEloDelta: matches.athleteAEloDelta,
        athleteBEloBefore: matches.athleteBEloBefore,
        athleteBEloAfter: matches.athleteBEloAfter,
        athleteBEloDelta: matches.athleteBEloDelta,
        overridesMatchId: matches.overridesMatchId,
        supersededByMatchId: matches.supersededByMatchId,
        overrideReason: matches.overrideReason,
        overriddenAt: matches.overriddenAt,
        overriddenByUserId: matches.overriddenByUserId,
        createdAt: matches.createdAt,
        verifiedAt: matches.verifiedAt,
      })
      .from(matches)
      .leftJoin(challenger, eq(matches.challengerId, challenger.id))
      .leftJoin(opponent, eq(matches.opponentId, opponent.id))
      .where(
        and(
          inArray(matches.status, ["VERIFIED", "CONFIRMED_PEER"]),
          or(
            eq(matches.challengerId, targetProfileId),
            eq(matches.opponentId, targetProfileId)
          )
        )
      )
      .orderBy(desc(matches.verifiedAt))
      .limit(limit)
      .offset(offset);

    const combinedRows: any[] = [...rows];
    if (combinedRows.length < limit) {
      try {
        const seenIds = new Set<string>();
        for (const r of combinedRows) {
          if (r.id) seenIds.add(r.id);
          if (r.tournamentBoutId) seenIds.add(String(r.tournamentBoutId));
        }
        const scopedTourney = await db
          .select()
          .from(tournamentMatches)
          .where(
            and(
              inArray(tournamentMatches.status, ["COMPLETED", "VERIFIED"]),
              or(
                eq(tournamentMatches.athleteAId, targetProfileId),
                eq(tournamentMatches.athleteBId, targetProfileId)
              )
            )
          )
          .orderBy(desc(tournamentMatches.updatedAt));

        const completedTourney = scopedTourney
          .filter(
            (tm: any) =>
              (tm.status === "COMPLETED" || tm.status === "VERIFIED") &&
              (tm.athleteAId === targetProfileId || tm.athleteBId === targetProfileId) &&
              tm.athleteAId &&
              tm.athleteBId &&
              !seenIds.has(tm.id)
          )
          .sort(
            (a: any, b: any) =>
              new Date(b.updatedAt || b.createdAt || 0).getTime() -
              new Date(a.updatedAt || a.createdAt || 0).getTime()
          );

        const neededBracketIds = Array.from(
          new Set(completedTourney.map((tm: any) => tm.bracketId).filter(Boolean))
        ) as string[];
        const bracketRows =
          neededBracketIds.length > 0
            ? await db.select().from(brackets).where(inArray(brackets.id, neededBracketIds))
            : [];
        const bracketById = new Map<string, any>(bracketRows.map((b: any) => [b.id, b]));

        for (const tm of completedTourney) {
          if (combinedRows.length >= limit) break;
          const b = tm.bracketId ? bracketById.get(tm.bracketId) : null;
          combinedRows.push({
            id: tm.id,
            challengerId: tm.athleteAId,
            opponentId: tm.athleteBId,
            challengerName: null,
            opponentName: null,
            arm: b?.arm ? String(b.arm).toUpperCase() : "RIGHT",
            refereeId: tm.refereeId ?? null,
            winnerId: tm.winnerId ?? null,
            scoreLine: tm.scoreLine ?? null,
            status: "VERIFIED",
            evidenceUrl: null,
            province: tm.province ?? null,
            matchContext: "TOURNAMENT",
            tournamentId: b?.eventId ?? null,
            divisionKey: b?.division ?? null,
            roundNumber: tm.round ?? null,
            tournamentBoutId: tm.id,
            bracketId: tm.bracketId ?? null,
            _recordSource: "TOURNAMENT_MATCHES",
            createdAt: tm.createdAt,
            verifiedAt: tm.updatedAt || tm.createdAt,
          });
        }
      } catch {}
    }

    return await MatchService.enrichMatchRecords(combinedRows, targetProfileId);
  }
}

