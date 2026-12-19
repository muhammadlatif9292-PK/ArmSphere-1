import { eq, or, and, inArray } from "drizzle-orm";
import { db } from "../config/db.js";
import {
  athleteProfiles,
  matches,
  notifications,
  users,
} from "@armsphere/db-schema";
import {
  BadRequestError,
  ConflictError,
  ForbiddenError,
  NotFoundError,
  logger,
} from "@armsphere/core";
import {
  ATHLETE_DAILY_STANDALONE_CAP,
  DAILY_WINDOW_MS,
  MatchIntegrityError,
  OPPONENT_COOLDOWN_MS,
  PACING_COOLDOWN_MS,
  computePairFingerprint,
} from "./match.js";
import { RankingsService } from "./rankings.js";
import { normalizeSubmittedScoreLine } from "../utils/matchResultSemantics.js";

export const PEER_VERIFICATION_TIER = "PEER_UNVERIFIED" as const;
export const OFFICIAL_VERIFICATION_TIER = "OFFICIAL_SANCTIONED" as const;

export const PEER_MAX_COUNTER_ROUNDS = 3;
export const PEER_PROPOSAL_TTL_MS = 72 * 60 * 60 * 1000; // 72 hours

const PENDING_PEER_STATUSES = new Set([
  "PENDING_OPPONENT_CONFIRMATION",
  "COUNTER_PROPOSED",
]);

export interface PeerEligibilityResult {
  eligible: boolean;
  code: string | null;
  message: string | null;
  retryAfterSeconds: number;
  unlocksAt: string | null;
  dailyCompleted: number;
  dailyLimit: number;
  cooldownDays: number;
  pacingMinutes: number;
  pendingMatchId: string | null;
  arm: "LEFT" | "RIGHT";
  pairFingerprint: string | null;
}

export interface ProposePeerMatchInput {
  opponentId: string; // profileId, userId, or ARMSPHERE-ATHLETE-QR:<userId>
  arm: "LEFT" | "RIGHT" | "left" | "right";
  winnerId?: string;
  winnerSide?: "CHALLENGER" | "OPPONENT" | "ME" | "YOU" | string;
  scoreLine: string;
  scorePerspective?: "CORNER_ORDERED" | "WINNER_PERSPECTIVE";
  formatRounds?: number | null;
  note?: string | null;
  idempotencyKey?: string | null;
}

export interface CounterPeerMatchInput {
  arm?: "LEFT" | "RIGHT" | "left" | "right";
  winnerId?: string;
  winnerSide?: "CHALLENGER" | "OPPONENT" | string;
  scoreLine: string;
  scorePerspective?: "CORNER_ORDERED" | "WINNER_PERSPECTIVE";
  formatRounds?: number | null;
  note?: string | null;
}

export function extractQrIdentifier(raw: string): string {
  const trimmed = String(raw || "").trim();
  const prefix = "ARMSPHERE-ATHLETE-QR:";
  if (trimmed.toUpperCase().startsWith(prefix)) {
    return trimmed.slice(prefix.length).trim();
  }
  return trimmed;
}

function getEffectiveOverallElo(profile: any, arm: "LEFT" | "RIGHT"): number {
  if (!profile) return 1000;
  const rawOverall =
    arm === "LEFT" ? profile.overallLeftArmElo : profile.overallRightArmElo;
  const rawOfficial = arm === "LEFT" ? profile.leftArmElo : profile.rightArmElo;
  const official = typeof rawOfficial === "number" && Number.isFinite(rawOfficial)
    ? rawOfficial
    : 1000;
  if (typeof rawOverall === "number" && Number.isFinite(rawOverall)) {
    // When a fixture/legacy row hasn't backfilled overall away from default 1000
    // while official ELO is already non-1000, align seamlessly to official.
    if (
      rawOverall === 1000 &&
      official !== 1000 &&
      profile._overallExplicit !== true
    ) {
      return official;
    }
    return rawOverall;
  }
  return official;
}

function getMatchEventMs(m: any): number {
  const raw = m?.peerConfirmedAt ?? m?.verifiedAt ?? m?.updatedAt ?? m?.createdAt;
  if (!raw) return 0;
  const t = raw instanceof Date ? raw.getTime() : new Date(raw).getTime();
  return Number.isNaN(t) ? 0 : t;
}

function getExpiryMs(m: any): number | null {
  const raw = m?.expiresAt;
  if (!raw) return null;
  const t = raw instanceof Date ? raw.getTime() : new Date(raw).getTime();
  return Number.isNaN(t) ? null : t;
}

function formatDurationHuman(seconds: number): string {
  const safeSec = Math.max(1, Math.ceil(seconds));
  if (safeSec >= 86400) {
    const days = Math.floor(safeSec / 86400);
    const hours = Math.max(0, Math.ceil((safeSec % 86400) / 3600));
    return hours > 0 ? `${days}d ${hours}h` : `${days}d`;
  }
  if (safeSec >= 3600) {
    const hours = Math.floor(safeSec / 3600);
    const mins = Math.max(0, Math.ceil((safeSec % 3600) / 60));
    return mins > 0 ? `${hours}h ${mins}m` : `${hours}h`;
  }
  return `${Math.max(1, Math.ceil(safeSec / 60))}m`;
}

function computePeerKFactor(matchCount: number, elo: number): number {
  if (matchCount < 10) return 64;
  if (elo >= 2200) return 16;
  return 32;
}

export function computeProjectedEloDelta(params: {
  ratingA: number;
  ratingB: number;
  countA: number;
  countB: number;
  winnerIsA: boolean;
}): { deltaA: number; deltaB: number; newRatingA: number; newRatingB: number } {
  const { ratingA, ratingB, countA, countB, winnerIsA } = params;
  const kA = computePeerKFactor(countA, ratingA);
  const kB = computePeerKFactor(countB, ratingB);
  const expectedA = 1 / (1 + Math.pow(10, (ratingB - ratingA) / 400));
  const expectedB = 1 / (1 + Math.pow(10, (ratingA - ratingB) / 400));
  const actualA = winnerIsA ? 1 : 0;
  const actualB = winnerIsA ? 0 : 1;
  const deltaA = Math.round(kA * (actualA - expectedA));
  const deltaB = Math.round(kB * (actualB - expectedB));
  return {
    deltaA,
    deltaB,
    newRatingA: Math.max(1000, ratingA + deltaA),
    newRatingB: Math.max(1000, ratingB + deltaB),
  };
}

function evaluatePeerLimitsFromRows(params: {
  allRows: any[];
  challengerProfile: any;
  opponentProfile: any;
  arm: "LEFT" | "RIGHT";
  nowMs: number;
  excludeMatchId?: string;
}): PeerEligibilityResult {
  const {
    allRows,
    challengerProfile,
    opponentProfile,
    arm,
    nowMs,
    excludeMatchId,
  } = params;

  const armLabel = arm === "LEFT" ? "Left Arm" : "Right Arm";
  const otherArmLabel = arm === "LEFT" ? "Right Arm" : "Left Arm";
  const pairFingerprint = computePairFingerprint(
    challengerProfile.id,
    opponentProfile.id,
    arm
  );
  const cooldownDays = Math.round(OPPONENT_COOLDOWN_MS / (24 * 60 * 60 * 1000));
  const pacingMinutes = Math.round(PACING_COOLDOWN_MS / (60 * 1000));

  const peerRows = allRows.filter(
    (m: any) =>
      m &&
      m.id !== excludeMatchId &&
      String(m.verificationTier || "").toUpperCase() === PEER_VERIFICATION_TIER
  );

  // Check active pending proposal for the same canonical unordered pair + arm
  const activePending = peerRows.find((m: any) => {
    const status = String(m.status || "").toUpperCase();
    if (!PENDING_PEER_STATUSES.has(status)) return false;
    const exp = getExpiryMs(m);
    if (exp !== null && exp <= nowMs) return false;
    const fp =
      m.pairFingerprint ||
      computePairFingerprint(m.challengerId, m.opponentId, String(m.arm || "RIGHT"));
    return fp === pairFingerprint;
  });

  const confirmedSameArm = peerRows
    .filter(
      (m: any) =>
        String(m.status || "").toUpperCase() === "CONFIRMED_PEER" &&
        String(m.arm || "RIGHT").toUpperCase() === arm
    )
    .sort((a: any, b: any) => getMatchEventMs(b) - getMatchEventMs(a));

  const myDailyCount = confirmedSameArm.filter(
    (m: any) =>
      (m.challengerId === challengerProfile.id ||
        m.opponentId === challengerProfile.id) &&
      nowMs - getMatchEventMs(m) <= DAILY_WINDOW_MS
  ).length;

  const base: PeerEligibilityResult = {
    eligible: true,
    code: null,
    message: null,
    retryAfterSeconds: 0,
    unlocksAt: null,
    dailyCompleted: myDailyCount,
    dailyLimit: ATHLETE_DAILY_STANDALONE_CAP,
    cooldownDays,
    pacingMinutes,
    pendingMatchId: activePending?.id ?? null,
    arm,
    pairFingerprint,
  };

  if (activePending) {
    return {
      ...base,
      eligible: false,
      code: "PEER_MATCH_PENDING_EXISTS",
      message: `A ${armLabel} peer match proposal between you and ${opponentProfile.displayName} is already awaiting confirmation.`,
    };
  }

  // 1. Existing 6-day (144h) per-arm canonical unordered pair cooldown
  const latestSamePair = confirmedSameArm.find((m: any) => {
    const fp =
      m.pairFingerprint ||
      computePairFingerprint(m.challengerId, m.opponentId, String(m.arm || "RIGHT"));
    return fp === pairFingerprint;
  });
  if (latestSamePair) {
    const elapsedMs = Math.max(0, nowMs - getMatchEventMs(latestSamePair));
    if (elapsedMs < OPPONENT_COOLDOWN_MS) {
      const unlocksAtMs = getMatchEventMs(latestSamePair) + OPPONENT_COOLDOWN_MS;
      const retryAfterSeconds = Math.max(1, Math.ceil((unlocksAtMs - nowMs) / 1000));
      const waitLabel = formatDurationHuman(retryAfterSeconds);
      return {
        ...base,
        eligible: false,
        code: "OPPONENT_ARM_COOLDOWN",
        retryAfterSeconds,
        unlocksAt: new Date(unlocksAtMs).toISOString(),
        message: `${armLabel} cooldown active with ${opponentProfile.displayName}. Try again in ${waitLabel} (${otherArmLabel} remains open).`,
      };
    }
  }

  // 2. Existing 15-minute pacing gap (per athlete, per arm)
  for (const participant of [challengerProfile, opponentProfile]) {
    const latestForAthlete = confirmedSameArm.find(
      (m: any) => m.challengerId === participant.id || m.opponentId === participant.id
    );
    if (latestForAthlete) {
      const elapsedMs = Math.max(0, nowMs - getMatchEventMs(latestForAthlete));
      if (elapsedMs < PACING_COOLDOWN_MS) {
        const unlocksAtMs = getMatchEventMs(latestForAthlete) + PACING_COOLDOWN_MS;
        const retryAfterSeconds = Math.max(1, Math.ceil((unlocksAtMs - nowMs) / 1000));
        const waitLabel = formatDurationHuman(retryAfterSeconds);
        return {
          ...base,
          eligible: false,
          code: "ATHLETE_PACING_COOLDOWN",
          retryAfterSeconds,
          unlocksAt: new Date(unlocksAtMs).toISOString(),
          message: `${armLabel} ${pacingMinutes}-minute recovery pacing active for ${participant.displayName}. Ready in ${waitLabel} (${otherArmLabel} remains open).`,
        };
      }
    }
  }

  // 3. Existing daily rolling 24h cap (3 per athlete per arm)
  for (const participant of [challengerProfile, opponentProfile]) {
    const dailyForAthlete = confirmedSameArm.filter(
      (m: any) =>
        (m.challengerId === participant.id || m.opponentId === participant.id) &&
        nowMs - getMatchEventMs(m) <= DAILY_WINDOW_MS
    );
    if (dailyForAthlete.length >= ATHLETE_DAILY_STANDALONE_CAP) {
      const oldestInWindow = dailyForAthlete[dailyForAthlete.length - 1];
      const unlocksAtMs = getMatchEventMs(oldestInWindow) + DAILY_WINDOW_MS;
      const retryAfterSeconds = Math.max(1, Math.ceil((unlocksAtMs - nowMs) / 1000));
      const waitLabel = formatDurationHuman(retryAfterSeconds);
      return {
        ...base,
        eligible: false,
        code: "ATHLETE_DAILY_CAP",
        retryAfterSeconds,
        unlocksAt: new Date(unlocksAtMs).toISOString(),
        message: `Daily limit reached (${ATHLETE_DAILY_STANDALONE_CAP} ${armLabel} matches per 24h) for ${participant.displayName}. Try again in ${waitLabel} (${otherArmLabel} remains open).`,
      };
    }
  }

  return base;
}

export class PeerMatchService {
  private static async resolveProfileByUserOrId(identifier: string) {
    const clean = extractQrIdentifier(identifier);
    if (!clean) return null;
    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(
        and(
          or(eq(athleteProfiles.id, clean), eq(athleteProfiles.userId, clean)),
          eq(athleteProfiles.isDeleted, false)
        )
      )
      .limit(1);
    return profile || null;
  }

  private static async expireOverdueProposals(executor: any, now: Date) {
    const nowMs = now.getTime();
    const allRows = await executor.select().from(matches);
    const overdue = allRows.filter((m: any) => {
      if (String(m?.verificationTier || "").toUpperCase() !== PEER_VERIFICATION_TIER) {
        return false;
      }
      if (!PENDING_PEER_STATUSES.has(String(m?.status || "").toUpperCase())) {
        return false;
      }
      const exp = getExpiryMs(m);
      return exp !== null && exp <= nowMs;
    });
    for (const row of overdue) {
      await executor
        .update(matches)
        .set({
          status: "EXPIRED",
          awaitingActionByUserId: null,
          updatedAt: now,
        })
        .where(eq(matches.id, row.id));
    }
    return allRows;
  }

  static async checkEligibility(params: {
    actorUserId: string;
    opponentIdentifier: string;
    arm: string;
  }): Promise<PeerEligibilityResult> {
    const armUpper = String(params.arm || "RIGHT").trim().toUpperCase() === "LEFT"
      ? "LEFT"
      : "RIGHT";

    const [challenger, opponent] = await Promise.all([
      PeerMatchService.resolveProfileByUserOrId(params.actorUserId),
      PeerMatchService.resolveProfileByUserOrId(params.opponentIdentifier),
    ]);

    if (!challenger) {
      throw new NotFoundError("Your athlete profile was not found.");
    }
    if (!opponent) {
      throw new NotFoundError("Opponent athlete profile not found.");
    }
    if (challenger.id === opponent.id || challenger.userId === opponent.userId) {
      throw new BadRequestError("You cannot log a 1v1 match against yourself.");
    }

    const now = new Date();
    const allRows = await PeerMatchService.expireOverdueProposals(db, now);
    return evaluatePeerLimitsFromRows({
      allRows,
      challengerProfile: challenger,
      opponentProfile: opponent,
      arm: armUpper,
      nowMs: now.getTime(),
    });
  }

  static async listPendingForUser(actorUserId: string) {
    const profile = await PeerMatchService.resolveProfileByUserOrId(actorUserId);
    if (!profile) return [];

    const now = new Date();
    const allRows = await PeerMatchService.expireOverdueProposals(db, now);
    const pending = allRows.filter(
      (m: any) =>
        String(m?.verificationTier || "").toUpperCase() === PEER_VERIFICATION_TIER &&
        PENDING_PEER_STATUSES.has(String(m?.status || "").toUpperCase()) &&
        (m.challengerId === profile.id || m.opponentId === profile.id)
    );
    if (pending.length === 0) return [];

    const profileIds = Array.from(
      new Set(
        pending.flatMap((m: any) => [m.challengerId, m.opponentId]).filter(Boolean)
      )
    ) as string[];
    const profiles =
      profileIds.length > 0
        ? await db
            .select()
            .from(athleteProfiles)
            .where(inArray(athleteProfiles.id, profileIds))
        : [];
    const byId = new Map<string, any>(profiles.map((p: any) => [p.id, p]));

    return pending
      .sort((a: any, b: any) => getMatchEventMs(b) - getMatchEventMs(a))
      .map((m: any) => {
        const c = byId.get(m.challengerId);
        const o = byId.get(m.opponentId);
        return {
          ...m,
          challengerName: c?.displayName ?? "Challenger",
          opponentName: o?.displayName ?? "Opponent",
          challengerAvatar: c?.profilePhoto ?? null,
          opponentAvatar: o?.profilePhoto ?? null,
          challengerUserId: c?.userId ?? null,
          opponentUserId: o?.userId ?? null,
          isAwaitingMe: m.awaitingActionByUserId === actorUserId,
          maxCounterRounds: PEER_MAX_COUNTER_ROUNDS,
        };
      });
  }

  static async proposePeerMatch(actorUserId: string, input: ProposePeerMatchInput) {
    const armUpper = String(input.arm || "RIGHT").trim().toUpperCase();
    if (armUpper !== "LEFT" && armUpper !== "RIGHT") {
      throw new BadRequestError("Invalid arm field. Must be 'LEFT' or 'RIGHT'.");
    }

    const challenger = await PeerMatchService.resolveProfileByUserOrId(actorUserId);
    if (!challenger) {
      throw new NotFoundError("Your athlete profile was not found.");
    }
    const opponent = await PeerMatchService.resolveProfileByUserOrId(input.opponentId);
    if (!opponent) {
      throw new NotFoundError("Opponent athlete profile not found.");
    }
    if (challenger.id === opponent.id || challenger.userId === opponent.userId) {
      throw new BadRequestError("You cannot start a 1v1 peer match against yourself.");
    }

    const rawWinnerSide = String(input.winnerSide || "").trim().toUpperCase();
    let winnerId = (input.winnerId || "").trim();
    if (!winnerId) {
      winnerId =
        rawWinnerSide === "OPPONENT" || rawWinnerSide === "BLUE"
          ? opponent.id
          : challenger.id;
    }
    if (winnerId !== challenger.id && winnerId !== opponent.id) {
      throw new BadRequestError("Winner must be either you or the scanned opponent.");
    }

    const normalizedScore = normalizeSubmittedScoreLine({
      scoreLine: input.scoreLine,
      winnerId,
      athleteAId: challenger.id,
      athleteBId: opponent.id,
      scorePerspective: input.scorePerspective || "CORNER_ORDERED",
      allowNonNumeric: false,
    });

    const idempotencyKey = (input.idempotencyKey || "").trim() || null;
    if (idempotencyKey) {
      const [existingByKey] = await db
        .select()
        .from(matches)
        .where(eq(matches.idempotencyKey, idempotencyKey))
        .limit(1);
      if (existingByKey) {
        return existingByKey;
      }
    }

    const pairFingerprint = computePairFingerprint(
      challenger.id,
      opponent.id,
      armUpper
    );
    const now = new Date();
    const expiresAt = new Date(now.getTime() + PEER_PROPOSAL_TTL_MS);

    const created = await db.transaction(async (tx) => {
      const allRows = await PeerMatchService.expireOverdueProposals(tx, now);
      const eligibility = evaluatePeerLimitsFromRows({
        allRows,
        challengerProfile: challenger,
        opponentProfile: opponent,
        arm: armUpper as "LEFT" | "RIGHT",
        nowMs: now.getTime(),
      });
      if (!eligibility.eligible) {
        const statusCode =
          eligibility.code === "PEER_MATCH_PENDING_EXISTS" ? 409 : 429;
        throw new MatchIntegrityError(statusCode, {
          code: eligibility.code,
          message: eligibility.message,
          retryAfterSeconds: eligibility.retryAfterSeconds,
          unlocksAt: eligibility.unlocksAt,
          dailyCompleted: eligibility.dailyCompleted,
          dailyLimit: eligibility.dailyLimit,
          pendingMatchId: eligibility.pendingMatchId,
        });
      }

      const [inserted] = await tx
        .insert(matches)
        .values({
          challengerId: challenger.id,
          opponentId: opponent.id,
          arm: armUpper,
          refereeId: null,
          winnerId,
          scoreLine: normalizedScore.canonicalScoreLine!,
          status: "PENDING_OPPONENT_CONFIRMATION",
          verificationTier: PEER_VERIFICATION_TIER,
          initiatedByUserId: actorUserId,
          awaitingActionByUserId: opponent.userId,
          lastProposalByUserId: actorUserId,
          lastProposalNote: input.note ? String(input.note).trim().slice(0, 300) : null,
          formatRounds:
            typeof input.formatRounds === "number" && Number.isFinite(input.formatRounds)
              ? Math.max(1, Math.min(99, Math.round(input.formatRounds)))
              : null,
          counterRound: 0,
          expiresAt,
          idempotencyKey,
          province: challenger.province ?? opponent.province ?? null,
          matchContext: "STANDALONE",
          pairFingerprint,
          createdAt: now,
          updatedAt: now,
        })
        .returning();

      // Compute non-binding projected Overall ELO change for the confirmation sheet
      const ratingA = getEffectiveOverallElo(challenger, armUpper as "LEFT" | "RIGHT");
      const ratingB = getEffectiveOverallElo(opponent, armUpper as "LEFT" | "RIGHT");
      const countFor = (athleteId: string) =>
        allRows.filter(
          (m: any) =>
            String(m.arm || "").toUpperCase() === armUpper &&
            (m.status === "VERIFIED" || m.status === "CONFIRMED_PEER") &&
            (m.challengerId === athleteId || m.opponentId === athleteId)
        ).length;
      const projection = computeProjectedEloDelta({
        ratingA,
        ratingB,
        countA: countFor(challenger.id),
        countB: countFor(opponent.id),
        winnerIsA: winnerId === challenger.id,
      });

      if (opponent.userId) {
        try {
          await tx.insert(notifications).values({
            userId: opponent.userId,
            title: "1v1 Match Confirmation Needed",
            content: `${challenger.displayName} logged a ${armUpper === "LEFT" ? "Left Arm" : "Right Arm"} peer match (${normalizedScore.canonicalScoreLine}). Tap to confirm, correct, or decline.`,
            priority: "NORMAL",
            category: "PEER_MATCH_PROPOSAL",
            status: "UNREAD",
            metadata: {
              matchId: inserted.id,
              verificationTier: PEER_VERIFICATION_TIER,
              action: "CONFIRM_PEER_MATCH",
              arm: armUpper,
              scoreLine: normalizedScore.canonicalScoreLine,
              formatRounds: inserted.formatRounds ?? null,
              counterRound: 0,
              maxCounterRounds: PEER_MAX_COUNTER_ROUNDS,
              challengerId: challenger.id,
              challengerName: challenger.displayName,
              opponentId: opponent.id,
              opponentName: opponent.displayName,
              winnerId,
              projectedEloDeltaForOpponent: projection.deltaB,
              projectedEloDeltaForChallenger: projection.deltaA,
              expiresAt: expiresAt.toISOString(),
            },
            deliveryReceipts: { in_app: "DELIVERED" },
            retryCount: 0,
            maxRetries: 3,
          });
        } catch (err) {
          logger.warn({ err, matchId: inserted.id }, "Non-fatal peer proposal notification error");
        }
      }

      return {
        ...inserted,
        challengerName: challenger.displayName,
        opponentName: opponent.displayName,
        projectedEloDeltaChallenger: projection.deltaA,
        projectedEloDeltaOpponent: projection.deltaB,
        maxCounterRounds: PEER_MAX_COUNTER_ROUNDS,
      };
    });

    return created;
  }

  static async confirmPeerMatch(matchId: string, actorUserId: string) {
    const result = await db.transaction(async (tx) => {
      const [match] = await tx
        .select()
        .from(matches)
        .where(eq(matches.id, matchId))
        .for("update")
        .limit(1);

      if (!match) {
        throw new NotFoundError("Peer match not found.");
      }
      if (String(match.verificationTier || "").toUpperCase() !== PEER_VERIFICATION_TIER) {
        throw new BadRequestError("This endpoint is only for peer-confirmed matches.");
      }

      // Idempotent double-confirm guard
      if (match.status === "CONFIRMED_PEER") {
        return { match, alreadyConfirmed: true };
      }

      if (match.status === "CANCELLED_OR_DECLINED" || match.status === "EXPIRED") {
        throw new ConflictError(`This peer match is already ${match.status}.`);
      }

      if (!PENDING_PEER_STATUSES.has(String(match.status || "").toUpperCase())) {
        throw new ConflictError(`Cannot confirm a peer match with status ${match.status}.`);
      }

      const now = new Date();
      const nowMs = now.getTime();
      const expMs = getExpiryMs(match);
      if (expMs !== null && expMs <= nowMs) {
        await tx
          .update(matches)
          .set({
            status: "EXPIRED",
            awaitingActionByUserId: null,
            updatedAt: now,
          })
          .where(eq(matches.id, matchId));
        return { __expired: true as const };
      }

      // Verify actor is the receiving athlete — never the proposer who submitted the last score!
      if (match.awaitingActionByUserId !== actorUserId) {
        throw new ForbiddenError(
          "Only the opposing athlete awaiting confirmation may confirm this result."
        );
      }

      // Lock both athlete profiles in deterministic sorted ID order
      const sortedIds = [match.challengerId, match.opponentId].sort();
      const lockedResults = await Promise.all(
        sortedIds.map((id) =>
          tx
            .select()
            .from(athleteProfiles)
            .where(eq(athleteProfiles.id, id))
            .for("update")
            .limit(1)
        )
      );
      const challenger = lockedResults.find(([p]) => p?.id === match.challengerId)?.[0];
      const opponent = lockedResults.find(([p]) => p?.id === match.opponentId)?.[0];
      if (!challenger || !opponent) {
        throw new NotFoundError("Competitor athlete profile not found.");
      }

      const armUpper = String(match.arm || "RIGHT").toUpperCase() as "LEFT" | "RIGHT";

      // Re-check preserved cooldowns & daily caps INSIDE the transaction so concurrent confirms cannot bypass!
      const allRows = await tx.select().from(matches);
      const eligibility = evaluatePeerLimitsFromRows({
        allRows,
        challengerProfile: challenger,
        opponentProfile: opponent,
        arm: armUpper,
        nowMs,
        excludeMatchId: match.id,
      });
      if (!eligibility.eligible) {
        const statusCode =
          eligibility.code === "PEER_MATCH_PENDING_EXISTS" ? 409 : 429;
        throw new MatchIntegrityError(statusCode, {
          code: eligibility.code,
          message: eligibility.message,
          retryAfterSeconds: eligibility.retryAfterSeconds,
          unlocksAt: eligibility.unlocksAt,
          dailyCompleted: eligibility.dailyCompleted,
          dailyLimit: eligibility.dailyLimit,
        });
      }

      // Compute symmetric Overall ELO update ONLY — NEVER touches Official rightArmElo / leftArmElo or eloLedger!
      const ratingA = getEffectiveOverallElo(challenger, armUpper);
      const ratingB = getEffectiveOverallElo(opponent, armUpper);
      const countFor = (athleteId: string) =>
        allRows.filter(
          (m: any) =>
            m.id !== match.id &&
            String(m.arm || "").toUpperCase() === armUpper &&
            (m.status === "VERIFIED" || m.status === "CONFIRMED_PEER") &&
            (m.challengerId === athleteId || m.opponentId === athleteId)
        ).length;

      const { deltaA, deltaB, newRatingA, newRatingB } = computeProjectedEloDelta({
        ratingA,
        ratingB,
        countA: countFor(challenger.id),
        countB: countFor(opponent.id),
        winnerIsA: match.winnerId === challenger.id,
      });

      // Preserve the opposing arm's effective overall rating cleanly if updating for the first time
      const challengerOtherArm =
        armUpper === "LEFT"
          ? getEffectiveOverallElo(challenger, "RIGHT")
          : getEffectiveOverallElo(challenger, "LEFT");
      const opponentOtherArm =
        armUpper === "LEFT"
          ? getEffectiveOverallElo(opponent, "RIGHT")
          : getEffectiveOverallElo(opponent, "LEFT");

      if (armUpper === "LEFT") {
        await tx
          .update(athleteProfiles)
          .set({
            overallLeftArmElo: newRatingA,
            overallRightArmElo: challengerOtherArm,
            updatedAt: now,
          })
          .where(eq(athleteProfiles.id, challenger.id));
        await tx
          .update(athleteProfiles)
          .set({
            overallLeftArmElo: newRatingB,
            overallRightArmElo: opponentOtherArm,
            updatedAt: now,
          })
          .where(eq(athleteProfiles.id, opponent.id));
      } else {
        await tx
          .update(athleteProfiles)
          .set({
            overallRightArmElo: newRatingA,
            overallLeftArmElo: challengerOtherArm,
            updatedAt: now,
          })
          .where(eq(athleteProfiles.id, challenger.id));
        await tx
          .update(athleteProfiles)
          .set({
            overallRightArmElo: newRatingB,
            overallLeftArmElo: opponentOtherArm,
            updatedAt: now,
          })
          .where(eq(athleteProfiles.id, opponent.id));
      }

      const [confirmed] = await tx
        .update(matches)
        .set({
          status: "CONFIRMED_PEER",
          awaitingActionByUserId: null,
          peerConfirmedAt: now,
          verifiedAt: now,
          athleteAEloBefore: ratingA,
          athleteAEloAfter: newRatingA,
          athleteAEloDelta: deltaA,
          athleteBEloBefore: ratingB,
          athleteBEloAfter: newRatingB,
          athleteBEloDelta: deltaB,
          updatedAt: now,
        })
        .where(eq(matches.id, match.id))
        .returning();

      RankingsService.clearCache();

      // Send calm semantic confirmation notifications
      try {
        const recipients = [
          {
            userId: challenger.userId,
            oppName: opponent.displayName,
            delta: deltaA,
            newElo: newRatingA,
          },
          {
            userId: opponent.userId,
            oppName: challenger.displayName,
            delta: deltaB,
            newElo: newRatingB,
          },
        ];
        for (const r of recipients) {
          if (!r.userId) continue;
          const sign = r.delta >= 0 ? "+" : "";
          await tx.insert(notifications).values({
            userId: r.userId,
            title: "Peer Match Confirmed",
            content: `Your ${armUpper === "LEFT" ? "Left Arm" : "Right Arm"} match vs ${r.oppName} (${match.scoreLine}) is confirmed. Overall ELO: ${sign}${r.delta} (${r.newElo}). Official ELO unaffected.`,
            priority: "NORMAL",
            category: "PEER_MATCH_CONFIRMED",
            status: "UNREAD",
            metadata: {
              matchId: match.id,
              verificationTier: PEER_VERIFICATION_TIER,
              arm: armUpper,
              scoreLine: match.scoreLine,
              overallEloDelta: r.delta,
              overallNewElo: r.newElo,
            },
            deliveryReceipts: { in_app: "DELIVERED" },
            retryCount: 0,
            maxRetries: 3,
          });
        }
      } catch (err) {
        logger.warn({ err, matchId }, "Non-fatal peer confirmation notification error");
      }

      return {
        match: confirmed,
        alreadyConfirmed: false,
        overallChanges: {
          challenger: { previousElo: ratingA, newElo: newRatingA, eloDelta: deltaA },
          opponent: { previousElo: ratingB, newElo: newRatingB, eloDelta: deltaB },
        },
      };
    });
    if (result && "__expired" in result && result.__expired) {
      throw new ConflictError("This peer match proposal has expired after 72 hours.");
    }
    return result;
  }

  static async counterPeerMatch(
    matchId: string,
    actorUserId: string,
    input: CounterPeerMatchInput
  ) {
    const result = await db.transaction(async (tx) => {
      const [match] = await tx
        .select()
        .from(matches)
        .where(eq(matches.id, matchId))
        .for("update")
        .limit(1);

      if (!match) throw new NotFoundError("Peer match not found.");
      if (String(match.verificationTier || "").toUpperCase() !== PEER_VERIFICATION_TIER) {
        throw new BadRequestError("Counter-proposals apply only to peer matches.");
      }
      if (!PENDING_PEER_STATUSES.has(String(match.status || "").toUpperCase())) {
        throw new ConflictError(`Cannot counter-propose a match with status ${match.status}.`);
      }

      const now = new Date();
      const expMs = getExpiryMs(match);
      if (expMs !== null && expMs <= now.getTime()) {
        await tx
          .update(matches)
          .set({ status: "EXPIRED", awaitingActionByUserId: null, updatedAt: now })
          .where(eq(matches.id, matchId));
        return { __expired: true as const };
      }

      if (match.awaitingActionByUserId !== actorUserId) {
        throw new ForbiddenError("It is not your turn to counter-propose this match.");
      }

      const currentRound = Number(match.counterRound || 0);
      if (currentRound >= PEER_MAX_COUNTER_ROUNDS) {
        throw new ConflictError(
          `Maximum ${PEER_MAX_COUNTER_ROUNDS} counter-proposals reached. Accept the current result, decline/cancel, or assign a Certified Referee.`
        );
      }

      const [challenger] = await tx
        .select()
        .from(athleteProfiles)
        .where(eq(athleteProfiles.id, match.challengerId))
        .limit(1);
      const [opponent] = await tx
        .select()
        .from(athleteProfiles)
        .where(eq(athleteProfiles.id, match.opponentId))
        .limit(1);
      if (!challenger || !opponent) {
        throw new NotFoundError("Competitor profile not found.");
      }

      const armUpper = String(input.arm || match.arm || "RIGHT").toUpperCase();
      if (armUpper !== "LEFT" && armUpper !== "RIGHT") {
        throw new BadRequestError("Invalid arm field. Must be 'LEFT' or 'RIGHT'.");
      }

      const rawWinnerSide = String(input.winnerSide || "").trim().toUpperCase();
      let winnerId = (input.winnerId || "").trim();
      if (!winnerId) {
        winnerId =
          rawWinnerSide === "OPPONENT" || rawWinnerSide === "BLUE"
            ? opponent.id
            : challenger.id;
      }
      if (winnerId !== challenger.id && winnerId !== opponent.id) {
        throw new BadRequestError("Winner must be one of the two athletes.");
      }

      const normalizedScore = normalizeSubmittedScoreLine({
        scoreLine: input.scoreLine,
        winnerId,
        athleteAId: challenger.id,
        athleteBId: opponent.id,
        scorePerspective: input.scorePerspective || "CORNER_ORDERED",
        allowNonNumeric: false,
      });

      const nextRound = currentRound + 1;
      const nextAwaitingUserId =
        actorUserId === challenger.userId ? opponent.userId : challenger.userId;
      const actorName =
        actorUserId === challenger.userId
          ? challenger.displayName
          : opponent.displayName;
      const nextExpiresAt = new Date(now.getTime() + PEER_PROPOSAL_TTL_MS);

      const [updated] = await tx
        .update(matches)
        .set({
          arm: armUpper,
          winnerId,
          scoreLine: normalizedScore.canonicalScoreLine!,
          formatRounds:
            typeof input.formatRounds === "number" && Number.isFinite(input.formatRounds)
              ? Math.max(1, Math.min(99, Math.round(input.formatRounds)))
              : match.formatRounds,
          status: "COUNTER_PROPOSED",
          counterRound: nextRound,
          lastProposalByUserId: actorUserId,
          awaitingActionByUserId: nextAwaitingUserId,
          lastProposalNote: input.note ? String(input.note).trim().slice(0, 300) : null,
          expiresAt: nextExpiresAt,
          pairFingerprint: computePairFingerprint(challenger.id, opponent.id, armUpper),
          updatedAt: now,
        })
        .where(eq(matches.id, matchId))
        .returning();

      if (nextAwaitingUserId) {
        try {
          await tx.insert(notifications).values({
            userId: nextAwaitingUserId,
            title: `Score Correction (${nextRound}/${PEER_MAX_COUNTER_ROUNDS})`,
            content: `${actorName} proposed a corrected score (${normalizedScore.canonicalScoreLine}) for your ${armUpper === "LEFT" ? "Left Arm" : "Right Arm"} peer match.`,
            priority: "NORMAL",
            category: "PEER_MATCH_COUNTER",
            status: "UNREAD",
            metadata: {
              matchId: match.id,
              verificationTier: PEER_VERIFICATION_TIER,
              action: "CONFIRM_PEER_MATCH",
              arm: armUpper,
              scoreLine: normalizedScore.canonicalScoreLine,
              formatRounds: updated.formatRounds ?? null,
              counterRound: nextRound,
              maxCounterRounds: PEER_MAX_COUNTER_ROUNDS,
              challengerId: challenger.id,
              challengerName: challenger.displayName,
              opponentId: opponent.id,
              opponentName: opponent.displayName,
              winnerId,
              expiresAt: nextExpiresAt.toISOString(),
            },
            deliveryReceipts: { in_app: "DELIVERED" },
            retryCount: 0,
            maxRetries: 3,
          });
        } catch (err) {
          logger.warn({ err, matchId }, "Non-fatal peer counter notification error");
        }
      }

      return {
        ...updated,
        maxCounterRounds: PEER_MAX_COUNTER_ROUNDS,
      };
    });
    if (result && "__expired" in result && result.__expired) {
      throw new ConflictError("This peer match proposal has expired after 72 hours.");
    }
    return result;
  }

  static async declinePeerMatch(matchId: string, actorUserId: string) {
    return await db.transaction(async (tx) => {
      const [match] = await tx
        .select()
        .from(matches)
        .where(eq(matches.id, matchId))
        .for("update")
        .limit(1);

      if (!match) throw new NotFoundError("Peer match not found.");
      if (String(match.verificationTier || "").toUpperCase() !== PEER_VERIFICATION_TIER) {
        throw new BadRequestError("Only peer-confirmed matches can be declined here.");
      }
      if (match.status === "CANCELLED_OR_DECLINED") {
        return { match, alreadyDeclined: true };
      }
      if (!PENDING_PEER_STATUSES.has(String(match.status || "").toUpperCase())) {
        throw new ConflictError(`Cannot decline a match with status ${match.status}.`);
      }

      const [challenger] = await tx
        .select()
        .from(athleteProfiles)
        .where(eq(athleteProfiles.id, match.challengerId))
        .limit(1);
      const [opponent] = await tx
        .select()
        .from(athleteProfiles)
        .where(eq(athleteProfiles.id, match.opponentId))
        .limit(1);
      const isParticipant =
        challenger?.userId === actorUserId || opponent?.userId === actorUserId;
      if (!isParticipant) {
        throw new ForbiddenError("Only a match participant may decline or cancel this proposal.");
      }

      const [updated] = await tx
        .update(matches)
        .set({
          status: "CANCELLED_OR_DECLINED",
          awaitingActionByUserId: null,
          updatedAt: new Date(),
        })
        .where(eq(matches.id, matchId))
        .returning();

      const otherUserId =
        challenger?.userId === actorUserId ? opponent?.userId : challenger?.userId;
      const actorName =
        challenger?.userId === actorUserId
          ? challenger?.displayName
          : opponent?.displayName;
      if (otherUserId) {
        try {
          await tx.insert(notifications).values({
            userId: otherUserId,
            title: "Peer Match Cancelled",
            content: `${actorName || "Your opponent"} declined/cancelled the pending peer match (${match.scoreLine}). Zero ELO change.`,
            priority: "NORMAL",
            category: "PEER_MATCH_DECLINED",
            status: "UNREAD",
            metadata: {
              matchId: match.id,
              verificationTier: PEER_VERIFICATION_TIER,
              arm: match.arm,
              scoreLine: match.scoreLine,
            },
            deliveryReceipts: { in_app: "DELIVERED" },
            retryCount: 0,
            maxRetries: 3,
          });
        } catch (_) {}
      }

      return { match: updated, alreadyDeclined: false };
    });
  }
}
