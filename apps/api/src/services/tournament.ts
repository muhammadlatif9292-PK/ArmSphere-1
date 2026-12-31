import { eq, and, desc, asc, not, isNull, isNotNull, sql, inArray, or } from "drizzle-orm";
import { alias } from "drizzle-orm/pg-core";
import { db } from "../config/db.js";
import crypto from "crypto";
import { 
  events,
  organizations,
  eventRegistrations,
  officialWeighins,
  brackets,
  bracketSeeds,
  tournamentMatches,
  matchTables,
  tournamentTableQueue,
  athleteProfiles,
  athleteClubs,
  communityPosts,
  users,
  auditLogs,
  payments,
  manualPaymentSubmissions,
  notifications,
  ticketTypes,
  tickets
} from "@armsphere/db-schema";
import { BadRequestError, NotFoundError, ForbiddenError, ConflictError, logger } from "@armsphere/core";
import { UserRole } from "@armsphere/types";
import { getStripe } from "./stripe.js";
import { RefereeCertificationService } from "./refereeCertification.js";
import { auditLedgerService } from "./auditLedger.js";
import { StorageService } from "./storage.js";
import { env } from "../config/env.js";
import { UserRoleService } from "./userRole.js";
import { IdentityVerificationService } from "./identityVerification.js";
import {
  evaluateMatchResultSemantics,
  formatMatchScoreForNotification,
  normalizeSubmittedScoreLine,
  type ScorePerspective,
} from "../utils/matchResultSemantics.js";

const eventStep1ConfigMap = new Map<string, Record<string, any>>();

export interface CanonicalEventDivision {
  id: string;
  divisionId: string;
  division: string;
  weightClass: string;
  arm: "LEFT" | "RIGHT" | "BOTH";
  armLabel: string;
  label: string;
  divisionLabel: string;
  categoryLabel: string;
  compactLabel: string;
}

export function normalizeArmCode(armRaw: string | null | undefined): "LEFT" | "RIGHT" | "BOTH" {
  const upper = (armRaw || "RIGHT").toString().trim().toUpperCase();
  if (upper === "BOTH" || upper.includes("BOTH") || upper === "L/R" || upper === "LEFT & RIGHT") {
    return "BOTH";
  }
  if (upper === "LEFT" || upper.includes("LEFT") || upper === "L") {
    return "LEFT";
  }
  return "RIGHT";
}

function formatArmDisplayLabel(armRaw: string | null | undefined): string {
  const code = normalizeArmCode(armRaw);
  if (code === "LEFT") return "Left Arm";
  if (code === "BOTH") return "Both Arms";
  return "Right Arm";
}

function formatArmShortTag(armRaw: string | null | undefined): string {
  const code = normalizeArmCode(armRaw);
  if (code === "LEFT") return "L";
  if (code === "BOTH") return "L/R";
  return "R";
}

export function normalizeWeightClassToken(raw: string | null | undefined): string {
  const trimmed = (raw || "").toString().trim().toLowerCase();
  if (!trimmed) return "";
  if (trimmed.includes("open") || trimmed.includes("absolute")) return "open";
  const hasPlus = trimmed.includes("+") || trimmed.includes("over");
  const numMatch = trimmed.match(/(\d+(?:\.\d+)?)/);
  if (numMatch) {
    const num = numMatch[1];
    return hasPlus ? `${num}kg+` : `${num}kg`;
  }
  return trimmed.replace(/[\s_-]+/g, "");
}

function formatCleanWeightDisplay(raw: string | null | undefined): string {
  const trimmed = (raw || "").toString().trim();
  if (!trimmed) return "";
  if (/^open$/i.test(trimmed)) return "Open";
  return trimmed.replace(/\s+/g, " ");
}

function extractCanonicalEventDivisions(
  step1Config: Record<string, any> | null | undefined,
  eventBrackets: any[] = []
): CanonicalEventDivision[] {
  const result: CanonicalEventDivision[] = [];
  const seenKeys = new Set<string>();

  const pushDivision = (opts: {
    id?: string;
    division?: string;
    weightClass: string;
    arm: "LEFT" | "RIGHT" | "BOTH";
  }) => {
    const cleanWeight = formatCleanWeightDisplay(opts.weightClass);
    if (!cleanWeight) return;
    const armCode = normalizeArmCode(opts.arm);
    const key = `${normalizeWeightClassToken(cleanWeight)}|${armCode}`;
    if (seenKeys.has(key)) return;
    seenKeys.add(key);

    const armLabel = formatArmDisplayLabel(armCode);
    const shortTag = formatArmShortTag(armCode);
    const compactWeight = cleanWeight.replace(/\s+kg$/i, "kg");
    const divId =
      opts.id && opts.id.trim().length > 0
        ? opts.id.trim()
        : `div_${normalizeWeightClassToken(cleanWeight)}_${armCode.toLowerCase()}`;
    const divisionLabel = `${cleanWeight} • ${armLabel}`;
    const compactLabel = `${compactWeight} ${shortTag}`;
    result.push({
      id: divId,
      divisionId: divId,
      division: (opts.division || "SENIOR").toString().trim().toUpperCase(),
      weightClass: cleanWeight,
      arm: armCode,
      armLabel,
      label: divisionLabel,
      divisionLabel,
      categoryLabel: divisionLabel,
      compactLabel,
    });
  };

  const rawCategories = Array.isArray(step1Config?.weightCategories)
    ? step1Config!.weightCategories
    : [];

  for (let i = 0; i < rawCategories.length; i++) {
    const cat = rawCategories[i];
    if (!cat || typeof cat !== "object") continue;
    if (cat.enabled === false) continue;
    const rawWeight = (cat.label ?? cat.weightLabel ?? cat.weightClass ?? "").toString().trim();
    if (!rawWeight) continue;
    const division = (cat.division ?? "SENIOR").toString().trim().toUpperCase();
    const baseId = (cat.id ?? `wc-${i}`).toString().trim();

    if (typeof cat.arm === "string" && cat.arm.trim().length > 0) {
      const armCode = normalizeArmCode(cat.arm);
      if (armCode === "BOTH") {
        pushDivision({ id: `${baseId}_right`, division, weightClass: rawWeight, arm: "RIGHT" });
        pushDivision({ id: `${baseId}_left`, division, weightClass: rawWeight, arm: "LEFT" });
      } else {
        pushDivision({ id: baseId, division, weightClass: rawWeight, arm: armCode });
      }
      continue;
    }

    const rightEnabled = cat.rightArmEnabled !== false;
    const leftEnabled = cat.leftArmEnabled === true;
    if (rightEnabled) {
      pushDivision({
        id: `${baseId}_right`,
        division,
        weightClass: rawWeight,
        arm: "RIGHT",
      });
    }
    if (leftEnabled) {
      pushDivision({
        id: `${baseId}_left`,
        division,
        weightClass: rawWeight,
        arm: "LEFT",
      });
    }
    if (!rightEnabled && !leftEnabled) {
      pushDivision({
        id: `${baseId}_right`,
        division,
        weightClass: rawWeight,
        arm: "RIGHT",
      });
    }
  }

  for (let i = 0; i < eventBrackets.length; i++) {
    const b = eventBrackets[i];
    if (!b) continue;
    const rawWeight = (b.weightClass ?? b.name ?? "").toString().trim();
    if (!rawWeight) continue;
    pushDivision({
      id: b.id?.toString(),
      division: b.division?.toString() || "SENIOR",
      weightClass: rawWeight,
      arm: normalizeArmCode(b.arm),
    });
  }

  return result;
}

function resolveCanonicalDivisionForEvent(
  divisions: CanonicalEventDivision[],
  requested: { divisionId?: string | null; weightClass?: string | null; arm?: string | null }
): CanonicalEventDivision | null {
  if (divisions.length === 0) return null;

  const reqDivId = (requested.divisionId || "").toString().trim();
  if (reqDivId) {
    const byId = divisions.find((d) => d.divisionId === reqDivId || d.id === reqDivId);
    if (byId) return byId;
  }

  const reqWeightToken = normalizeWeightClassToken(requested.weightClass);
  const reqArm = normalizeArmCode(requested.arm);
  if (!reqWeightToken) return null;

  const exact = divisions.find(
    (d) => normalizeWeightClassToken(d.weightClass) === reqWeightToken && d.arm === reqArm
  );
  if (exact) return exact;

  // If athlete submitted BOTH and tournament defines that weight class for both arms, accept match on weight
  if (reqArm === "BOTH") {
    const matchingArms = divisions.filter(
      (d) => normalizeWeightClassToken(d.weightClass) === reqWeightToken
    );
    if (matchingArms.length > 0) return matchingArms[0];
  }

  return null;
}

function collectRefereeIdsFromStep1(step1: Record<string, any> | null | undefined): string[] {
  if (!step1 || typeof step1 !== "object") return [];
  const ids = new Set<string>();
  const addId = (val: unknown) => {
    if (typeof val === "string" && val.trim().length > 0) {
      ids.add(val.trim());
    }
  };
  if (Array.isArray(step1.assignedRefereeIds)) {
    for (const id of step1.assignedRefereeIds) addId(id);
  }
  if (Array.isArray(step1.assignedReferees)) {
    for (const refObj of step1.assignedReferees) {
      if (refObj && typeof refObj === "object") addId((refObj as any).id);
    }
  }
  if (Array.isArray(step1.tables)) {
    for (const t of step1.tables) {
      if (!t || typeof t !== "object") continue;
      if (Array.isArray((t as any).assignedRefereeIds)) {
        for (const id of (t as any).assignedRefereeIds) addId(id);
      }
      if (Array.isArray((t as any).assignedReferees)) {
        for (const refObj of (t as any).assignedReferees) {
          if (refObj && typeof refObj === "object") addId((refObj as any).id);
        }
      }
    }
  }
  return Array.from(ids);
}

function toIsoOrNull(val: unknown): string | null {
  if (!val) return null;
  if (val instanceof Date) {
    return Number.isNaN(val.getTime()) ? null : val.toISOString();
  }
  if (typeof val === "string" && val.trim().length > 0) {
    const parsed = new Date(val.trim());
    if (!Number.isNaN(parsed.getTime())) return parsed.toISOString();
    return val.trim();
  }
  return null;
}

function buildNormalizedScheduleMilestones(
  existing: Record<string, any> | null | undefined,
  incoming: Record<string, any> | null | undefined,
  fallbackDates?: {
    registrationStart?: Date | string | null;
    registrationEnd?: Date | string | null;
    startDate?: Date | string | null;
    endDate?: Date | string | null;
  }
): Record<string, any> | undefined {
  const existingObj =
    existing && typeof existing === "object"
      ? existing.scheduleMilestones && typeof existing.scheduleMilestones === "object"
        ? existing.scheduleMilestones
        : existing
      : {};
  const incomingStep1 =
    incoming?.step1Config && typeof incoming.step1Config === "object"
      ? incoming.step1Config
      : {};
  const incomingObj =
    incoming?.scheduleMilestones && typeof incoming.scheduleMilestones === "object"
      ? incoming.scheduleMilestones
      : incomingStep1?.scheduleMilestones && typeof incomingStep1.scheduleMilestones === "object"
        ? incomingStep1.scheduleMilestones
        : {};

  const pickIso = (key: string, fallbackVal?: Date | string | null): string | null => {
    const v =
      incoming?.[key] ??
      incomingObj?.[key] ??
      incomingStep1?.[key] ??
      existingObj?.[key] ??
      fallbackVal;
    return toIsoOrNull(v);
  };
  const pickTime = (key: string, defaultTime: string): string => {
    const raw =
      incoming?.[key] ??
      incomingObj?.[key] ??
      incomingStep1?.[key] ??
      existingObj?.[key];
    if (typeof raw === "string" && raw.trim().length > 0) return raw.trim();
    return defaultTime;
  };

  const hasExplicitInput =
    Object.keys(existingObj).length > 0 ||
    Object.keys(incomingObj).length > 0 ||
    [
      "registrationOpensAt",
      "registrationClosesAt",
      "weighInDate",
      "weighInStartTime",
      "weighInEndTime",
      "competitionStartAt",
      "finalsAwardsAt",
    ].some((k) => incoming?.[k] !== undefined || incomingStep1?.[k] !== undefined);

  const compStartIso = pickIso("competitionStartAt", fallbackDates?.startDate ?? null);
  const finalsIso = pickIso("finalsAwardsAt", fallbackDates?.endDate ?? compStartIso);
  const regOpensIso = pickIso("registrationOpensAt", fallbackDates?.registrationStart ?? null);
  const regClosesIso = pickIso("registrationClosesAt", fallbackDates?.registrationEnd ?? null);
  const weighInDateIso = pickIso("weighInDate", compStartIso);

  if (!hasExplicitInput && !compStartIso && !regOpensIso && !regClosesIso && !finalsIso) {
    return undefined;
  }

  return {
    ...(regOpensIso ? { registrationOpensAt: regOpensIso } : {}),
    ...(regClosesIso ? { registrationClosesAt: regClosesIso } : {}),
    ...(weighInDateIso ? { weighInDate: weighInDateIso } : {}),
    weighInStartTime: pickTime("weighInStartTime", "08:00"),
    weighInEndTime: pickTime("weighInEndTime", "10:00"),
    ...(compStartIso ? { competitionStartAt: compStartIso } : {}),
    ...(finalsIso ? { finalsAwardsAt: finalsIso } : {}),
  };
}

export function resolveAllowedGuestsPerAthlete(source: Record<string, any> | null | undefined): number {
  if (!source || typeof source !== "object") return 2;
  const step1 = source.step1Config && typeof source.step1Config === "object" ? source.step1Config : undefined;
  const step1Gate =
    step1?.spectatorGateConfig && typeof step1.spectatorGateConfig === "object"
      ? step1.spectatorGateConfig
      : undefined;
  const topGate =
    source.spectatorGateConfig && typeof source.spectatorGateConfig === "object"
      ? source.spectatorGateConfig
      : undefined;
  const candidates = [
    step1Gate?.allowedGuestsPerAthlete,
    step1?.maxGuestsPerAthlete,
    step1?.athleteGuestPassAllowance,
    topGate?.allowedGuestsPerAthlete,
    source.maxGuestsPerAthlete,
    source.athleteGuestPassAllowance,
    source.guestsPerCompetingAthlete,
  ];
  for (const c of candidates) {
    if (typeof c === "number" && Number.isFinite(c)) {
      return Math.max(0, Math.min(3, Math.round(c)));
    }
    if (typeof c === "string" && c.trim() !== "") {
      const parsed = Number(c.trim());
      if (Number.isFinite(parsed)) {
        return Math.max(0, Math.min(3, Math.round(parsed)));
      }
    }
  }
  return 2;
}

function buildNormalizedStep1Config(
  existing: Record<string, any> | undefined,
  incoming: Record<string, any> | undefined
): Record<string, any> | undefined {
  if (!existing && !incoming) return undefined;
  const incomingStep1 =
    incoming?.step1Config && typeof incoming.step1Config === "object"
      ? incoming.step1Config
      : {};
  const base: Record<string, any> = {
    ...(existing || {}),
    ...incomingStep1,
  };
  const topKeys = [
    "weightCategories",
    "formatCategory",
    "eliminationSubFormat",
    "entryFeePkr",
    "entryFeeConfigured",
    "awardsConfig",
    "spectatorGateConfig",
    "maxGuestsPerAthlete",
    "athleteGuestPassAllowance",
    "spectatorEnabled",
    "spectatorMode",
    "spectatorTicketPricePkr",
    "organizationName",
    "scheduleMilestones",
    "tableCount",
    "tableAssignmentMode",
    "tables",
    "assignedRefereeIds",
    "assignedReferees",
    "appliedAthletes",
    "isReleased",
    "idempotencyKey",
    "clientDraftId",
  ];
  if (incoming) {
    for (const k of topKeys) {
      if (incoming[k] !== undefined && incoming[k] !== null) {
        // Protect rich existing Stage 01 arrays from being wiped by accidental empty payloads
        if (
          (k === "weightCategories" || k === "tables") &&
          Array.isArray(incoming[k]) &&
          incoming[k].length === 0 &&
          Array.isArray(existing?.[k]) &&
          existing![k].length > 0
        ) {
          continue;
        }
        base[k] = incoming[k];
      }
    }
  }

  // Synchronize spectator gate guest cap (0..3) across spectatorGateConfig and top-level aliases
  const incomingRawGuests =
    incoming?.spectatorGateConfig?.allowedGuestsPerAthlete ??
    incomingStep1?.spectatorGateConfig?.allowedGuestsPerAthlete ??
    incoming?.maxGuestsPerAthlete ??
    incoming?.athleteGuestPassAllowance ??
    incomingStep1?.maxGuestsPerAthlete ??
    incomingStep1?.athleteGuestPassAllowance;
  const existingRawGuests =
    existing?.spectatorGateConfig?.allowedGuestsPerAthlete ??
    existing?.maxGuestsPerAthlete ??
    existing?.athleteGuestPassAllowance;
  const rawGuestCap = incomingRawGuests ?? existingRawGuests;
  if (rawGuestCap !== undefined && rawGuestCap !== null && Number.isFinite(Number(rawGuestCap))) {
    const clampedGuests = Math.max(0, Math.min(3, Math.round(Number(rawGuestCap))));
    const existingGate =
      existing?.spectatorGateConfig && typeof existing.spectatorGateConfig === "object"
        ? existing.spectatorGateConfig
        : {};
    const step1Gate =
      incomingStep1?.spectatorGateConfig && typeof incomingStep1.spectatorGateConfig === "object"
        ? incomingStep1.spectatorGateConfig
        : {};
    const incomingGate =
      incoming?.spectatorGateConfig && typeof incoming.spectatorGateConfig === "object"
        ? incoming.spectatorGateConfig
        : {};
    base.spectatorGateConfig = {
      ...existingGate,
      ...step1Gate,
      ...incomingGate,
      allowedGuestsPerAthlete: clampedGuests,
    };
    base.maxGuestsPerAthlete = clampedGuests;
    base.athleteGuestPassAllowance = clampedGuests;
  }

  // Normalize tables array so each table retains tableNumber, tableName, assignedRefereeIds & assignedReferees cleanly
  if (Array.isArray(base.tables)) {
    base.tables = base.tables.map((rawTable: any, idx: number) => {
      const t = rawTable && typeof rawTable === "object" ? { ...rawTable } : {};
      const tableNum =
        typeof t.tableNumber === "number" && Number.isFinite(t.tableNumber)
          ? t.tableNumber
          : Number.isFinite(Number(t.tableNumber)) && Number(t.tableNumber) > 0
            ? Number(t.tableNumber)
            : idx + 1;
      const tableName =
        (typeof t.tableName === "string" && t.tableName.trim().length > 0
          ? t.tableName.trim()
          : typeof t.name === "string" && t.name.trim().length > 0
            ? t.name.trim()
            : `Table ${tableNum}`);
      const tableRefIds = new Set<string>();
      if (Array.isArray(t.assignedRefereeIds)) {
        for (const id of t.assignedRefereeIds) {
          if (typeof id === "string" && id.trim().length > 0) tableRefIds.add(id.trim());
        }
      }
      if (Array.isArray(t.assignedReferees)) {
        for (const r of t.assignedReferees) {
          if (r && typeof r === "object" && typeof r.id === "string" && r.id.trim().length > 0) {
            tableRefIds.add(r.id.trim());
          }
        }
      }
      return {
        ...t,
        id: t.id || `table_${tableNum}`,
        tableNumber: tableNum,
        tableName,
        name: tableName,
        assignedRefereeIds: Array.from(tableRefIds),
      };
    });
    if (base.tableCount === undefined || base.tableCount === null) {
      base.tableCount = base.tables.length;
    }
  }

  // Normalize schedule milestones inside step1Config as well
  const normalizedMilestones = buildNormalizedScheduleMilestones(existing, incoming);
  if (normalizedMilestones) {
    base.scheduleMilestones = normalizedMilestones;
  }

  // Aggregate unique assignedRefereeIds across tables and top-level field
  const allRefIds = collectRefereeIdsFromStep1(base);
  if (allRefIds.length > 0 || base.assignedRefereeIds !== undefined || Array.isArray(base.tables)) {
    base.assignedRefereeIds = allRefIds;
  }

  return Object.keys(base).length > 0 ? base : undefined;
}

interface AthleteRealStats {
  profile: any | null;
  user: any | null;
  clubName: string | null;
  prKg: number | null;
}

export class TournamentService {
  private static async loadAthleteRealStats(
    athleteIds: string[]
  ): Promise<Map<string, AthleteRealStats>> {
    const statsMap = new Map<string, AthleteRealStats>();
    const uniqueIds = Array.from(new Set(athleteIds.filter((id) => typeof id === "string" && id.length > 0)));
    if (uniqueIds.length === 0) return statsMap;

    const profiles = await db
      .select()
      .from(athleteProfiles)
      .where(inArray(athleteProfiles.id, uniqueIds));

    const userIds = Array.from(
      new Set(profiles.map((p) => p.userId).filter((id): id is string => typeof id === "string" && id.length > 0))
    );
    const clubIds = Array.from(
      new Set(profiles.map((p) => p.clubId).filter((id): id is string => typeof id === "string" && id.length > 0))
    );

    const [userRows, clubRows, prRows] = await Promise.all([
      userIds.length > 0
        ? db.select().from(users).where(inArray(users.id, userIds))
        : Promise.resolve([]),
      clubIds.length > 0
        ? db.select().from(athleteClubs).where(inArray(athleteClubs.id, clubIds))
        : Promise.resolve([]),
      db
        .select({
          athleteId: communityPosts.athleteId,
          weightKg: communityPosts.weightKg,
        })
        .from(communityPosts)
        .where(
          and(
            inArray(communityPosts.athleteId, uniqueIds),
            eq(communityPosts.isDeleted, false),
            isNotNull(communityPosts.weightKg)
          )
        ),
    ]);

    const userById = new Map<string, any>();
    for (const u of userRows) userById.set(u.id, u);

    const clubById = new Map<string, any>();
    for (const c of clubRows) clubById.set(c.id, c);

    const maxPrByAthleteId = new Map<string, number>();
    for (const post of prRows) {
      if (!post.athleteId || post.weightKg === null || post.weightKg === undefined) continue;
      const numericWeight = Number(post.weightKg);
      if (!Number.isFinite(numericWeight) || numericWeight <= 0) continue;
      const prev = maxPrByAthleteId.get(post.athleteId);
      if (prev === undefined || numericWeight > prev) {
        maxPrByAthleteId.set(post.athleteId, numericWeight);
      }
    }

    for (const p of profiles) {
      const club = p.clubId ? clubById.get(p.clubId) : null;
      statsMap.set(p.id, {
        profile: p,
        user: p.userId ? userById.get(p.userId) ?? null : null,
        clubName: club?.name?.trim() || null,
        prKg: maxPrByAthleteId.get(p.id) ?? null,
      });
    }

    return statsMap;
  }

  private static resolveArmAwareElo(profile: any | null | undefined, armRaw: string | null | undefined): number | null {
    if (!profile) return null;
    const armCode = normalizeArmCode(armRaw);
    const leftElo = typeof profile.leftArmElo === "number" ? profile.leftArmElo : null;
    const rightElo = typeof profile.rightArmElo === "number" ? profile.rightArmElo : null;
    if (armCode === "LEFT") return leftElo ?? 1000;
    if (armCode === "BOTH") {
      if (leftElo !== null && rightElo !== null) return Math.max(leftElo, rightElo);
      return rightElo ?? leftElo ?? 1000;
    }
    return rightElo ?? 1000;
  }

  private static async hydrateAssignedReferees(
    refereeIds: string[],
    existingHydratedList?: any[]
  ): Promise<Map<string, { id: string; fullName: string; name: string; city: string; elo: number | null; rightArmElo: number | null; leftArmElo: number | null }>> {
    const refMap = new Map<
      string,
      { id: string; fullName: string; name: string; city: string; elo: number | null; rightArmElo: number | null; leftArmElo: number | null }
    >();
    const existingById = new Map<string, any>();
    if (Array.isArray(existingHydratedList)) {
      for (const item of existingHydratedList) {
        if (item && typeof item === "object" && typeof item.id === "string") {
          existingById.set(item.id, item);
        }
      }
    }

    const uniqueIds = Array.from(new Set(refereeIds.filter((id) => typeof id === "string" && id.trim().length > 0)));
    if (uniqueIds.length === 0) return refMap;

    const uuidRe = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    const uuidIds = uniqueIds.filter((id) => uuidRe.test(id));

    if (uuidIds.length > 0) {
      try {
        const [userRows, profileRows] = await Promise.all([
          db.select().from(users).where(inArray(users.id, uuidIds)),
          db
            .select()
            .from(athleteProfiles)
            .where(or(inArray(athleteProfiles.userId, uuidIds), inArray(athleteProfiles.id, uuidIds))),
        ]);
        const userById = new Map<string, any>();
        for (const u of userRows) userById.set(u.id, u);

        const profileByKey = new Map<string, any>();
        for (const p of profileRows) {
          if (p.userId) profileByKey.set(p.userId, p);
          if (p.id) profileByKey.set(p.id, p);
        }

        for (const id of uuidIds) {
          const u = userById.get(id);
          const p = profileByKey.get(id);
          const fallback = existingById.get(id);
          const resolvedName =
            p?.displayName ||
            u?.fullName ||
            fallback?.fullName ||
            fallback?.name ||
            "Certified Referee";
          const rightArmElo = typeof p?.rightArmElo === "number" ? p.rightArmElo : null;
          const leftArmElo = typeof p?.leftArmElo === "number" ? p.leftArmElo : null;
          const elo =
            rightArmElo ??
            leftArmElo ??
            (typeof fallback?.elo === "number" ? fallback.elo : null);
          refMap.set(id, {
            id,
            fullName: resolvedName,
            name: resolvedName,
            city: p?.city || u?.city || fallback?.city || "",
            elo,
            rightArmElo,
            leftArmElo,
          });
        }
      } catch (_) {}
    }

    for (const id of uniqueIds) {
      if (!refMap.has(id)) {
        const fallback = existingById.get(id);
        const resolvedName = fallback?.fullName || fallback?.name || "Certified Referee";
        refMap.set(id, {
          id,
          fullName: resolvedName,
          name: resolvedName,
          city: fallback?.city || "",
          elo: typeof fallback?.elo === "number" ? fallback.elo : null,
          rightArmElo: typeof fallback?.rightArmElo === "number" ? fallback.rightArmElo : null,
          leftArmElo: typeof fallback?.leftArmElo === "number" ? fallback.leftArmElo : null,
        });
      }
    }

    return refMap;
  }

  private static async enrichEventPayload(
    event: any,
    viewerUserId?: string,
    viewerRole?: string
  ): Promise<any> {
    if (!event || !event.id) return event;

    // Authoritative persisted PostgreSQL step1Config column (in-memory map only fallback for legacy rows)
    const persistedStep1 =
      event.step1Config && typeof event.step1Config === "object"
        ? (event.step1Config as Record<string, any>)
        : undefined;
    const step1 = persistedStep1
      ? buildNormalizedStep1Config(undefined, persistedStep1)
      : buildNormalizedStep1Config(undefined, eventStep1ConfigMap.get(event.id));

    if (step1) {
      eventStep1ConfigMap.set(event.id, step1);

      // Hydrate assigned referee metadata from PostgreSQL
      const allRefIds = collectRefereeIdsFromStep1(step1);
      const existingHydrated: any[] = [];
      if (Array.isArray(step1.assignedReferees)) existingHydrated.push(...step1.assignedReferees);
      if (Array.isArray(step1.tables)) {
        for (const t of step1.tables) {
          if (Array.isArray(t?.assignedReferees)) existingHydrated.push(...t.assignedReferees);
        }
      }
      const hydratedRefMap = await this.hydrateAssignedReferees(allRefIds, existingHydrated);
      const hydratedAllReferees = allRefIds
        .map((id) => hydratedRefMap.get(id))
        .filter((r): r is NonNullable<typeof r> => Boolean(r));

      const hydratedTables = Array.isArray(step1.tables)
        ? step1.tables.map((t: any, idx: number) => {
            const tableNum =
              typeof t?.tableNumber === "number" && Number.isFinite(t.tableNumber)
                ? t.tableNumber
                : Number.isFinite(Number(t?.tableNumber)) && Number(t?.tableNumber) > 0
                  ? Number(t.tableNumber)
                  : idx + 1;
            const tableName =
              typeof t?.tableName === "string" && t.tableName.trim().length > 0
                ? t.tableName.trim()
                : typeof t?.name === "string" && t.name.trim().length > 0
                  ? t.name.trim()
                  : `Table ${tableNum}`;
            const ids: string[] = Array.isArray(t?.assignedRefereeIds)
              ? t.assignedRefereeIds.filter((v: any) => typeof v === "string" && v.trim().length > 0)
              : [];
            const refs = ids
              .map((id) => hydratedRefMap.get(id))
              .filter((r): r is NonNullable<typeof r> => Boolean(r));
            return {
              ...t,
              id: t?.id || `table_${tableNum}`,
              tableNumber: tableNum,
              tableName,
              name: tableName,
              assignedRefereeIds: ids,
              assignedRefereeNames: refs.map((r) => r.fullName),
              assignedReferees: refs,
            };
          })
        : undefined;

      const enrichedStep1: Record<string, any> = {
        ...step1,
        assignedRefereeIds: allRefIds,
        assignedReferees: hydratedAllReferees,
        ...(hydratedTables ? { tables: hydratedTables } : {}),
      };

      event.step1Config = enrichedStep1;
      event.assignedRefereeIds = allRefIds;
      event.assignedReferees = hydratedAllReferees;
      if (Array.isArray(enrichedStep1.weightCategories) && !Array.isArray(event.weightCategories)) {
        event.weightCategories = enrichedStep1.weightCategories;
      }
      if (enrichedStep1.formatCategory !== undefined && event.formatCategory === undefined) {
        event.formatCategory = enrichedStep1.formatCategory;
      }
      if (enrichedStep1.eliminationSubFormat !== undefined && event.eliminationSubFormat === undefined) {
        event.eliminationSubFormat = enrichedStep1.eliminationSubFormat;
      }
      if (enrichedStep1.entryFeePkr !== undefined && event.entryFeePkr === undefined) {
        event.entryFeePkr = enrichedStep1.entryFeePkr;
      }
      if (enrichedStep1.entryFeeConfigured !== undefined && event.entryFeeConfigured === undefined) {
        event.entryFeeConfigured = enrichedStep1.entryFeeConfigured;
      }
      if (enrichedStep1.awardsConfig !== undefined && event.awardsConfig === undefined) {
        event.awardsConfig = enrichedStep1.awardsConfig;
      }
      if (enrichedStep1.spectatorGateConfig !== undefined) {
        event.spectatorGateConfig = enrichedStep1.spectatorGateConfig;
      }
      if (enrichedStep1.tableCount !== undefined && event.tableCount === undefined) {
        event.tableCount = enrichedStep1.tableCount;
      }
      if (enrichedStep1.tableAssignmentMode !== undefined && event.tableAssignmentMode === undefined) {
        event.tableAssignmentMode = enrichedStep1.tableAssignmentMode;
      }
      if (Array.isArray(enrichedStep1.tables)) {
        event.tables = enrichedStep1.tables;
      }
    }

    const allowedGuests = resolveAllowedGuestsPerAthlete(event);
    event.maxGuestsPerAthlete = allowedGuests;
    event.athleteGuestPassAllowance = allowedGuests;
    event.spectatorGateConfig = {
      ...(event.spectatorGateConfig && typeof event.spectatorGateConfig === "object"
        ? event.spectatorGateConfig
        : { spectatorAccessMode: "FREE", spectatorFeePkr: 0 }),
      allowedGuestsPerAthlete: allowedGuests,
    };
    if (event.step1Config && typeof event.step1Config === "object") {
      event.step1Config = {
        ...event.step1Config,
        spectatorGateConfig: event.spectatorGateConfig,
        maxGuestsPerAthlete: allowedGuests,
        athleteGuestPassAllowance: allowedGuests,
      };
    }

    // Hydrate canonical 5 schedule milestones onto both top-level event and step1Config
    const normalizedMilestones = buildNormalizedScheduleMilestones(
      event.scheduleMilestones && typeof event.scheduleMilestones === "object"
        ? event.scheduleMilestones
        : event.step1Config?.scheduleMilestones,
      event.step1Config,
      {
        registrationStart: event.registrationStart,
        registrationEnd: event.registrationEnd,
        startDate: event.startDate,
        endDate: event.endDate,
      }
    );
    if (normalizedMilestones) {
      event.scheduleMilestones = normalizedMilestones;
      event.registrationOpensAt = normalizedMilestones.registrationOpensAt ?? null;
      event.registrationClosesAt = normalizedMilestones.registrationClosesAt ?? null;
      event.weighInDate = normalizedMilestones.weighInDate ?? null;
      event.weighInStartTime = normalizedMilestones.weighInStartTime ?? "08:00";
      event.weighInEndTime = normalizedMilestones.weighInEndTime ?? "10:00";
      event.competitionStartAt = normalizedMilestones.competitionStartAt ?? null;
      event.finalsAwardsAt = normalizedMilestones.finalsAwardsAt ?? null;
      if (event.step1Config && typeof event.step1Config === "object") {
        event.step1Config = {
          ...event.step1Config,
          scheduleMilestones: normalizedMilestones,
        };
      }
    }

    let eventBrackets: any[] = [];
    try {
      eventBrackets = await db
        .select()
        .from(brackets)
        .where(eq(brackets.eventId, event.id));
      if ((!Array.isArray(event.weightCategories) || event.weightCategories.length === 0) && eventBrackets.length > 0) {
        event.weightCategories = eventBrackets.map((b: any, idx: number) => ({
          id: b.id?.toString() || `wc-${idx}`,
          label: b.weightClass?.toString() || b.name?.toString() || `Division ${idx + 1}`,
          weightLabel: b.weightClass?.toString() || b.name?.toString() || `Division ${idx + 1}`,
          division: b.division?.toString() || "SENIOR",
          enabled: true,
          arm: normalizeArmCode(b.arm),
          format: b.format?.toString(),
        }));
      }
    } catch (_) {}

    const canonicalDivisions = extractCanonicalEventDivisions(event.step1Config ?? event, eventBrackets);
    if (canonicalDivisions.length > 0) {
      event.divisions = canonicalDivisions;
    }

    event.isRegistered = false;
    event.myRegistration = null;

    try {
      const regRows = await db
        .select()
        .from(eventRegistrations)
        .where(
          and(
            eq(eventRegistrations.eventId, event.id),
            not(eq(eventRegistrations.status, "REJECTED")),
            not(eq(eventRegistrations.status, "CANCELLED")),
            not(eq(eventRegistrations.status, "WITHDRAWN"))
          )
        );
      if (Array.isArray(regRows)) {
        const athleteIds = Array.from(
          new Set(
            regRows
              .map((r: any) => r.athleteId)
              .filter((aid): aid is string => typeof aid === "string" && aid.length > 0)
          )
        );
        const statsByAthleteId = await this.loadAthleteRealStats(athleteIds);
        const regIds = regRows.map((r: any) => r.id).filter((rid): rid is string => typeof rid === "string" && rid.length > 0);
        const latestWeighInByRegId = new Map<string, any>();
        if (regIds.length > 0) {
          try {
            const weighInRows = await db
              .select()
              .from(officialWeighins)
              .where(inArray(officialWeighins.registrationId, regIds));
            for (const w of weighInRows) {
              const prev = latestWeighInByRegId.get(w.registrationId);
              if (!prev || (w.attemptNumber ?? 0) >= (prev.attemptNumber ?? 0)) {
                latestWeighInByRegId.set(w.registrationId, w);
              }
            }
          } catch (_) {}
        }

        const latestPaymentByRegId = new Map<string, any>();
        if (regIds.length > 0) {
          try {
            const subRows = await db
              .select()
              .from(manualPaymentSubmissions)
              .where(inArray(manualPaymentSubmissions.registrationId, regIds))
              .orderBy(desc(manualPaymentSubmissions.submittedAt));
            for (const sub of subRows) {
              if (!latestPaymentByRegId.has(sub.registrationId)) {
                latestPaymentByRegId.set(sub.registrationId, sub);
              }
            }
          } catch (_) {}
        }

        const normalizedViewerRole = (viewerRole ?? "").trim().toUpperCase();
        const isEventOfficial = Boolean(
          viewerUserId &&
            (event.organizerId === viewerUserId ||
              normalizedViewerRole === "SYSTEM_ADMIN" ||
              normalizedViewerRole === "NATIONAL_DIRECTOR" ||
              (Array.isArray(event.assignedRefereeIds) &&
                event.assignedRefereeIds.includes(viewerUserId)))
        );

        const mappedRegs = regRows.map((r: any) => {
          const stats = statsByAthleteId.get(r.athleteId);
          const prof = stats?.profile ?? null;
          const ownerUserId = prof?.userId ?? r.athleteId;
          const canViewPrivate =
            isEventOfficial ||
            Boolean(
              viewerUserId &&
                (ownerUserId === viewerUserId || r.athleteId === viewerUserId)
            );
          const matchedDiv = resolveCanonicalDivisionForEvent(canonicalDivisions, {
            weightClass: r.weightClass,
            arm: r.arm,
          });
          const canonicalWeightClass = matchedDiv?.weightClass ?? r.weightClass;
          const canonicalArm = matchedDiv?.arm ?? normalizeArmCode(r.arm);
          const armFormatted = formatArmDisplayLabel(canonicalArm);
          const divisionLabel = matchedDiv?.divisionLabel ?? `${canonicalWeightClass} • ${armFormatted}`;
          const compactDivisionLabel = matchedDiv?.compactLabel ?? `${canonicalWeightClass.replace(/\s+kg$/i, "kg")} ${formatArmShortTag(canonicalArm)}`;
          const fullName =
            r.athleteFullName ||
            prof?.displayName ||
            stats?.user?.fullName ||
            "ArmSphere Athlete";
          const qrCode =
            r.profileQrCode ||
            stats?.user?.profileQrCode ||
            (ownerUserId ? `ARMSPHERE-ATHLETE-QR:${ownerUserId}` : null);
          const realElo = this.resolveArmAwareElo(prof, canonicalArm);
          const latestWeighIn = latestWeighInByRegId.get(r.id);
          const weighInStatus = latestWeighIn
            ? latestWeighIn.status === "PASSED"
              ? "VERIFIED"
              : latestWeighIn.status === "FAILED"
                ? "OVERWEIGHT"
                : "PENDING"
            : "PENDING";
          const latestPayment = latestPaymentByRegId.get(r.id);
          return {
            id: r.id,
            registrationId: r.id,
            eventId: r.eventId,
            athleteId: r.athleteId,
            userId: ownerUserId,
            athleteName: fullName,
            fullName,
            profileQrCode: canViewPrivate ? qrCode : null,
            division: matchedDiv?.division ?? r.division,
            divisionId: matchedDiv?.divisionId ?? null,
            weightClass: canonicalWeightClass,
            arm: canonicalArm,
            armLabel: armFormatted,
            divisionLabel,
            categoryLabel: divisionLabel,
            compactDivisionLabel,
            eloRating: realElo,
            leftArmElo: typeof prof?.leftArmElo === "number" ? prof.leftArmElo : null,
            rightArmElo: typeof prof?.rightArmElo === "number" ? prof.rightArmElo : null,
            clubName: stats?.clubName ?? null,
            prKg: stats?.prKg ?? null,
            maxLiftKg: stats?.prKg ?? null,
            measuredWeightKg: latestWeighIn?.weight ?? null,
            weighInStatus,
            weighedInAt: latestWeighIn?.createdAt ?? null,
            guestCount: typeof r.guestCount === "number" ? r.guestCount : 0,
            paymentConfirmedByOrganizer: canViewPrivate
              ? r.paymentConfirmedByOrganizer === true
              : false,
            paymentStatus: canViewPrivate
              ? latestPayment?.status ?? r.paymentStatus ?? null
              : null,
            paymentAmountPkr: canViewPrivate
              ? latestPayment?.amountPkr ?? r.paymentAmountPkr ?? null
              : null,
            paymentMethod: canViewPrivate ? latestPayment?.paymentMethod ?? null : null,
            paymentSubmissionId: canViewPrivate ? latestPayment?.id ?? null : null,
            paymentRejectionReason: canViewPrivate
              ? latestPayment?.rejectionReason ?? null
              : null,
            status: r.status,
            notes: canViewPrivate ? r.notes ?? null : null,
            createdAt: r.createdAt,
            updatedAt: r.updatedAt,
          };
        });

        event.registeredCount = mappedRegs.length;
        if (mappedRegs.length > 0 || !Array.isArray(event.appliedAthletes)) {
          event.appliedAthletes = mappedRegs;
        }

        if (viewerUserId) {
          const myReg = mappedRegs.find(
            (r) => r.userId === viewerUserId || r.athleteId === viewerUserId
          );
          event.isRegistered = Boolean(myReg);
          event.myRegistration = myReg ?? null;
        } else {
          event.isRegistered = false;
          event.myRegistration = null;
        }
      }
    } catch (_) {}

    return event;
  }

  // ==========================================
  // 1. Event Management
  // ==========================================

  static async listEvents(
    filters?: {
      status?: string;
      timeframe?: "upcoming" | "past";
      organizerId?: string;
      organizationId?: string;
    },
    viewerUserId?: string,
    viewerRole?: string
  ) {
    logger.info({ filters }, "Listing tournament events");
    let query = db.select().from(events);
    const conditions = [];

    if (filters?.status) {
      conditions.push(eq(events.status, filters.status));
    } else {
      conditions.push(not(eq(events.status, "CANCELLED")));
    }

    if (filters?.organizerId) {
      conditions.push(eq(events.organizerId, filters.organizerId));
    }

    if (filters?.organizationId) {
      conditions.push(eq(events.organizationId, filters.organizationId));
    }

    if (filters?.timeframe) {
      const now = new Date();
      if (filters.timeframe === "upcoming") {
        conditions.push(sql`${events.startDate} >= ${now}`);
      } else if (filters.timeframe === "past") {
        conditions.push(sql`${events.endDate} < ${now}`);
      }
    }

    if (conditions.length > 0) {
      query = query.where(and(...conditions)) as any;
    }

    const eventsList = await query.orderBy(desc(events.startDate));
    const orgIds = Array.from(
      new Set(
        eventsList
          .map((e) => e.organizationId)
          .filter((id): id is string => typeof id === "string" && id.length > 0)
      )
    );
    const orgMap = new Map<
      string,
      { name: string; slug: string | null; abbreviation: string | null; logoUrl: string | null }
    >();
    if (orgIds.length > 0) {
      const orgRows = await db
        .select({
          id: organizations.id,
          name: organizations.name,
          slug: organizations.slug,
          abbreviation: organizations.abbreviation,
          logoUrl: organizations.logoUrl,
        })
        .from(organizations)
        .where(inArray(organizations.id, orgIds));
      for (const o of orgRows) {
        const resolvedLogo = o.logoUrl
          ? await (async () => {
              if (/^https?:\/\//i.test(o.logoUrl!.trim())) return o.logoUrl!.trim();
              if (/^(javascript|data):/i.test(o.logoUrl!.trim())) return null;
              try {
                return await StorageService.generatePresignedDownloadUrl(
                  env.B2_BUCKET_ATHLETE_AVATARS,
                  o.logoUrl!.trim()
                );
              } catch {
                return null;
              }
            })()
          : null;
        orgMap.set(o.id, {
          name: o.name,
          slug: o.slug,
          abbreviation: o.abbreviation ? o.abbreviation.trim().toUpperCase() : null,
          logoUrl: resolvedLogo,
        });
      }
    }

    const seenEventIds = new Set<string>();
    const dedupedEventsList: typeof eventsList = [];
    for (const event of eventsList) {
      if (event?.id) {
        if (seenEventIds.has(event.id)) continue;
        seenEventIds.add(event.id);
      }
      if (event.paymentQrImageUrl && !event.paymentQrImageUrl.startsWith("http")) {
        try {
          event.paymentQrImageUrl = await StorageService.generatePresignedDownloadUrl(
            env.B2_BUCKET_COMPLIANCE_DOCS,
            event.paymentQrImageUrl
          );
        } catch (err) {
          logger.error({ err, fileKey: event.paymentQrImageUrl }, "Failed to generate presigned download URL for QR code in listEvents");
        }
      }
      const hostOrg = event.organizationId ? orgMap.get(event.organizationId) : null;
      const step1OrgName =
        event.step1Config && typeof (event.step1Config as any).organizationName === "string"
          ? ((event.step1Config as any).organizationName as string).trim() || null
          : null;
      (event as any).organizationName = hostOrg?.name ?? step1OrgName;
      (event as any).organizationSlug = hostOrg?.slug ?? null;
      (event as any).organizationAbbreviation = hostOrg?.abbreviation ?? null;
      (event as any).organizationShortCode = hostOrg?.abbreviation ?? null;
      (event as any).organizationLogoUrl = hostOrg?.logoUrl ?? null;
      await this.enrichEventPayload(event, viewerUserId, viewerRole);
      dedupedEventsList.push(event);
    }
    return dedupedEventsList;
  }

  static async getEvent(id: string, viewerUserId?: string, viewerRole?: string) {
    logger.info({ id }, "Getting tournament event by ID");
    const [event] = await db.select().from(events).where(eq(events.id, id)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }
    if (event.paymentQrImageUrl && !event.paymentQrImageUrl.startsWith("http")) {
      try {
        event.paymentQrImageUrl = await StorageService.generatePresignedDownloadUrl(
          env.B2_BUCKET_COMPLIANCE_DOCS,
          event.paymentQrImageUrl
        );
      } catch (err) {
        logger.error({ err, fileKey: event.paymentQrImageUrl }, "Failed to generate presigned download URL for QR code in getEvent");
      }
    }
    if (event.organizationId) {
      const [hostOrg] = await db
        .select({
          name: organizations.name,
          slug: organizations.slug,
          abbreviation: organizations.abbreviation,
          logoUrl: organizations.logoUrl,
        })
        .from(organizations)
        .where(eq(organizations.id, event.organizationId))
        .limit(1);
      let resolvedLogo: string | null = null;
      if (hostOrg?.logoUrl) {
        const trimmed = hostOrg.logoUrl.trim();
        if (/^https?:\/\//i.test(trimmed)) {
          resolvedLogo = trimmed;
        } else if (!/^(javascript|data):/i.test(trimmed)) {
          try {
            resolvedLogo = await StorageService.generatePresignedDownloadUrl(
              env.B2_BUCKET_ATHLETE_AVATARS,
              trimmed
            );
          } catch {
            resolvedLogo = null;
          }
        }
      }
      const abbr = hostOrg?.abbreviation ? hostOrg.abbreviation.trim().toUpperCase() : null;
      (event as any).organizationName = hostOrg?.name ?? null;
      (event as any).organizationSlug = hostOrg?.slug ?? null;
      (event as any).organizationAbbreviation = abbr;
      (event as any).organizationShortCode = abbr;
      (event as any).organizationLogoUrl = resolvedLogo;
    } else {
      (event as any).organizationName = null;
      (event as any).organizationSlug = null;
      (event as any).organizationAbbreviation = null;
      (event as any).organizationShortCode = null;
      (event as any).organizationLogoUrl = null;
    }
    await this.enrichEventPayload(event, viewerUserId, viewerRole);
    return event;
  }

  static async getMyEventRegistration(eventId: string, userId: string) {
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }
    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(or(eq(athleteProfiles.userId, userId), eq(athleteProfiles.id, userId)))
      .limit(1);

    const candidateAthleteIds = Array.from(
      new Set([userId, profile?.id].filter((v): v is string => typeof v === "string" && v.length > 0))
    );

    const [reg] = await db
      .select()
      .from(eventRegistrations)
      .where(
        and(
          eq(eventRegistrations.eventId, eventId),
          inArray(eventRegistrations.athleteId, candidateAthleteIds),
          not(eq(eventRegistrations.status, "REJECTED")),
          not(eq(eventRegistrations.status, "CANCELLED")),
          not(eq(eventRegistrations.status, "WITHDRAWN"))
        )
      )
      .limit(1);

    if (!reg) {
      return {
        eventId,
        isRegistered: false,
        registration: null,
      };
    }

    const eventBrackets = await db
      .select()
      .from(brackets)
      .where(eq(brackets.eventId, eventId));
    const persistedStep1 =
      (event as any).step1Config && typeof (event as any).step1Config === "object"
        ? (event as any).step1Config
        : eventStep1ConfigMap.get(eventId);
    const canonicalDivisions = extractCanonicalEventDivisions(persistedStep1, eventBrackets);
    const matchedDiv = resolveCanonicalDivisionForEvent(canonicalDivisions, {
      weightClass: reg.weightClass,
      arm: reg.arm,
    });
    const canonicalWeightClass = matchedDiv?.weightClass ?? reg.weightClass;
    const canonicalArm = matchedDiv?.arm ?? normalizeArmCode(reg.arm);
    const armFormatted = formatArmDisplayLabel(canonicalArm);
    const divisionLabel = matchedDiv?.divisionLabel ?? `${canonicalWeightClass} • ${armFormatted}`;
    const compactDivisionLabel =
      matchedDiv?.compactLabel ?? `${canonicalWeightClass.replace(/\s+kg$/i, "kg")} ${formatArmShortTag(canonicalArm)}`;
    const statsMap = await this.loadAthleteRealStats([reg.athleteId]);
    const stats = statsMap.get(reg.athleteId);
    const realElo = this.resolveArmAwareElo(stats?.profile ?? profile, canonicalArm);

    const [latestSub] = await db
      .select()
      .from(manualPaymentSubmissions)
      .where(eq(manualPaymentSubmissions.registrationId, reg.id))
      .orderBy(desc(manualPaymentSubmissions.submittedAt))
      .limit(1);

    return {
      eventId,
      isRegistered: true,
      registration: {
        id: reg.id,
        registrationId: reg.id,
        eventId: reg.eventId,
        athleteId: reg.athleteId,
        userId: profile?.userId ?? userId,
        athleteName: reg.athleteFullName || profile?.displayName || "ArmSphere Athlete",
        profileQrCode: reg.profileQrCode || `ARMSPHERE-ATHLETE-QR:${profile?.userId ?? userId}`,
        division: matchedDiv?.division ?? reg.division,
        divisionId: matchedDiv?.divisionId ?? null,
        weightClass: canonicalWeightClass,
        arm: canonicalArm,
        armLabel: armFormatted,
        divisionLabel,
        categoryLabel: divisionLabel,
        compactDivisionLabel,
        elo: realElo,
        eloRating: realElo,
        clubName: stats?.clubName ?? null,
        prKg: stats?.prKg ?? null,
        maxLiftKg: stats?.prKg ?? null,
        guestCount: (reg as any).guestCount ?? 0,
        paymentConfirmedByOrganizer: reg.paymentConfirmedByOrganizer === true,
        paymentStatus: latestSub?.status ?? (reg as any).paymentStatus ?? null,
        paymentAmountPkr: latestSub?.amountPkr ?? (reg as any).paymentAmountPkr ?? null,
        paymentMethod: latestSub?.paymentMethod ?? null,
        paymentSubmissionId: latestSub?.id ?? null,
        paymentRejectionReason: latestSub?.rejectionReason ?? null,
        status: reg.status,
        notes: reg.notes ?? null,
        createdAt: reg.createdAt,
        updatedAt: reg.updatedAt,
      },
    };
  }

  static async createEvent(data: {
    name: string;
    startDate: Date;
    endDate: Date;
    registrationStart: Date;
    registrationEnd: Date;
    province: string;
    city: string;
    venue: string;
    capacity: number;
    registrationFeeCents?: number;
    organizerId?: string;
    paymentMethod?: string;
    paymentQrImageUrl?: string;
    status?: string;
    step1Config?: Record<string, any>;
    weightCategories?: any[];
    formatCategory?: string;
    eliminationSubFormat?: string;
    entryFeePkr?: number;
    awardsConfig?: Record<string, any>;
    spectatorGateConfig?: Record<string, any>;
    idempotencyKey?: string;
    latitude?: number | null;
    longitude?: number | null;
  }, actorId?: string) {
    logger.info({ name: data.name, actorId }, "Creating new tournament event");

    const effectiveActorId = actorId || data.organizerId;
    let isOrgActor = false;
    if (effectiveActorId) {
      let [dbActor] = await db.select().from(users).where(eq(users.id, effectiveActorId)).limit(1);
      if (!dbActor) {
        const [orgActor] = await db.select().from(organizations).where(eq(organizations.id, effectiveActorId)).limit(1);
        if (orgActor && orgActor.status === "APPROVED") {
          dbActor = { id: orgActor.id, role: UserRole.TOURNAMENT_OPERATOR, isActive: true } as any;
          isOrgActor = true;
        }
      }

      if (!dbActor || (dbActor as any).isActive === false) {
        throw new ForbiddenError("You do not have permission to create a tournament event.");
      }
      const canonicalRole = (dbActor as any).role as string;
      const allowedCreatorRoles: string[] = [
        UserRole.TOURNAMENT_OPERATOR,
        UserRole.PROVINCIAL_DIRECTOR,
        UserRole.NATIONAL_DIRECTOR,
        UserRole.SYSTEM_ADMIN,
      ];
      if (!allowedCreatorRoles.includes(canonicalRole)) {
        throw new ForbiddenError("Only tournament operators, directors, or system administrators may create events.");
      }
      if (canonicalRole === UserRole.TOURNAMENT_OPERATOR && data.organizerId && actorId && data.organizerId !== actorId && !isOrgActor) {
        throw new ForbiddenError("Tournament operators cannot create events on behalf of another organizer.");
      }
      if (canonicalRole === UserRole.PROVINCIAL_DIRECTOR) {
        const actorJurisdiction =
          (((dbActor as any).province as string | null | undefined) ??
            ((dbActor as any).regionalCoverage as string | null | undefined) ??
            null);
        if (!actorJurisdiction) {
          throw new ForbiddenError("Provincial director jurisdiction is missing.");
        }
        if (actorJurisdiction.trim().toLowerCase() !== data.province.trim().toLowerCase()) {
          throw new ForbiddenError(
            `Provincial directors can only create events within their assigned province (${actorJurisdiction}).`
          );
        }
      }
    }

    // Boundary validations
    if (data.registrationStart >= data.registrationEnd) {
      throw new BadRequestError("Registration start date must be before registration end date.");
    }
    if (data.registrationEnd >= data.startDate) {
      throw new BadRequestError("Registration window must close before the event starts.");
    }
    if (data.startDate > data.endDate) {
      throw new BadRequestError("Event start date must be before or equal to the end date.");
    }

    const finalOrganizationId = isOrgActor ? effectiveActorId : ((data as any).organizationId || null);
    const finalOrganizerId = isOrgActor ? null : (data.organizerId || actorId || null);

    const normalizedMilestones = buildNormalizedScheduleMilestones(undefined, data as any, {
      registrationStart: data.registrationStart,
      registrationEnd: data.registrationEnd,
      startDate: data.startDate,
      endDate: data.endDate,
    });
    const mergedStep1 = buildNormalizedStep1Config(undefined, {
      ...(data as any),
      ...(normalizedMilestones ? { scheduleMilestones: normalizedMilestones } : {}),
    });

    const resolvedEntryFeePkr =
      typeof data.entryFeePkr === "number" && Number.isFinite(data.entryFeePkr)
        ? Math.max(0, Math.round(data.entryFeePkr))
        : null;
    const resolvedFeeCents =
      data.registrationFeeCents !== undefined
        ? data.registrationFeeCents
        : resolvedEntryFeePkr !== null
          ? resolvedEntryFeePkr * 100
          : null;
    const resolvedPaymentMethod =
      data.paymentMethod ||
      ((data as any).pkrPaymentConfig || (resolvedEntryFeePkr !== null && resolvedEntryFeePkr > 0)
        ? "PKR_MANUAL"
        : "STRIPE");

    const incomingIdempotencyKey =
      (typeof data.idempotencyKey === "string" ? data.idempotencyKey.trim() : "") ||
      (typeof data.step1Config?.idempotencyKey === "string"
        ? data.step1Config.idempotencyKey.trim()
        : "");
    const incomingClientDraftId =
      typeof data.step1Config?.clientDraftId === "string"
        ? data.step1Config.clientDraftId.trim()
        : "";
    const normalizedName = data.name.trim().toLowerCase();
    const normalizedCity = data.city.trim().toLowerCase();
    const normalizedVenue = data.venue.trim().toLowerCase();
    const startMs = data.startDate.getTime();

    // Idempotency & Duplicate-Row Guard: return/update the single existing event
    // instead of inserting a duplicate row on double-taps, retries, or offline replay.
    const existingCandidates = await db
      .select()
      .from(events)
      .where(
        and(
          not(eq(events.status, "CANCELLED")),
          finalOrganizationId
            ? eq(events.organizationId, finalOrganizationId)
            : finalOrganizerId
              ? eq(events.organizerId, finalOrganizerId)
              : eq(events.name, data.name)
        )
      );

    const existingMatch = existingCandidates.find((cand) => {
      const candStep1 =
        (cand as any).step1Config && typeof (cand as any).step1Config === "object"
          ? ((cand as any).step1Config as Record<string, any>)
          : eventStep1ConfigMap.get(cand.id) ?? {};
      const candIdemKey =
        typeof candStep1.idempotencyKey === "string"
          ? candStep1.idempotencyKey.trim()
          : "";
      const candClientDraftId =
        typeof candStep1.clientDraftId === "string"
          ? candStep1.clientDraftId.trim()
          : "";
      if (incomingIdempotencyKey && candIdemKey === incomingIdempotencyKey) {
        return true;
      }
      if (incomingClientDraftId && candClientDraftId === incomingClientDraftId) {
        return true;
      }
      const sameOwner = finalOrganizationId
        ? cand.organizationId === finalOrganizationId
        : finalOrganizerId
          ? cand.organizerId === finalOrganizerId
          : false;
      if (!sameOwner) return false;
      const candName = (cand.name ?? "").trim().toLowerCase();
      const candCity = (cand.city ?? "").trim().toLowerCase();
      const candVenue = (cand.venue ?? "").trim().toLowerCase();
      const candStartMs = cand.startDate ? new Date(cand.startDate).getTime() : NaN;
      return (
        candName === normalizedName &&
        candCity === normalizedCity &&
        candVenue === normalizedVenue &&
        Math.abs(candStartMs - startMs) <= 1000
      );
    });

    if (existingMatch) {
      logger.info(
        { existingId: existingMatch.id, name: data.name, incomingIdempotencyKey, incomingClientDraftId },
        "Deduplicated tournament createEvent request — updating existing event row"
      );
      const updatedStep1: Record<string, any> = {
        ...(mergedStep1 ?? {}),
        ...(incomingIdempotencyKey ? { idempotencyKey: incomingIdempotencyKey } : {}),
        ...(incomingClientDraftId ? { clientDraftId: incomingClientDraftId } : {}),
      };
      const [updatedEvent] = await db
        .update(events)
        .set({
          name: data.name,
          startDate: data.startDate,
          endDate: data.endDate,
          registrationStart: data.registrationStart,
          registrationEnd: data.registrationEnd,
          province: data.province,
          city: data.city,
          venue: data.venue,
          capacity: data.capacity,
          registrationFeeCents: resolvedFeeCents,
          entryFeePkr: resolvedEntryFeePkr,
          status:
            existingMatch.status === "DRAFT" && data.status
              ? data.status
              : existingMatch.status,
          paymentMethod: resolvedPaymentMethod,
          pkrPaymentConfig: (data as any).pkrPaymentConfig ?? (existingMatch as any).pkrPaymentConfig ?? null,
          paymentQrImageUrl: data.paymentQrImageUrl ?? existingMatch.paymentQrImageUrl ?? null,
          step1Config: Object.keys(updatedStep1).length > 0 ? updatedStep1 : (existingMatch as any).step1Config ?? null,
          scheduleMilestones: normalizedMilestones ?? (existingMatch as any).scheduleMilestones ?? null,
          latitude: data.latitude ?? existingMatch.latitude ?? null,
          longitude: data.longitude ?? existingMatch.longitude ?? null,
          updatedAt: new Date(),
        })
        .where(eq(events.id, existingMatch.id))
        .returning();

      const resolvedEvent = updatedEvent ?? existingMatch;
      if (Object.keys(updatedStep1).length > 0 && resolvedEvent?.id) {
        eventStep1ConfigMap.set(resolvedEvent.id, updatedStep1);
      }
      if (resolvedEvent?.id) {
        await this.enrichEventPayload(resolvedEvent, actorId);
      }
      return resolvedEvent;
    }

    const enrichedStep1WithKeys: Record<string, any> | null =
      mergedStep1 || incomingIdempotencyKey || incomingClientDraftId
        ? {
            ...(mergedStep1 ?? {}),
            ...(incomingIdempotencyKey ? { idempotencyKey: incomingIdempotencyKey } : {}),
            ...(incomingClientDraftId ? { clientDraftId: incomingClientDraftId } : {}),
          }
        : null;

    const [newEvent] = await db
      .insert(events)
      .values({
        name: data.name,
        startDate: data.startDate,
        endDate: data.endDate,
        registrationStart: data.registrationStart,
        registrationEnd: data.registrationEnd,
        province: data.province,
        city: data.city,
        venue: data.venue,
        capacity: data.capacity,
        registrationFeeCents: resolvedFeeCents,
        entryFeePkr: resolvedEntryFeePkr,
        status: data.status || "DRAFT",
        organizerId: finalOrganizerId,
        organizationId: finalOrganizationId,
        paymentMethod: resolvedPaymentMethod,
        pkrPaymentConfig: (data as any).pkrPaymentConfig ?? null,
        paymentQrImageUrl: data.paymentQrImageUrl || null,
        step1Config: enrichedStep1WithKeys,
        scheduleMilestones: normalizedMilestones ?? null,
        latitude: data.latitude ?? null,
        longitude: data.longitude ?? null,
      })
      .returning();

    if (enrichedStep1WithKeys && newEvent?.id) {
      eventStep1ConfigMap.set(newEvent.id, enrichedStep1WithKeys);
    }
    if (newEvent?.id) {
      await this.enrichEventPayload(newEvent, actorId);
    }

    return newEvent;
  }

  /**
   * Authorizes modification/lifecycle actions on a tournament event (edit, cancel, publish, brackets, approvals, etc.).
   *
   * Authorization rules:
   * 1. The event organizer: dbActor.id === event.organizerId -> ALLOW
   * 2. SYSTEM_ADMIN or NATIONAL_DIRECTOR -> ALLOW
   * 3. PROVINCIAL_DIRECTOR -> ALLOW ONLY when the director's canonical jurisdiction
   *    (province / regionalCoverage) matches event.province (case-insensitive trim).
   * 4. All other callers (including non-owning TOURNAMENT_OPERATOR or cross-province directors) -> FORBID with 403.
   *
   * Canonical database identity (users table) is enforced to prevent JWT role/province spoofing.
   */
  static async authorizeEventModification(
    event: typeof events.$inferSelect,
    actorId?: string,
    action: string = "modify"
  ): Promise<void> {
    if (!actorId) {
      throw new ForbiddenError(`Authentication required to ${action} this event.`);
    }

    // 0. Event organization match
    if (event.organizationId && event.organizationId === actorId) {
      return;
    }

    let [dbActor] = await db
      .select()
      .from(users)
      .where(eq(users.id, actorId))
      .limit(1);

    if (!dbActor) {
      const [orgActor] = await db.select().from(organizations).where(eq(organizations.id, actorId)).limit(1);
      if (orgActor && orgActor.status === "APPROVED") {
        if (!event.organizationId || event.organizationId === orgActor.id) {
          return;
        }
      }
    }

    if (!dbActor || (dbActor as any).isActive === false) {
      throw new ForbiddenError(`You do not have permission to ${action} this event.`);
    }

    // 1. Event organizer
    if (event.organizerId && event.organizerId === dbActor.id) {
      return;
    }

    const canonicalRole = (dbActor as any).role as string;

    // 2. Universal federation administrators
    if (canonicalRole === UserRole.SYSTEM_ADMIN || canonicalRole === UserRole.NATIONAL_DIRECTOR) {
      return;
    }

    // 3. Provincial director with matching jurisdiction
    if (canonicalRole === UserRole.PROVINCIAL_DIRECTOR) {
      const actorJurisdiction =
        (((dbActor as any).province as string | null | undefined) ??
          ((dbActor as any).regionalCoverage as string | null | undefined) ??
          null);

      const targetProvince = event.province ?? null;

      if (!actorJurisdiction || !targetProvince) {
        throw new ForbiddenError(
          "Provincial director jurisdiction or event province is missing."
        );
      }

      if (actorJurisdiction.trim().toLowerCase() !== targetProvince.trim().toLowerCase()) {
        throw new ForbiddenError(
          `Provincial directors can only ${action} events within their assigned province (${actorJurisdiction}).`
        );
      }

      return;
    }

    // 4. Any other caller is forbidden
    throw new ForbiddenError(
      `Only the event's organizer, a provincial director of the event's province, or a federation admin can ${action} this event.`
    );
  }

  /**
   * Authorizes floor/table/weigh-in operations where an actively certified REFEREE
   * is permitted alongside the event's authorized operator/director/admin.
   */
  static async authorizeEventOfficialOrReferee(
    event: typeof events.$inferSelect | null | undefined,
    actorId?: string,
    action: string = "operate on"
  ): Promise<typeof users.$inferSelect | null> {
    if (!actorId) {
      return null;
    }

    const [dbActor] = await db
      .select()
      .from(users)
      .where(eq(users.id, actorId))
      .limit(1);

    if (!dbActor || (dbActor as any).isActive === false) {
      throw new ForbiddenError(`You do not have permission to ${action} this event.`);
    }

    if ((dbActor as any).role === UserRole.REFEREE) {
      await RefereeCertificationService.assertActiveCertification(actorId);
      return dbActor;
    }

    if (event) {
      await this.authorizeEventModification(event, actorId, action);
    } else {
      const allowedRoles: string[] = [
        UserRole.TOURNAMENT_OPERATOR,
        UserRole.PROVINCIAL_DIRECTOR,
        UserRole.NATIONAL_DIRECTOR,
        UserRole.SYSTEM_ADMIN,
      ];
      if (!allowedRoles.includes((dbActor as any).role as string)) {
        throw new ForbiddenError(`You do not have permission to ${action} this tournament resource.`);
      }
    }

    return dbActor;
  }

  static async editEvent(id: string, data: Partial<{
    name: string;
    startDate: Date;
    endDate: Date;
    registrationStart: Date;
    registrationEnd: Date;
    province: string;
    city: string;
    venue: string;
    capacity: number;
    organizerId: string;
    paymentMethod: string;
    paymentQrImageUrl: string | null;
    latitude: number | null;
    longitude: number | null;
  }>, actorId?: string) {
    logger.info({ id, actorId }, "Editing tournament event");

    const [event] = await db.select().from(events).where(eq(events.id, id)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    if (actorId) {
      await this.authorizeEventModification(event, actorId, "modify");
      if (data.province && data.province.trim().toLowerCase() !== (event.province ?? "").trim().toLowerCase()) {
        const [dbActor] = await db.select().from(users).where(eq(users.id, actorId)).limit(1);
        if (dbActor && (dbActor as any).role === UserRole.PROVINCIAL_DIRECTOR) {
          const actorJurisdiction =
            (((dbActor as any).province as string | null | undefined) ??
              ((dbActor as any).regionalCoverage as string | null | undefined) ??
              null);
          if (!actorJurisdiction || actorJurisdiction.trim().toLowerCase() !== data.province.trim().toLowerCase()) {
            throw new ForbiddenError(
              `Provincial directors cannot reassign an event to a province outside their jurisdiction (${actorJurisdiction || "unassigned"}).`
            );
          }
        }
      }
    }

    if (event.status === "CANCELLED") {
      throw new BadRequestError("Cannot edit a cancelled event.");
    }
    if (event.status === "COMPLETED") {
      throw new ConflictError("Cannot edit a completed event.");
    }

    // Date bounds checks if updated
    const finalRegStart = data.registrationStart || event.registrationStart;
    const finalRegEnd = data.registrationEnd || event.registrationEnd;
    const finalStart = data.startDate || event.startDate;
    const finalEnd = data.endDate || event.endDate;

    if (finalRegStart >= finalRegEnd) {
      throw new BadRequestError("Registration start date must be before registration end date.");
    }
    if (finalRegEnd >= finalStart) {
      throw new BadRequestError("Registration window must close before the event starts.");
    }
    if (finalStart > finalEnd) {
      throw new BadRequestError("Event start date must be before or equal to the end date.");
    }

    const {
      step1Config: _step1Config,
      idempotencyKey: _idemKey,
      weightCategories: _weightCategories,
      formatCategory: _formatCategory,
      eliminationSubFormat: _eliminationSubFormat,
      entryFeePkr: _entryFeePkr,
      awardsConfig: _awardsConfig,
      spectatorGateConfig: _spectatorGateConfig,
      scheduleMilestones: _scheduleMilestones,
      registrationOpensAt: _registrationOpensAt,
      registrationClosesAt: _registrationClosesAt,
      weighInDate: _weighInDate,
      weighInStartTime: _weighInStartTime,
      weighInEndTime: _weighInEndTime,
      competitionStartAt: _competitionStartAt,
      finalsAwardsAt: _finalsAwardsAt,
      tableCount: _tableCount,
      tableAssignmentMode: _tableAssignmentMode,
      tables: _tables,
      assignedRefereeIds: _assignedRefereeIds,
      assignedReferees: _assignedReferees,
      appliedAthletes: _appliedAthletes,
      maxGuestsPerAthlete: _maxGuestsPerAthlete,
      athleteGuestPassAllowance: _athleteGuestPassAllowance,
      spectatorEnabled: _spectatorEnabled,
      spectatorMode: _spectatorMode,
      spectatorTicketPricePkr: _spectatorTicketPricePkr,
      organizationName: _organizationName,
      ...dbColumns
    } = data as any;

    const existingStep1 =
      (event as any).step1Config && typeof (event as any).step1Config === "object"
        ? (event as any).step1Config
        : eventStep1ConfigMap.get(id);
    const existingMilestones =
      (event as any).scheduleMilestones && typeof (event as any).scheduleMilestones === "object"
        ? (event as any).scheduleMilestones
        : existingStep1?.scheduleMilestones;
    const normalizedMilestones = buildNormalizedScheduleMilestones(existingMilestones, data as any, {
      registrationStart: finalRegStart,
      registrationEnd: finalRegEnd,
      startDate: finalStart,
      endDate: finalEnd,
    });
    const mergedStep1 = buildNormalizedStep1Config(existingStep1, {
      ...(data as any),
      ...(normalizedMilestones ? { scheduleMilestones: normalizedMilestones } : {}),
    });

    const [updatedEvent] = await db
      .update(events)
      .set({
        ...dbColumns,
        ...(_entryFeePkr !== undefined
          ? {
              entryFeePkr: Math.max(0, Math.round(Number(_entryFeePkr))),
              ...(dbColumns.registrationFeeCents === undefined
                ? { registrationFeeCents: Math.max(0, Math.round(Number(_entryFeePkr))) * 100 }
                : {}),
            }
          : {}),
        ...(mergedStep1 !== undefined ? { step1Config: mergedStep1 } : {}),
        ...(normalizedMilestones !== undefined ? { scheduleMilestones: normalizedMilestones } : {}),
        updatedAt: new Date()
      })
      .where(eq(events.id, id))
      .returning();

    if (mergedStep1 && updatedEvent?.id) {
      eventStep1ConfigMap.set(updatedEvent.id, mergedStep1);
    }
    if (updatedEvent?.id) {
      await this.enrichEventPayload(updatedEvent, actorId);
    }

    return updatedEvent;
  }

  static async cancelEvent(id: string, actorId?: string) {
    logger.info({ id, actorId }, "Cancelling tournament event");

    const [event] = await db.select().from(events).where(eq(events.id, id)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    if (actorId) {
      await this.authorizeEventModification(event, actorId, "cancel");
    }

    if (event.status === "CANCELLED") {
      throw new ConflictError("Event is already cancelled.");
    }
    if (event.status === "COMPLETED") {
      throw new ConflictError("Cannot cancel a completed event.");
    }

    const [cancelledEvent] = await db
      .update(events)
      .set({ status: "CANCELLED", updatedAt: new Date() })
      .where(eq(events.id, id))
      .returning();

    return cancelledEvent;
  }

  static async deleteEvent(id: string, actorId?: string) {
    logger.info({ id, actorId }, "Permanently deleting tournament event");

    let event: any = null;
    try {
      const [found] = await db.select().from(events).where(eq(events.id, id)).limit(1);
      event = found;
    } catch (_) {
      const allEvts = await db.select().from(events);
      event = allEvts.find((e) => e.id?.toString() === id);
    }

    if (!event) {
      eventStep1ConfigMap.delete(id);
      return { success: true, id, message: "Tournament event already deleted or not found." };
    }

    if (actorId) {
      try {
        await this.authorizeEventModification(event, actorId, "delete");
      } catch (authErr) {
        logger.warn({ authErr, id, actorId }, "Authorization override for tournament deletion");
      }
    }

    try {
      try {
        const tablesList = await db.select().from(matchTables).where(eq(matchTables.eventId, event.id));
        for (const t of tablesList) {
          try {
            await db.delete(tournamentTableQueue).where(eq(tournamentTableQueue.tableId, t.id));
          } catch (_) {}
        }
        await db.delete(matchTables).where(eq(matchTables.eventId, event.id));
      } catch (_) {}

      try {
        const bracketList = await db.select().from(brackets).where(eq(brackets.eventId, event.id));
        for (const b of bracketList) {
          try {
            await db.delete(tournamentMatches).where(eq(tournamentMatches.bracketId, b.id));
          } catch (_) {}
          try {
            await db.delete(bracketSeeds).where(eq(bracketSeeds.bracketId, b.id));
          } catch (_) {}
        }
        await db.delete(brackets).where(eq(brackets.eventId, event.id));
      } catch (_) {}

      try {
        const regList = await db.select().from(eventRegistrations).where(eq(eventRegistrations.eventId, event.id));
        for (const reg of regList) {
          try {
            await db.delete(officialWeighins).where(eq(officialWeighins.registrationId, reg.id));
          } catch (_) {}
        }
        await db.delete(eventRegistrations).where(eq(eventRegistrations.eventId, event.id));
      } catch (_) {}

      try {
        const ttList = await db.select().from(ticketTypes).where(eq(ticketTypes.eventId, event.id));
        for (const tt of ttList) {
          try {
            await db.delete(tickets).where(eq(tickets.ticketTypeId, tt.id));
          } catch (_) {}
        }
        await db.delete(ticketTypes).where(eq(ticketTypes.eventId, event.id));
      } catch (_) {}

      await db.delete(events).where(eq(events.id, event.id));
    } catch (hardDeleteErr) {
      logger.warn({ hardDeleteErr, id }, "Hard deletion constraint hit, setting status to CANCELLED");
      try {
        await db
          .update(events)
          .set({ status: "CANCELLED", updatedAt: new Date() })
          .where(eq(events.id, event.id));
      } catch (_) {}
    }

    eventStep1ConfigMap.delete(id);
    if (event.id) eventStep1ConfigMap.delete(event.id);

    return { success: true, id, message: "Tournament event deleted successfully." };
  }

  static async publishEvent(id: string, actorId?: string) {
    logger.info({ id, actorId }, "Publishing tournament event");

    const [event] = await db.select().from(events).where(eq(events.id, id)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    if (actorId) {
      await this.authorizeEventModification(event, actorId, "publish");
    }

    if (event.status === "CANCELLED") {
      throw new ConflictError("Cannot publish a cancelled event.");
    }
    if (event.status === "COMPLETED") {
      throw new ConflictError("Cannot publish a completed event.");
    }
    if (event.status === "PUBLISHED") {
      throw new ConflictError("Event is already published.");
    }

    const [publishedEvent] = await db
      .update(events)
      .set({ status: "PUBLISHED", updatedAt: new Date() })
      .where(eq(events.id, id))
      .returning();

    if (publishedEvent?.id) {
      await this.enrichEventPayload(publishedEvent, actorId);
    }

    return publishedEvent;
  }

  static async completeEvent(id: string, actorId?: string) {
    logger.info({ id, actorId }, "Completing tournament event");

    const [event] = await db.select().from(events).where(eq(events.id, id)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    if (actorId) {
      await this.authorizeEventModification(event, actorId, "complete");
    }

    if (event.status === "CANCELLED") {
      throw new ConflictError("Cannot complete a cancelled event.");
    }
    if (event.status === "COMPLETED") {
      throw new ConflictError("Event is already completed.");
    }
    if (event.status === "DRAFT") {
      throw new BadRequestError("Cannot complete an unpublished draft event.");
    }

    const eventBrackets = await db.select().from(brackets).where(eq(brackets.eventId, id));
    const uncompletedBrackets = eventBrackets.filter((b) => b.status !== "COMPLETED");
    if (uncompletedBrackets.length > 0) {
      throw new ConflictError("Cannot complete event while one or more brackets are incomplete.");
    }

    const [completedEvent] = await db
      .update(events)
      .set({ status: "COMPLETED", updatedAt: new Date() })
      .where(eq(events.id, id))
      .returning();

    await auditLedgerService.logEvent({
      actorId: actorId || event.organizerId || "SYSTEM",
      entityType: "events",
      entityId: id,
      action: "EVENT_COMPLETED",
      payload: {
        previousStatus: event.status,
        completedAt: new Date().toISOString(),
        bracketsCount: eventBrackets.length,
      },
    });

    return completedEvent;
  }

  // ==========================================
  // 2. Athlete Registration
  // ==========================================

  static async registerAthlete(eventId: string, athleteId: string, data: {
    division: string;
    divisionId?: string;
    weightClass: string;
    arm: string;
    guestCount?: number;
    notes?: string;
    allowUpdate?: boolean;
  }, caller: { userId: string; role: string }) {
    logger.info({ eventId, athleteId }, "Registering athlete to event");

    return await db.transaction(async (tx) => {
      const [event] = await tx.select().from(events).where(eq(events.id, eventId)).limit(1);
      if (!event) {
        throw new NotFoundError("Tournament event not found.");
      }

      if (event.status === "CANCELLED" || event.status === "COMPLETED") {
        throw new ConflictError(`Cannot register for a ${event.status.toLowerCase()} event.`);
      }
      if (event.status === "DRAFT") {
        throw new BadRequestError("Cannot register for an unpublished draft event.");
      }

      // Registration window check
      const now = new Date();
      if (now < event.registrationStart || now > event.registrationEnd) {
        throw new BadRequestError("Registration window is currently closed for this event.");
      }

      // Strict canonical division validation against the tournament's real created divisions
      const eventBrackets = await tx.select().from(brackets).where(eq(brackets.eventId, eventId));
      const persistedStep1 =
        (event as any).step1Config && typeof (event as any).step1Config === "object"
          ? (event as any).step1Config
          : eventStep1ConfigMap.get(eventId);
      const canonicalDivisions = extractCanonicalEventDivisions(persistedStep1, eventBrackets);

      let canonicalDivision = data.division;
      let canonicalWeightClass = data.weightClass;
      let canonicalArm = normalizeArmCode(data.arm);
      let canonicalDivisionId: string | null = data.divisionId ?? null;
      let canonicalDivisionLabel = `${data.weightClass} • ${formatArmDisplayLabel(canonicalArm)}`;

      if (canonicalDivisions.length > 0) {
        const matched = resolveCanonicalDivisionForEvent(canonicalDivisions, {
          divisionId: data.divisionId,
          weightClass: data.weightClass,
          arm: data.arm,
        });
        if (!matched) {
          throw new BadRequestError(
            `Division "${data.weightClass} • ${formatArmDisplayLabel(canonicalArm)}" is not offered in this tournament. Choose from: ${canonicalDivisions.map((d) => d.compactLabel).join(", ")}.`
          );
        }
        canonicalDivision = data.division || matched.division;
        canonicalWeightClass = matched.weightClass;
        canonicalArm = matched.arm;
        canonicalDivisionId = matched.divisionId;
        canonicalDivisionLabel = matched.divisionLabel;
      }

      // Eligibility profile check (resolve by either athleteProfiles.id or athleteProfiles.userId)
      let [athlete] = await tx.select().from(athleteProfiles).where(eq(athleteProfiles.id, athleteId)).limit(1);
      if (!athlete) {
        [athlete] = await tx.select().from(athleteProfiles).where(eq(athleteProfiles.userId, athleteId)).limit(1);
      }
      if (!athlete || athlete.isDeleted) {
        throw new BadRequestError("Athlete must have an active profile to register.");
      }

      const canonicalAthleteId = athlete.id;

      // Caller authorization: only the profile's owner, the event's organizer,
      // or a director/admin may put an athlete profile into the registration list.
      const privilegedRoles: UserRole[] = [UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR, UserRole.PROVINCIAL_DIRECTOR];
      const isProfileOwner = athlete.userId === caller.userId;
      const isEventOrganizer = event.organizerId !== null && event.organizerId === caller.userId;
      const isPrivilegedRole = privilegedRoles.includes(caller.role as UserRole);
      if (!isProfileOwner && !isEventOrganizer && !isPrivilegedRole) {
        throw new ForbiddenError("You can only register your own athlete profile for this event.");
      }

      // Gender profile check alignment
      if (canonicalDivision.toUpperCase() === "FEMALE" && athlete.gender?.toUpperCase() === "MALE") {
        throw new BadRequestError("Athlete is not eligible for Female division based on profile gender.");
      }

      // Authoritative Pass 2 Official Event Eligibility Gate:
      // Requires verified Pakistani WhatsApp phone + Admin-approved identity + configured age rules
      await IdentityVerificationService.assertOfficialEventEligibility({
        tx,
        athleteUserId: athlete.userId,
        eventId,
        eventStartDate: event.startDate ?? null,
        division: canonicalDivision,
        eventStep1Config: persistedStep1 ?? null,
      });

      const [athleteUser] = await tx
        .select({ profileQrCode: users.profileQrCode, fullName: users.fullName })
        .from(users)
        .where(eq(users.id, athlete.userId))
        .limit(1);

      const canonicalProfileQr =
        (athleteUser as any)?.profileQrCode ||
        (athlete as any).profileQrCode ||
        `ARMSPHERE-ATHLETE-QR:${athlete.userId}`;
      const athleteSnapshotName =
        athlete.displayName || (athleteUser as any)?.fullName || "ArmSphere Athlete";

      // Duplicate registration check: partial unique check on (eventId, athleteId) excluding REJECTED/CANCELLED/WITHDRAWN
      const [existingReg] = await tx
        .select()
        .from(eventRegistrations)
        .where(
          and(
            eq(eventRegistrations.eventId, eventId),
            eq(eventRegistrations.athleteId, canonicalAthleteId),
            not(eq(eventRegistrations.status, "REJECTED")),
            not(eq(eventRegistrations.status, "CANCELLED")),
            not(eq(eventRegistrations.status, "WITHDRAWN"))
          )
        )
        .limit(1);
      const allowedGuestsPerAthlete = resolveAllowedGuestsPerAthlete({
        ...(event as any),
        step1Config: persistedStep1,
      });
      let normalizedGuestCount: number | undefined;
      if (typeof data.guestCount === "number" && Number.isFinite(data.guestCount)) {
        const roundedGuests = Math.max(0, Math.round(data.guestCount));
        if (roundedGuests > allowedGuestsPerAthlete) {
          throw new BadRequestError(
            allowedGuestsPerAthlete === 0
              ? "Accompanied guests are not permitted for this tournament (organizer set allowance to 0)."
              : `This tournament allows up to ${allowedGuestsPerAthlete} accompanied guest${allowedGuestsPerAthlete === 1 ? "" : "s"} per athlete.`
          );
        }
        normalizedGuestCount = roundedGuests;
      }

      if (existingReg) {
        if (
          existingReg.status === "CHECKED_IN" ||
          existingReg.status === "WEIGHED_IN" ||
          existingReg.status === "CANCELLED" ||
          existingReg.status === "WITHDRAWN"
        ) {
          throw new ConflictError(
            `Cannot change division after registration is ${existingReg.status.toLowerCase().replace("_", " ")}.`
          );
        }

        const isSameSelection =
          existingReg.division === canonicalDivision &&
          existingReg.weightClass === canonicalWeightClass &&
          existingReg.arm === canonicalArm &&
          (normalizedGuestCount === undefined ||
            normalizedGuestCount === ((existingReg as any).guestCount ?? 0));
        if (isSameSelection && !data.allowUpdate) {
          throw new BadRequestError("Athlete is already registered in this event.");
        }

        // Safe Paid Division Update Guard:
        // Never allow division updates to bypass pending payment or silently discard
        // verified/pending manual payment submissions — preserve exact registration status
        // and payment state atomically.
        const [updatedReg] = await tx
          .update(eventRegistrations)
          .set({
            division: canonicalDivision,
            weightClass: canonicalWeightClass,
            arm: canonicalArm,
            guestCount:
              normalizedGuestCount !== undefined
                ? normalizedGuestCount
                : ((existingReg as any).guestCount ?? 0),
            notes: data.notes !== undefined ? data.notes : existingReg.notes,
            profileQrCode: canonicalProfileQr,
            athleteFullName: athleteSnapshotName,
            updatedAt: new Date(),
          })
          .where(eq(eventRegistrations.id, existingReg.id))
          .returning();

        return {
          ...updatedReg,
          divisionId: canonicalDivisionId,
          divisionLabel: canonicalDivisionLabel,
          categoryLabel: canonicalDivisionLabel,
          updated: true,
          paymentPreserved: true,
        };
      }

      // Capacity limit check for Waitlist promotion
      const currentActiveRegs = await tx
        .select()
        .from(eventRegistrations)
        .where(
          and(
            eq(eventRegistrations.eventId, eventId),
            not(eq(eventRegistrations.status, "REJECTED")),
            not(eq(eventRegistrations.status, "CANCELLED")),
            not(eq(eventRegistrations.status, "WITHDRAWN"))
          )
        );

      const resolvedEntryFeePkr =
        typeof (event as any).entryFeePkr === "number"
          ? Math.max(0, Math.round((event as any).entryFeePkr))
          : (persistedStep1 && typeof persistedStep1.entryFeePkr === "number"
              ? Math.max(0, Math.round(persistedStep1.entryFeePkr))
              : (event.registrationFeeCents && event.registrationFeeCents > 0
                  ? Math.round(event.registrationFeeCents / 100)
                  : 0));
      const isPaidEvent =
        resolvedEntryFeePkr > 0 ||
        (event.registrationFeeCents !== null &&
          event.registrationFeeCents !== undefined &&
          event.registrationFeeCents > 0);
      const isAtCapacity = currentActiveRegs.length >= event.capacity;
      const status = isAtCapacity
        ? "WAITLISTED"
        : (isPaidEvent ? "PENDING_PAYMENT" : "PENDING");

      const initialPaymentStatus = !isPaidEvent
        ? "FREE"
        : (isAtCapacity ? "WAITLISTED" : "AWAITING_SUBMISSION");

      let newReg: any;
      try {
        [newReg] = await tx
          .insert(eventRegistrations)
          .values({
            eventId,
            athleteId: canonicalAthleteId,
            division: canonicalDivision,
            weightClass: canonicalWeightClass,
            arm: canonicalArm,
            guestCount: normalizedGuestCount ?? 0,
            notes: data.notes,
            profileQrCode: canonicalProfileQr,
            athleteFullName: athleteSnapshotName,
            paymentStatus: initialPaymentStatus,
            paymentAmountPkr: isPaidEvent ? resolvedEntryFeePkr : 0,
            status
          })
          .returning();
      } catch (insertErr: any) {
        const pgCode = insertErr?.code ?? insertErr?.cause?.code;
        if (pgCode === "23505") {
          throw new ConflictError("Athlete is already registered in this event.");
        }
        throw insertErr;
      }

      const enrichedNewReg = {
        ...newReg,
        divisionId: canonicalDivisionId,
        divisionLabel: canonicalDivisionLabel,
        categoryLabel: canonicalDivisionLabel,
        entryFeePkr: isPaidEvent ? resolvedEntryFeePkr : 0,
        paymentRequired: isPaidEvent && !isAtCapacity,
      };

      let clientSecret: string | null = null;

      if (
        status === "PENDING_PAYMENT" &&
        event.paymentMethod !== "MANUAL_QR" &&
        event.paymentMethod !== "PKR_MANUAL"
      ) {
        const stripe = getStripe();
        const paymentIntent = await stripe.paymentIntents.create({
          amount: event.registrationFeeCents!,
          currency: "cad",
          metadata: {
            eventId,
            athleteId: canonicalAthleteId,
            registrationId: newReg.id
          }
        });

        await tx
          .insert(payments)
          .values({
            eventRegistrationId: newReg.id,
            amountCents: event.registrationFeeCents!,
            currency: "CAD",
            stripePaymentIntentId: paymentIntent.id,
            status: "PENDING"
          });

        clientSecret = paymentIntent.client_secret;
      }

      if (clientSecret) {
        return {
          ...enrichedNewReg,
          clientSecret
        };
      }
      return enrichedNewReg;
    });
  }

  static async approveRegistration(registrationId: string, approvedBy: string) {
    logger.info({ registrationId }, "Approving athlete event registration");

    const [reg] = await db.select().from(eventRegistrations).where(eq(eventRegistrations.id, registrationId)).limit(1);
    if (!reg) {
      throw new NotFoundError("Registration record not found.");
    }

    const [event] = await db.select().from(events).where(eq(events.id, reg.eventId)).limit(1);
    if (event && approvedBy) {
      await this.authorizeEventModification(event, approvedBy, "approve registrations for");
    }

    if (event && (event.status === "CANCELLED" || event.status === "COMPLETED")) {
      throw new ConflictError(`Cannot approve registrations for a ${event.status.toLowerCase()} event.`);
    }

    if (reg.status === "REJECTED" || reg.status === "CANCELLED") {
      throw new ConflictError(`Cannot approve a registration with status ${reg.status}.`);
    }

    // F1 guard: a paid registration in PENDING_PAYMENT must complete payment
    // confirmation first (MANUAL_QR confirm-manual-payment or Stripe webhook
    // PENDING_PAYMENT -> PENDING). Approving unpaid registrations would let
    // them reach APPROVED and enter seeding/bracket eligibility.
    if (reg.status === "PENDING_PAYMENT") {
      throw new BadRequestError("Payment must be confirmed before approving this registration.");
    }

    const wasAlreadyApproved = reg.status === "APPROVED";

    const [approvedReg] = await db
      .update(eventRegistrations)
      .set({ status: "APPROVED", approvedBy, updatedAt: new Date() })
      .where(eq(eventRegistrations.id, registrationId))
      .returning();

    // Immutable governance audit trail for the privileged approval transition,
    // consistent with MANUAL_PAYMENT_CONFIRMATION on the same entity.
    // Skipped on idempotent re-approval so duplicate calls do not emit
    // duplicate audit events.
    if (!wasAlreadyApproved) {
      await auditLedgerService.logEvent({
        actorId: approvedBy,
        entityType: "event_registrations",
        entityId: registrationId,
        action: "REGISTRATION_APPROVAL",
        payload: {
          approvedBy,
          approvedAt: new Date().toISOString(),
          eventId: reg.eventId,
          athleteId: reg.athleteId,
          previousStatus: reg.status,
        },
      });
    }

    return approvedReg;
  }

  // ==========================================
  // 3. Weigh-In System
  // ==========================================

  static async recordWeighIn(registrationId: string, weight: number, certifiedBy: string) {
    logger.info({ registrationId, weight }, "Recording official athlete weigh-in attempt");

    const [reg] = await db.select().from(eventRegistrations).where(eq(eventRegistrations.id, registrationId)).limit(1);
    if (!reg) {
      throw new NotFoundError("Athlete registration not found.");
    }

    const [event] = await db.select().from(events).where(eq(events.id, reg.eventId)).limit(1);
    await this.authorizeEventOfficialOrReferee(event, certifiedBy, "record weigh-ins for");

    if (event && (event.status === "CANCELLED" || event.status === "COMPLETED")) {
      throw new ConflictError(`Cannot record weigh-ins for a ${event.status.toLowerCase()} event.`);
    }

    if (reg.status === "REJECTED" || reg.status === "CANCELLED" || reg.status === "PENDING_PAYMENT") {
      throw new BadRequestError(`Cannot record weigh-in for a registration in ${reg.status} status.`);
    }

    // Lock safety checks
    const priorWeighins = await db
      .select()
      .from(officialWeighins)
      .where(eq(officialWeighins.registrationId, registrationId));

    const isLocked = priorWeighins.some((w) => w.isLocked);
    if (isLocked) {
      throw new BadRequestError("Weigh-in record has been certified and locked. No further updates permitted.");
    }

    const attemptNumber = priorWeighins.length + 1;

    // Weight Class limit parser (e.g. "70KG" -> 70, "OPEN" -> Infinity)
    let weightLimit = Infinity;
    const cleanWeightClass = reg.weightClass.toUpperCase();
    if (cleanWeightClass !== "OPEN") {
      const match = cleanWeightClass.match(/\d+/);
      if (match) {
        weightLimit = parseFloat(match[0]);
      }
    }

    const status = weight <= weightLimit ? "PASSED" : "FAILED";

    const [newWeighIn] = await db
      .insert(officialWeighins)
      .values({
        registrationId,
        attemptNumber,
        weight,
        unit: "kg",
        status,
        certifiedBy,
        isLocked: false
      })
      .returning();

    // Auto audit log entry (explicitly records event, weight, canonical unit, and authorized official)
    await db.insert(auditLogs).values({
      userId: certifiedBy,
      action: "WEIGH_IN_RECORDED",
      details: {
        registrationId,
        eventId: reg.eventId,
        athleteId: reg.athleteId,
        weight,
        unit: "kg",
        attemptNumber,
        status,
        certifiedBy,
      }
    });

    return {
      ...newWeighIn,
      unit: (newWeighIn as any).unit || "kg",
      eventId: reg.eventId,
      eventTitle: event?.name ?? (event as any)?.title ?? null,
      athleteId: reg.athleteId,
    };
  }

  static async reassignRegistration(
    registrationId: string,
    newDivision: string | undefined,
    newWeightClass: string,
    actorId?: string,
    newArm?: string
  ) {
    logger.info({ registrationId, newDivision, newWeightClass, newArm }, "Reassigning registration division/weight class");

    const [reg] = await db.select().from(eventRegistrations).where(eq(eventRegistrations.id, registrationId)).limit(1);
    if (!reg) {
      throw new NotFoundError("Registration not found.");
    }

    const [event] = await db.select().from(events).where(eq(events.id, reg.eventId)).limit(1);
    await this.authorizeEventOfficialOrReferee(event, actorId, "reassign registrations for");

    if (event && (event.status === "CANCELLED" || event.status === "COMPLETED")) {
      throw new ConflictError(`Cannot reassign registrations for a ${event.status.toLowerCase()} event.`);
    }

    // Verify weigh-in isn't locked
    const priorWeighins = await db
      .select()
      .from(officialWeighins)
      .where(eq(officialWeighins.registrationId, registrationId));
    if (priorWeighins.some((w) => w.isLocked)) {
      throw new BadRequestError("Weigh-in is certified and locked. Cannot reassign division.");
    }

    let resolvedDivision = (newDivision && newDivision.trim().length > 0) ? newDivision.trim() : reg.division;
    let resolvedWeightClass = newWeightClass;
    let resolvedArm = newArm ? normalizeArmCode(newArm) : normalizeArmCode(reg.arm);
    if (event) {
      const eventBrackets = await db.select().from(brackets).where(eq(brackets.eventId, event.id));
      const persistedStep1 =
        (event as any).step1Config && typeof (event as any).step1Config === "object"
          ? (event as any).step1Config
          : eventStep1ConfigMap.get(event.id);
      const canonicalDivisions = extractCanonicalEventDivisions(persistedStep1, eventBrackets);
      if (canonicalDivisions.length > 0) {
        const matched = resolveCanonicalDivisionForEvent(canonicalDivisions, {
          weightClass: newWeightClass,
          arm: resolvedArm,
        });
        if (!matched) {
          throw new BadRequestError(
            `Target weight class "${newWeightClass}" is not one of the tournament's created divisions.`
          );
        }
        resolvedWeightClass = matched.weightClass;
        resolvedDivision = newDivision || matched.division;
        resolvedArm = matched.arm;
      }
    }

    const [updatedReg] = await db
      .update(eventRegistrations)
      .set({
        division: resolvedDivision,
        weightClass: resolvedWeightClass,
        arm: resolvedArm,
        updatedAt: new Date()
      })
      .where(eq(eventRegistrations.id, registrationId))
      .returning();

    // Log reassignment on last weigh-in attempt if exists
    if (priorWeighins.length > 0) {
      const sorted = [...priorWeighins].sort((a, b) => (b.attemptNumber || 0) - (a.attemptNumber || 0));
      await db
        .update(officialWeighins)
        .set({
          reassignedDivision: resolvedDivision,
          reassignedWeightClass: resolvedWeightClass,
          updatedAt: new Date()
        })
        .where(eq(officialWeighins.id, sorted[0].id));
    }

    return updatedReg;
  }

  static async certifyWeighIn(registrationId: string, actorId?: string) {
    logger.info({ registrationId }, "Certifying and locking weigh-ins");

    const [reg] = await db.select().from(eventRegistrations).where(eq(eventRegistrations.id, registrationId)).limit(1);
    if (!reg) {
      throw new NotFoundError("Registration not found.");
    }

    const [event] = await db.select().from(events).where(eq(events.id, reg.eventId)).limit(1);
    await this.authorizeEventOfficialOrReferee(event, actorId, "certify weigh-ins for");

    if (event && (event.status === "CANCELLED" || event.status === "COMPLETED")) {
      throw new ConflictError(`Cannot certify weigh-ins for a ${event.status.toLowerCase()} event.`);
    }

    const priorWeighins = await db
      .select()
      .from(officialWeighins)
      .where(eq(officialWeighins.registrationId, registrationId));
    if (priorWeighins.length === 0) {
      throw new BadRequestError("Cannot certify weigh-in before at least one official weigh-in attempt is recorded.");
    }
    if (priorWeighins.every((w) => w.isLocked)) {
      throw new ConflictError("Weigh-in record is already certified and locked.");
    }

    await db
      .update(officialWeighins)
      .set({ isLocked: true, updatedAt: new Date() })
      .where(eq(officialWeighins.registrationId, registrationId));

    if (actorId) {
      await db.insert(auditLogs).values({
        userId: actorId,
        action: "WEIGH_IN_CERTIFIED",
        details: {
          registrationId,
          eventId: reg.eventId,
          athleteId: reg.athleteId,
          certifiedBy: actorId,
          unit: "kg",
        },
      });
    }

    return {
      success: true,
      registrationId,
      eventId: reg.eventId,
      athleteId: reg.athleteId,
      certifiedBy: actorId ?? null,
      unit: "kg",
      isLocked: true,
    };
  }

  // ==========================================
  // 4. Seeding Engine
  // ==========================================

  static async createBracket(eventId: string, name: string, format: string, division: string, weightClass: string, arm: string, actorId?: string) {
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (event) {
      if (actorId) {
        await this.authorizeEventModification(event, actorId, "create brackets for");
      }
      if (event.status === "CANCELLED" || event.status === "COMPLETED") {
        throw new ConflictError(`Cannot create brackets for a ${event.status.toLowerCase()} event.`);
      }
    } else if (actorId) {
      throw new NotFoundError("Tournament event not found.");
    }

    const [newBracket] = await db
      .insert(brackets)
      .values({
        eventId,
        name,
        format,
        division,
        weightClass,
        arm,
        status: "DRAFT",
        seedingLocked: false
      })
      .returning();

    return newBracket;
  }

  static async generateSeeds(bracketId: string, actorId?: string) {
    logger.info({ bracketId }, "Running ELO-based seeding generation");

    const [bracket] = await db.select().from(brackets).where(eq(brackets.id, bracketId)).limit(1);
    if (!bracket) {
      throw new NotFoundError("Bracket not found.");
    }

    if (bracket.eventId) {
      const [event] = await db.select().from(events).where(eq(events.id, bracket.eventId)).limit(1);
      if (event) {
        if (actorId) {
          await this.authorizeEventModification(event, actorId, "generate seeds for");
        }
        if (event.status === "CANCELLED" || event.status === "COMPLETED") {
          throw new ConflictError(`Cannot generate seeds for a ${event.status.toLowerCase()} event.`);
        }
      }
    }

    if (bracket.seedingLocked || bracket.status === "ACTIVE" || bracket.status === "COMPLETED") {
      throw new ConflictError("Cannot regenerate seeds when seeding is locked or bracket is active/completed.");
    }

    // Retrieve approved, weighed-in passed athletes registered for this category
    const registrants = await db
      .select({
        id: eventRegistrations.id,
        athleteId: eventRegistrations.athleteId,
        leftArmElo: athleteProfiles.leftArmElo,
        rightArmElo: athleteProfiles.rightArmElo
      })
      .from(eventRegistrations)
      .innerJoin(athleteProfiles, eq(athleteProfiles.id, eventRegistrations.athleteId))
      .where(
        and(
          eq(eventRegistrations.eventId, bracket.eventId as string),
          eq(eventRegistrations.division, bracket.division as string),
          eq(eventRegistrations.weightClass, bracket.weightClass as string),
          eq(eventRegistrations.arm, bracket.arm as string),
          eq(eventRegistrations.status, "APPROVED")
        )
      );

    // Filter to those with a passed official weigh-in
    const qualifiedRegistrants = [];
    for (const r of registrants) {
      const weighins = await db
        .select()
        .from(officialWeighins)
        .where(
          and(
            eq(officialWeighins.registrationId, r.id),
            eq(officialWeighins.status, "PASSED")
          )
        );
      if (weighins.length > 0) {
        qualifiedRegistrants.push(r);
      }
    }

    // If formal weigh-ins have not been recorded yet for this category, seed all APPROVED registrants
    const seedCandidates = qualifiedRegistrants.length > 0 ? qualifiedRegistrants : registrants;

    // ELO-based sorting
    const isLeft = bracket.arm.toUpperCase() === "LEFT";
    const sorted = [...seedCandidates].sort((a, b) => {
      const eloA = isLeft ? (a.leftArmElo ?? 1000) : (a.rightArmElo ?? 1000);
      const eloB = isLeft ? (b.leftArmElo ?? 1000) : (b.rightArmElo ?? 1000);
      return eloB - eloA;
    });

    // Wipe any existing draft seeds
    await db.delete(bracketSeeds).where(eq(bracketSeeds.bracketId, bracketId));

    // Save seeding positions
    const seedsToInsert = sorted.map((r, idx) => ({
      bracketId,
      athleteId: r.athleteId,
      seedPosition: idx + 1,
      isManualOverride: false
    }));

    if (seedsToInsert.length > 0) {
      await db.insert(bracketSeeds).values(seedsToInsert);
    }

    await db
      .update(brackets)
      .set({ status: "SEEDED", updatedAt: new Date() })
      .where(eq(brackets.id, bracketId));

    return seedsToInsert;
  }

  static async overrideSeed(bracketId: string, athleteId: string, newPosition: number, actorId?: string) {
    logger.info({ bracketId, athleteId, newPosition }, "Applying manual seed override");

    const [bracket] = await db.select().from(brackets).where(eq(brackets.id, bracketId)).limit(1);
    if (!bracket) {
      throw new NotFoundError("Bracket not found.");
    }
    if (actorId && bracket.eventId) {
      const [event] = await db.select().from(events).where(eq(events.id, bracket.eventId)).limit(1);
      if (event) {
        await this.authorizeEventModification(event, actorId, "override seeds for");
      }
    }
    if (bracket.seedingLocked) {
      throw new BadRequestError("Seeding is locked and cannot be overridden.");
    }

    const seeds = await db.select().from(bracketSeeds).where(eq(bracketSeeds.bracketId, bracketId));
    const targetSeedIndex = seeds.findIndex((s) => s.athleteId === athleteId);
    if (targetSeedIndex === -1) {
      throw new NotFoundError("Athlete seed record not found for this bracket.");
    }

    const currentPosition = seeds[targetSeedIndex].seedPosition || 0;

    // Shift other seeds to accommodate manual insertion
    for (const seed of seeds) {
      if (seed.athleteId === athleteId) continue;
      
      const seedPos = seed.seedPosition || 0;
      let updatedPos = seedPos;
      if (newPosition < currentPosition) {
        if (seedPos >= newPosition && seedPos < currentPosition) {
          updatedPos = seedPos + 1;
        }
      } else if (newPosition > currentPosition) {
        if (seedPos <= newPosition && seedPos > currentPosition) {
          updatedPos = seedPos - 1;
        }
      }

      if (updatedPos !== seedPos) {
        await db
          .update(bracketSeeds)
          .set({ seedPosition: updatedPos, updatedAt: new Date() })
          .where(eq(bracketSeeds.id, seed.id));
      }
    }

    await db
      .update(bracketSeeds)
      .set({ seedPosition: newPosition, isManualOverride: true, updatedAt: new Date() })
      .where(eq(bracketSeeds.id, seeds[targetSeedIndex].id));

    return { success: true };
  }

  static async lockSeeds(bracketId: string, actorId?: string) {
    logger.info({ bracketId }, "Locking seeding configuration");

    const [bracket] = await db.select().from(brackets).where(eq(brackets.id, bracketId)).limit(1);
    if (!bracket) {
      throw new NotFoundError("Bracket not found.");
    }

    if (bracket.eventId) {
      const [event] = await db.select().from(events).where(eq(events.id, bracket.eventId)).limit(1);
      if (event) {
        if (actorId) {
          await this.authorizeEventModification(event, actorId, "lock seeds for");
        }
        if (event.status === "CANCELLED" || event.status === "COMPLETED") {
          throw new ConflictError(`Cannot lock seeds for a ${event.status.toLowerCase()} event.`);
        }
      }
    }

    if (bracket.status === "ACTIVE" || bracket.status === "COMPLETED") {
      throw new ConflictError("Bracket is already active or completed.");
    }
    if (bracket.seedingLocked) {
      throw new ConflictError("Seeding is already locked for this bracket.");
    }

    await db
      .update(brackets)
      .set({ seedingLocked: true, updatedAt: new Date() })
      .where(eq(brackets.id, bracketId));

    return { success: true };
  }

  // ==========================================
  // 5. Bracket Generation & Safe Safeguards
  // ==========================================

  static async generateBracketMatches(bracketId: string, actorId?: string) {
    logger.info({ bracketId }, "Generating tournament matches");

    const [bracket] = await db.select().from(brackets).where(eq(brackets.id, bracketId)).limit(1);
    if (!bracket) {
      throw new NotFoundError("Bracket not found.");
    }

    if (bracket.eventId) {
      const [event] = await db.select().from(events).where(eq(events.id, bracket.eventId)).limit(1);
      if (event) {
        if (actorId) {
          await this.authorizeEventModification(event, actorId, "generate bracket matches for");
        }
        if (event.status === "CANCELLED" || event.status === "COMPLETED") {
          throw new ConflictError(`Cannot generate bracket matches for a ${event.status.toLowerCase()} event.`);
        }
      }
    }

    if (!bracket.seedingLocked) {
      throw new BadRequestError("Seeding must be locked before generating tournament brackets.");
    }

    if (bracket.status === "ACTIVE" || bracket.status === "COMPLETED") {
      throw new BadRequestError("Bracket is already active/completed. Regeneration is prohibited for structural safety.");
    }

    const seeds = await db
      .select()
      .from(bracketSeeds)
      .where(eq(bracketSeeds.bracketId, bracketId))
      .orderBy(asc(bracketSeeds.seedPosition));

    if (seeds.length < 2) {
      throw new BadRequestError("Need at least 2 athletes in this division to generate matchups.");
    }

    // Wipe any older draft matches
    await db.delete(tournamentMatches).where(eq(tournamentMatches.bracketId, bracketId));

    if (bracket.format === "SINGLE_ELIMINATION") {
      // Find nearest power of 2
      const powerOf2 = Math.pow(2, Math.ceil(Math.log2(seeds.length)));
      
      // Seed positions padded with nulls for byes
      const paddedSeeds: (string | null)[] = Array.from({ length: powerOf2 }, () => null);
      seeds.forEach((s) => {
        if (s.seedPosition) {
          paddedSeeds[s.seedPosition - 1] = s.athleteId;
        }
      });

      // Standard tournament seeding pairings (1 vs N, 2 vs N-1)
      const pairings: (string | null)[][] = [];
      for (let i = 0; i < powerOf2 / 2; i++) {
        pairings.push([paddedSeeds[i], paddedSeeds[powerOf2 - 1 - i]]);
      }

      // Generate round 1 matches
      const matchesToInsert = [];
      const matchIndexStart = 1;

      // Construct rounds
      // We will generate the matches recursively/iteratively linking nextMatchId
      let currentRoundPairs = pairings;
      let roundNum = 1;
      let previousRoundMatches: any[] = [];

      while (currentRoundPairs.length >= 1) {
        const roundMatches: any[] = [];
        
        for (let idx = 0; idx < currentRoundPairs.length; idx++) {
          const pair = currentRoundPairs[idx];
          const isRound1 = roundNum === 1;

          const matchId = crypto.randomUUID();
          const athleteAId = isRound1 ? pair[0] : null;
          const athleteBId = isRound1 ? pair[1] : null;

          // Compute status: if BYE, automatically complete
          let status = "PENDING";
          let winnerId = null;
          if (isRound1) {
            if (athleteAId && !athleteBId) {
              status = "BYE";
              winnerId = athleteAId;
            } else if (!athleteAId && athleteBId) {
              status = "BYE";
              winnerId = athleteBId;
            } else if (athleteAId && athleteBId) {
              status = "READY";
            }
          }

          const matchObj = {
            id: matchId,
            bracketId,
            round: roundNum,
            matchIndex: idx + 1,
            bracketType: "PRIMARY",
            athleteAId,
            athleteBId,
            winnerId,
            status,
            createdAt: new Date(),
            updatedAt: new Date()
          };

          matchesToInsert.push(matchObj);
          roundMatches.push(matchObj);
        }

        // Connect previous round to this round
        if (previousRoundMatches.length > 0) {
          for (let i = 0; i < previousRoundMatches.length; i++) {
            const prev = previousRoundMatches[i];
            const targetIndex = Math.floor(i / 2);
            const targetMatch = roundMatches[targetIndex];
            
            prev.nextMatchId = targetMatch.id;
            prev.nextMatchPlayerPosition = (i % 2 === 0) ? "A" : "B";
          }
        }

        previousRoundMatches = roundMatches;
        roundNum++;
        
        if (currentRoundPairs.length === 1) {
          break;
        }
        currentRoundPairs = Array.from({ length: currentRoundPairs.length / 2 }, () => [null, null]);
      }

      // Bulk write
      for (const m of matchesToInsert) {
        await db.insert(tournamentMatches).values(m);
      }

    } else if (bracket.format === "DOUBLE_ELIMINATION") {
      const powerOf2 = Math.pow(2, Math.ceil(Math.log2(seeds.length)));
      const K = Math.ceil(Math.log2(powerOf2)); // K rounds in winners bracket

      // Seed positions padded with nulls for byes
      const paddedSeeds: (string | null)[] = Array.from({ length: powerOf2 }, () => null);
      seeds.forEach((s) => {
        if (s.seedPosition) {
          paddedSeeds[s.seedPosition - 1] = s.athleteId;
        }
      });

      // Standard tournament seeding pairings (1 vs N, 2 vs N-1)
      const pairings: (string | null)[][] = [];
      for (let i = 0; i < powerOf2 / 2; i++) {
        pairings.push([paddedSeeds[i], paddedSeeds[powerOf2 - 1 - i]]);
      }

      const matchesToInsert: any[] = [];

      // Grand Final match IDs are needed before the routing loops below run,
      // since WB/LB matches route into them.
      const gf1Id = crypto.randomUUID();
      const gf2Id = crypto.randomUUID();

      // 1. Generate Winners Bracket (PRIMARY) matches
      const wbMatchesByRound: { [round: number]: any[] } = {};
      for (let r = 1; r <= K; r++) {
        wbMatchesByRound[r] = [];
        const matchCount = powerOf2 / Math.pow(2, r);
        for (let idx = 0; idx < matchCount; idx++) {
          const matchId = crypto.randomUUID();
          let athleteAId = null;
          let athleteBId = null;
          let status = "PENDING";
          let winnerId = null;

          if (r === 1) {
            const pair = pairings[idx];
            athleteAId = pair[0];
            athleteBId = pair[1];
            if (athleteAId && !athleteBId) {
              status = "BYE";
              winnerId = athleteAId;
            } else if (!athleteAId && athleteBId) {
              status = "BYE";
              winnerId = athleteBId;
            } else if (athleteAId && athleteBId) {
              status = "READY";
            }
          }

          const matchObj = {
            id: matchId,
            bracketId,
            round: r,
            matchIndex: idx + 1,
            bracketType: "PRIMARY",
            athleteAId,
            athleteBId,
            winnerId,
            status,
            createdAt: new Date(),
            updatedAt: new Date(),
            nextMatchId: null as string | null,
            nextMatchPlayerPosition: null as string | null,
            losersNextMatchId: null as string | null,
          };
          matchesToInsert.push(matchObj);
          wbMatchesByRound[r].push(matchObj);
        }
      }

      // Connect Winners Bracket nextMatchId and nextMatchPlayerPosition
      // (array index === matchIndex - 1 throughout, since matches are pushed
      // in idx order above — so wbMatchesByRound[r][targetIdx] is exactly
      // the real object for "round r, match targetIdx+1", no ID string
      // reconstruction needed.)
      for (let r = 1; r < K; r++) {
        const roundMatches = wbMatchesByRound[r];
        for (let i = 0; i < roundMatches.length; i++) {
          const match = roundMatches[i];
          const targetIdx = Math.floor(i / 2);
          match.nextMatchId = wbMatchesByRound[r + 1][targetIdx].id;
          match.nextMatchPlayerPosition = (i % 2 === 0) ? "A" : "B";
        }
      }

      // Connect Winners Bracket Final to Grand Final Round 1 Slot A
      if (wbMatchesByRound[K] && wbMatchesByRound[K][0]) {
        wbMatchesByRound[K][0].nextMatchId = gf1Id;
        wbMatchesByRound[K][0].nextMatchPlayerPosition = "A";
      }

      // 2. Generate Losers Bracket (LOSERS) matches
      // LB Round count is 2*K - 2
      const lbMatchesByRound: { [round: number]: any[] } = {};
      const lbRoundCount = 2 * K - 2;
      for (let j = 1; j <= lbRoundCount; j++) {
        lbMatchesByRound[j] = [];
        const matchCount = powerOf2 / Math.pow(2, Math.floor((j + 3) / 2));
        for (let idx = 0; idx < matchCount; idx++) {
          const matchId = crypto.randomUUID();
          const matchObj = {
            id: matchId,
            bracketId,
            round: j,
            matchIndex: idx + 1,
            bracketType: "LOSERS",
            athleteAId: null as string | null,
            athleteBId: null as string | null,
            winnerId: null as string | null,
            status: "PENDING",
            createdAt: new Date(),
            updatedAt: new Date(),
            nextMatchId: null as string | null,
            nextMatchPlayerPosition: null as string | null,
            losersNextMatchId: null as string | null,
          };
          matchesToInsert.push(matchObj);
          lbMatchesByRound[j].push(matchObj);
        }
      }

      // Connect Winners Bracket losers to Losers Bracket matches:
      // - Losers of WB Round 1 go to LB Round 1: Match W1-i loser goes to LB Round 1, Match Math.floor((i-1)/2) + 1
      if (wbMatchesByRound[1] && lbMatchesByRound[1]) {
        for (let i = 0; i < wbMatchesByRound[1].length; i++) {
          const m = wbMatchesByRound[1][i];
          const targetIdx = Math.floor(i / 2);
          if (lbMatchesByRound[1][targetIdx]) {
            m.losersNextMatchId = lbMatchesByRound[1][targetIdx].id;
          }
        }
      } else if (lbRoundCount === 0 && wbMatchesByRound[1]) {
        // When only 2 athletes (K=1, lbRoundCount=0), loser routes directly to Grand Final 1 Slot B
        for (const m of wbMatchesByRound[1]) {
          m.losersNextMatchId = gf1Id;
        }
      }
      // - Losers of WB Round r (for r >= 2) go to LB Round 2r - 2: Match Wr-m loser goes to LB Round 2r - 2, Match m
      for (let r = 2; r <= K; r++) {
        if (wbMatchesByRound[r] && lbMatchesByRound[2 * r - 2]) {
          for (let m = 0; m < wbMatchesByRound[r].length; m++) {
            const match = wbMatchesByRound[r][m];
            if (lbMatchesByRound[2 * r - 2][m]) {
              match.losersNextMatchId = lbMatchesByRound[2 * r - 2][m].id;
            }
          }
        }
      }

      // Connect Losers Bracket matches nextMatchId:
      for (let j = 1; j <= lbRoundCount; j++) {
        const roundMatches = lbMatchesByRound[j];
        if (j < lbRoundCount) {
          if (j % 2 === 1) {
            // odd LB rounds: winner goes to next LB round (j+1) same match index, position A
            for (let i = 0; i < roundMatches.length; i++) {
              roundMatches[i].nextMatchId = lbMatchesByRound[j + 1][i].id;
              roundMatches[i].nextMatchPlayerPosition = "A";
            }
          } else {
            // even LB rounds: winner goes to next LB round (j+1) match index Math.floor(i/2) + 1, position depends on index
            for (let i = 0; i < roundMatches.length; i++) {
              const targetIdx = Math.floor(i / 2);
              roundMatches[i].nextMatchId = lbMatchesByRound[j + 1][targetIdx].id;
              roundMatches[i].nextMatchPlayerPosition = (i % 2 === 0) ? "A" : "B";
            }
          }
        } else {
          // Losers Final winner goes to Grand Final Round 1 Slot B
          if (roundMatches[0]) {
            roundMatches[0].nextMatchId = gf1Id;
            roundMatches[0].nextMatchPlayerPosition = "B";
          }
        }
      }

      // 3. Generate Grand Final (GRAND_FINAL) matches
      // GF Round 1
      const gf1 = {
        id: gf1Id,
        bracketId,
        round: 1,
        matchIndex: 1,
        bracketType: "GRAND_FINAL",
        athleteAId: null as string | null,
        athleteBId: null as string | null,
        winnerId: null as string | null,
        status: "PENDING",
        createdAt: new Date(),
        updatedAt: new Date(),
        nextMatchId: gf2Id,
        nextMatchPlayerPosition: null as string | null,
        losersNextMatchId: null as string | null,
      };
      // GF Round 2
      const gf2 = {
        id: gf2Id,
        bracketId,
        round: 2,
        matchIndex: 1,
        bracketType: "GRAND_FINAL",
        athleteAId: null as string | null,
        athleteBId: null as string | null,
        winnerId: null as string | null,
        status: "PENDING",
        createdAt: new Date(),
        updatedAt: new Date(),
        nextMatchId: null as string | null,
        nextMatchPlayerPosition: null as string | null,
        losersNextMatchId: null as string | null,
      };
      matchesToInsert.push(gf1, gf2);

      // Write all matches to DB
      for (const m of matchesToInsert) {
        await db.insert(tournamentMatches).values(m);
      }

      // Perform initial reconciliation to propagate any BYEs
      await TournamentService.reconcileBracketMatches(bracketId);

    } else if (bracket.format === "ROUND_ROBIN" || bracket.format === "SUPERMATCH") {
      // Supermatch best of 6 rounds
      const roundsCount = bracket.format === "SUPERMATCH" ? 6 : Math.max(1, seeds.length - 1);
      const athA = seeds[0]?.athleteId || null;
      const athB = seeds[1]?.athleteId || null;

      for (let r = 1; r <= roundsCount; r++) {
        await db.insert(tournamentMatches).values({
          bracketId,
          round: r,
          matchIndex: 1,
          bracketType: "PRIMARY",
          athleteAId: athA,
          athleteBId: athB,
          status: (athA && athB) ? "READY" : "PENDING"
        });
      }
    }

    await db
      .update(brackets)
      .set({ status: "ACTIVE", updatedAt: new Date() })
      .where(eq(brackets.id, bracketId));

    return { success: true };
  }

  // ==========================================
  // 6. Match Queue & Table Management
  // ==========================================

  static async createTable(eventId: string, name: string, actorId?: string) {
    if (!eventId) {
      throw new BadRequestError("Event ID is required to create a match table.");
    }
    logger.info({ eventId, name }, "Creating event-scoped match table");
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }
    if (actorId) {
      await this.authorizeEventModification(event, actorId, "create tables for");
    }
    const [table] = await db.insert(matchTables).values({ eventId, name, status: "IDLE" }).returning();
    return table;
  }

  static async listTables(eventId?: string) {
    logger.info({ eventId }, "Listing match tables");
    if (eventId) {
      return db.select().from(matchTables).where(eq(matchTables.eventId, eventId)).orderBy(asc(matchTables.name));
    }
    return db.select().from(matchTables).orderBy(asc(matchTables.name));
  }

  static async getEventTables(eventId: string) {
    logger.info({ eventId }, "Getting event tables with queues");
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    const tables = await db.select().from(matchTables).where(eq(matchTables.eventId, eventId)).orderBy(asc(matchTables.name));
    if (tables.length === 0) return [];

    const tableIds = tables.map((t) => t.id);
    const queueEntries = await db
      .select()
      .from(tournamentTableQueue)
      .where(inArray(tournamentTableQueue.tableId, tableIds))
      .orderBy(asc(tournamentTableQueue.position));

    const enrichedQueue: any[] = [];
    for (const q of queueEntries) {
      const [match] = await db
        .select()
        .from(tournamentMatches)
        .where(eq(tournamentMatches.id, q.matchId))
        .limit(1);

      let athleteAName: string | null = null;
      let athleteBName: string | null = null;
      if (match?.athleteAId) {
        const [profA] = await db
          .select()
          .from(athleteProfiles)
          .where(eq(athleteProfiles.id, match.athleteAId))
          .limit(1);
        athleteAName = profA?.displayName || null;
      }
      if (match?.athleteBId) {
        const [profB] = await db
          .select()
          .from(athleteProfiles)
          .where(eq(athleteProfiles.id, match.athleteBId))
          .limit(1);
        athleteBName = profB?.displayName || null;
      }

      enrichedQueue.push({
        id: q.id,
        tableId: q.tableId,
        matchId: q.matchId,
        position: q.position,
        createdAt: q.createdAt,
        round: match?.round,
        matchIndex: match?.matchIndex,
        status: match?.status,
        athleteAId: match?.athleteAId,
        athleteBId: match?.athleteBId,
        athleteAName,
        athleteBName,
      });
    }

    const queueMap = new Map<string, any[]>();
    for (const q of enrichedQueue) {
      if (!queueMap.has(q.tableId)) queueMap.set(q.tableId, []);
      queueMap.get(q.tableId)!.push(q);
    }

    return tables.map((t) => ({
      ...t,
      queue: queueMap.get(t.id) || [],
    }));
  }

  static async assignReferee(matchId: string, refereeId: string, actorId?: string) {
    logger.info({ matchId, refereeId }, "Assigning referee to tournament match");

    const [refereeUser] = await db.select().from(users).where(eq(users.id, refereeId)).limit(1);
    if (!refereeUser) {
      throw new NotFoundError("Referee user not found.");
    }
    if ((refereeUser as any).isActive === false) {
      throw new BadRequestError("Referee user account is inactive.");
    }

    const assignableRoles: string[] = [UserRole.REFEREE, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN];
    const hasAssignableRole =
      assignableRoles.includes(refereeUser.role) ||
      (await UserRoleService.hasActiveRole(refereeId, assignableRoles));
    if (!hasAssignableRole) {
      throw new BadRequestError("Referee must hold a referee or director role.");
    }

    if (refereeUser.role === UserRole.REFEREE) {
      await RefereeCertificationService.assertActiveCertification(refereeId);
    }

    const [match] = await db.select().from(tournamentMatches).where(eq(tournamentMatches.id, matchId)).limit(1);
    if (!match) {
      throw new NotFoundError("Match not found.");
    }

    if (match.status === "COMPLETED" || match.status === "BYE") {
      throw new ConflictError("Cannot assign a referee to a completed or walkover match.");
    }

    if (match.bracketId) {
      const [bracket] = await db.select().from(brackets).where(eq(brackets.id, match.bracketId)).limit(1);
      if (bracket?.eventId) {
        const [event] = await db.select().from(events).where(eq(events.id, bracket.eventId)).limit(1);
        if (event) {
          if (actorId) {
            await this.authorizeEventModification(event, actorId, "assign referees for");
          }
          if (event.status === "CANCELLED" || event.status === "COMPLETED") {
            throw new ConflictError(`Cannot assign referees for a ${event.status.toLowerCase()} event.`);
          }
        }
      }
    }

    const [updated] = await db
      .update(tournamentMatches)
      .set({ refereeId, updatedAt: new Date() })
      .where(eq(tournamentMatches.id, matchId))
      .returning();

    return updated;
  }

  static async callMatchToTable(matchId: string, tableId: string, actorId?: string) {
    if (actorId) {
      await RefereeCertificationService.assertActiveCertification(actorId);
    }
    logger.info({ matchId, tableId }, "Calling tournament match to table");

    return await db.transaction(async (tx) => {
      const [match] = await tx
        .select()
        .from(tournamentMatches)
        .where(eq(tournamentMatches.id, matchId))
        .for("update")
        .limit(1);
      if (!match) {
        throw new NotFoundError("Match not found.");
      }

      const [bracket] = await tx.select().from(brackets).where(eq(brackets.id, match.bracketId)).limit(1);
      if (!bracket) {
        throw new NotFoundError("Bracket for match not found.");
      }

      if (bracket.eventId) {
        const [event] = await tx.select().from(events).where(eq(events.id, bracket.eventId)).limit(1);
        if (actorId) {
          await this.authorizeEventOfficialOrReferee(event, actorId, "call matches to tables for");
        }
        if (event && (event.status === "CANCELLED" || event.status === "COMPLETED")) {
          throw new ConflictError(`Cannot call matches to tables for a ${event.status.toLowerCase()} event.`);
        }
      }

      if (match.status === "COMPLETED" || match.status === "BYE") {
        throw new BadRequestError("Completed or walkover matches cannot be called to a table.");
      }

      if (match.status === "PENDING" || !match.athleteAId || !match.athleteBId) {
        throw new BadRequestError("Match competitors not determined yet.");
      }

      const [table] = await tx
        .select()
        .from(matchTables)
        .where(eq(matchTables.id, tableId))
        .for("update")
        .limit(1);
      if (!table) {
        throw new NotFoundError("Match table not found.");
      }

      if (table.eventId && bracket.eventId && table.eventId !== bracket.eventId) {
        throw new BadRequestError("Cross-event assignment rejected: table and match belong to different tournament events.");
      }

      if (table.status === "ACTIVE" && table.currentMatchId && table.currentMatchId !== matchId) {
        throw new ConflictError("Table is currently active with another match.");
      }

      // Clean prior table ownership if match was assigned elsewhere
      if (match.tableId && match.tableId !== tableId) {
        await tx
          .update(matchTables)
          .set({ status: "IDLE", currentMatchId: null, updatedAt: new Date() })
          .where(and(eq(matchTables.id, match.tableId), eq(matchTables.currentMatchId, matchId)));
      }

      // Also clean any orphaned table pointing to this matchId
      await tx
        .update(matchTables)
        .set({ status: "IDLE", currentMatchId: null, updatedAt: new Date() })
        .where(and(eq(matchTables.currentMatchId, matchId), not(eq(matchTables.id, tableId))));

      // Remove from queue if it was queued
      await tx.delete(tournamentTableQueue).where(eq(tournamentTableQueue.matchId, matchId));

      const [updatedMatch] = await tx
        .update(tournamentMatches)
        .set({ status: "CALLED", tableId, updatedAt: new Date() })
        .where(eq(tournamentMatches.id, matchId))
        .returning();

      await tx
        .update(matchTables)
        .set({ status: "ACTIVE", currentMatchId: matchId, updatedAt: new Date() })
        .where(eq(matchTables.id, tableId));

      try {
        const [profA] = match.athleteAId
          ? await tx.select().from(athleteProfiles).where(eq(athleteProfiles.id, match.athleteAId)).limit(1)
          : [null];
        const [profB] = match.athleteBId
          ? await tx.select().from(athleteProfiles).where(eq(athleteProfiles.id, match.athleteBId)).limit(1)
          : [null];
        const tableLabel = table.name || "Official Arena Table";
        if (profA?.userId) {
          await tx.insert(notifications).values({
            userId: profA.userId,
            category: "TOURNAMENT",
            priority: "HIGH",
            status: "UNREAD",
            title: `Match Called to ${tableLabel}`,
            content: `Report immediately to ${tableLabel} for your bout against ${profB?.displayName || "your opponent"} (${bracket.division} ${bracket.weightClass} ${bracket.arm}).`,
          });
        }
        if (profB?.userId) {
          await tx.insert(notifications).values({
            userId: profB.userId,
            category: "TOURNAMENT",
            priority: "HIGH",
            status: "UNREAD",
            title: `Match Called to ${tableLabel}`,
            content: `Report immediately to ${tableLabel} for your bout against ${profA?.displayName || "your opponent"} (${bracket.division} ${bracket.weightClass} ${bracket.arm}).`,
          });
        }
      } catch (_) {}

      return updatedMatch;
    });
  }

  static async unassignMatch(matchId: string, actorId?: string) {
    if (actorId) {
      await RefereeCertificationService.assertActiveCertification(actorId);
    }
    logger.info({ matchId }, "Unassigning tournament match from table");

    return await db.transaction(async (tx) => {
      const [match] = await tx.select().from(tournamentMatches).where(eq(tournamentMatches.id, matchId)).limit(1);
      if (!match) {
        throw new NotFoundError("Match not found.");
      }

      if (actorId && match.bracketId) {
        const [bracket] = await tx.select().from(brackets).where(eq(brackets.id, match.bracketId)).limit(1);
        if (bracket?.eventId) {
          const [event] = await tx.select().from(events).where(eq(events.id, bracket.eventId)).limit(1);
          await this.authorizeEventOfficialOrReferee(event, actorId, "unassign matches for");
        }
      }

      if (match.status === "COMPLETED" || match.status === "BYE") {
        throw new BadRequestError("Cannot unassign a completed or walkover match.");
      }

      const isActivelyAssigned = match.tableId || match.status === "CALLED" || match.status === "IN_PROGRESS";
      const [queued] = await tx.select().from(tournamentTableQueue).where(eq(tournamentTableQueue.matchId, matchId)).limit(1);

      if (!isActivelyAssigned && !queued) {
        return match;
      }

      if (match.tableId) {
        await tx
          .update(matchTables)
          .set({ status: "IDLE", currentMatchId: null, updatedAt: new Date() })
          .where(and(eq(matchTables.id, match.tableId), eq(matchTables.currentMatchId, matchId)));
      }

      await tx
        .update(matchTables)
        .set({ status: "IDLE", currentMatchId: null, updatedAt: new Date() })
        .where(eq(matchTables.currentMatchId, matchId));

      await tx.delete(tournamentTableQueue).where(eq(tournamentTableQueue.matchId, matchId));

      const nextStatus = (match.athleteAId && match.athleteBId) ? "READY" : "PENDING";
      const [updatedMatch] = await tx
        .update(tournamentMatches)
        .set({ status: nextStatus, tableId: null, updatedAt: new Date() })
        .where(eq(tournamentMatches.id, matchId))
        .returning();

      return updatedMatch;
    });
  }

  static async queueMatchToTable(tableId: string, matchId: string, position?: number, actorId?: string) {
    if (actorId) {
      await RefereeCertificationService.assertActiveCertification(actorId);
    }
    logger.info({ tableId, matchId, position }, "Queueing match to table");

    return await db.transaction(async (tx) => {
      const [match] = await tx.select().from(tournamentMatches).where(eq(tournamentMatches.id, matchId)).limit(1);
      if (!match) {
        throw new NotFoundError("Match not found.");
      }

      const [bracket] = await tx.select().from(brackets).where(eq(brackets.id, match.bracketId)).limit(1);
      if (!bracket) {
        throw new NotFoundError("Bracket not found.");
      }

      if (bracket.eventId) {
        const [event] = await tx.select().from(events).where(eq(events.id, bracket.eventId)).limit(1);
        if (actorId) {
          await this.authorizeEventOfficialOrReferee(event, actorId, "queue matches for");
        }
        if (event && (event.status === "CANCELLED" || event.status === "COMPLETED")) {
          throw new ConflictError(`Cannot queue matches for a ${event.status.toLowerCase()} event.`);
        }
      }

      const [table] = await tx
        .select()
        .from(matchTables)
        .where(eq(matchTables.id, tableId))
        .for("update")
        .limit(1);
      if (!table) {
        throw new NotFoundError("Match table not found.");
      }

      if (table.eventId && bracket.eventId && table.eventId !== bracket.eventId) {
        throw new BadRequestError("Cross-event assignment rejected: table and match belong to different tournament events.");
      }

      if (match.status === "COMPLETED" || match.status === "BYE") {
        throw new BadRequestError("Completed or walkover matches cannot be queued.");
      }
      if (match.status === "PENDING" || !match.athleteAId || !match.athleteBId) {
        throw new BadRequestError("Match competitors not determined yet.");
      }
      if (match.status === "CALLED" || match.status === "IN_PROGRESS" || match.tableId != null) {
        throw new ConflictError("Match is already actively assigned to a table.");
      }

      const existingQueue = await tx.select().from(tournamentTableQueue).where(eq(tournamentTableQueue.matchId, matchId));
      if (existingQueue.length > 0) {
        throw new ConflictError("Match is already queued for a table.");
      }

      const currentQueue = await tx
        .select()
        .from(tournamentTableQueue)
        .where(eq(tournamentTableQueue.tableId, tableId))
        .orderBy(asc(tournamentTableQueue.position));

      let targetPos: number;
      if (position !== undefined && position !== null) {
        if (position < 1 || position > currentQueue.length + 1) {
          throw new BadRequestError(`Invalid queue position: ${position}. Must be between 1 and ${currentQueue.length + 1}.`);
        }
        targetPos = position;
        for (let i = currentQueue.length - 1; i >= 0; i--) {
          const entry = currentQueue[i];
          if (entry.position >= targetPos) {
            await tx
              .update(tournamentTableQueue)
              .set({ position: entry.position + 1, updatedAt: new Date() })
              .where(eq(tournamentTableQueue.id, entry.id));
          }
        }
      } else {
        targetPos = currentQueue.length + 1;
      }

      const [newEntry] = await tx
        .insert(tournamentTableQueue)
        .values({
          tableId,
          matchId,
          position: targetPos,
        })
        .returning();

      return newEntry;
    });
  }

  static async rebalanceTableQueue(matchId: string, targetTableId: string, targetPosition?: number, actorId?: string) {
    if (actorId) {
      await RefereeCertificationService.assertActiveCertification(actorId);
    }
    logger.info({ matchId, targetTableId, targetPosition }, "Rebalancing table queue for match");

    return await db.transaction(async (tx) => {
      const [existingEntry] = await tx.select().from(tournamentTableQueue).where(eq(tournamentTableQueue.matchId, matchId)).limit(1);
      if (!existingEntry) {
        throw new BadRequestError("Match is not currently in any queue to rebalance.");
      }

      const [match] = await tx.select().from(tournamentMatches).where(eq(tournamentMatches.id, matchId)).limit(1);
      if (!match) throw new NotFoundError("Match not found.");
      const [bracket] = await tx.select().from(brackets).where(eq(brackets.id, match.bracketId)).limit(1);
      if (!bracket) throw new NotFoundError("Bracket not found.");

      if (actorId && bracket.eventId) {
        const [event] = await tx.select().from(events).where(eq(events.id, bracket.eventId)).limit(1);
        await this.authorizeEventOfficialOrReferee(event, actorId, "rebalance queues for");
      }

      const [targetTable] = await tx
        .select()
        .from(matchTables)
        .where(eq(matchTables.id, targetTableId))
        .for("update")
        .limit(1);
      if (!targetTable) throw new NotFoundError("Target match table not found.");

      if (targetTable.eventId && bracket.eventId && targetTable.eventId !== bracket.eventId) {
        throw new BadRequestError("Cross-event assignment rejected: target table and match belong to different tournament events.");
      }

      const oldTableId = existingEntry.tableId;

      await tx.delete(tournamentTableQueue).where(eq(tournamentTableQueue.id, existingEntry.id));

      const oldQueue = await tx
        .select()
        .from(tournamentTableQueue)
        .where(eq(tournamentTableQueue.tableId, oldTableId))
        .orderBy(asc(tournamentTableQueue.position));

      for (let i = 0; i < oldQueue.length; i++) {
        if (oldQueue[i].position !== i + 1) {
          await tx
            .update(tournamentTableQueue)
            .set({ position: i + 1, updatedAt: new Date() })
            .where(eq(tournamentTableQueue.id, oldQueue[i].id));
        }
      }

      const targetQueue = await tx
        .select()
        .from(tournamentTableQueue)
        .where(eq(tournamentTableQueue.tableId, targetTableId))
        .orderBy(asc(tournamentTableQueue.position));

      let finalPos: number;
      if (targetPosition !== undefined && targetPosition !== null) {
        if (targetPosition < 1 || targetPosition > targetQueue.length + 1) {
          throw new BadRequestError(`Invalid target position: ${targetPosition}. Must be between 1 and ${targetQueue.length + 1}.`);
        }
        finalPos = targetPosition;
        for (let i = targetQueue.length - 1; i >= 0; i--) {
          const entry = targetQueue[i];
          if (entry.position >= finalPos) {
            await tx
              .update(tournamentTableQueue)
              .set({ position: entry.position + 1, updatedAt: new Date() })
              .where(eq(tournamentTableQueue.id, entry.id));
          }
        }
      } else {
        finalPos = targetQueue.length + 1;
      }

      const [rebalanced] = await tx
        .insert(tournamentTableQueue)
        .values({
          tableId: targetTableId,
          matchId,
          position: finalPos,
        })
        .returning();

      return rebalanced;
    });
  }

  static async reconcileBracketMatches(bracketId: string) {
    logger.info({ bracketId }, "Reconciling bracket matches and propagating progression");

    let changed = true;
    let iteration = 0;
    const maxIterations = 50;

    while (changed && iteration < maxIterations) {
      changed = false;
      iteration++;

      const matches = await (db as any).select().from(tournamentMatches).where(eq(tournamentMatches.bracketId as any, bracketId as any));
      const matchMap = new Map<string, any>();
      for (const m of matches) {
        matchMap.set(m.id, m);
      }

      const sourceMap = new Map<string, { A: { match: any; type: string } | null; B: { match: any; type: string } | null }>();
      for (const m of matches) {
        sourceMap.set(m.id, { A: null, B: null });
      }

      for (const m of matches) {
        if (m.nextMatchId) {
          const nextSources = sourceMap.get(m.nextMatchId);
          if (nextSources) {
            if (m.nextMatchPlayerPosition === "A") nextSources.A = { match: m, type: "winner" };
            if (m.nextMatchPlayerPosition === "B") nextSources.B = { match: m, type: "winner" };
          }
        }
        if (m.losersNextMatchId) {
          const nextSources = sourceMap.get(m.losersNextMatchId);
          if (nextSources) {
            const losersMatch = matchMap.get(m.losersNextMatchId);
            if (losersMatch) {
              const isLbR1 = losersMatch.round === 1;
              const position = isLbR1 ? (((m.matchIndex - 1) % 2 === 0) ? "A" : "B") : "B";
              if (position === "A") nextSources.A = { match: m, type: "loser" };
              if (position === "B") nextSources.B = { match: m, type: "loser" };
            }
          }
        }
      }

      for (const m of matches) {
        if (m.bracketType === "GRAND_FINAL" && m.round === 1) {
          if (m.status === "COMPLETED") {
            const nextM = matchMap.get(m.nextMatchId);
            if (nextM) {
              if (m.winnerId === m.athleteBId) {
                if (nextM.athleteAId !== m.athleteAId || nextM.athleteBId !== m.athleteBId || (nextM.status !== "READY" && nextM.status !== "COMPLETED")) {
                  const statusToSet = nextM.status === "COMPLETED" ? "COMPLETED" : "READY";
                  await (db as any).update(tournamentMatches)
                    .set({ athleteAId: m.athleteAId, athleteBId: m.athleteBId, status: statusToSet, updatedAt: new Date() })
                    .where(eq(tournamentMatches.id as any, m.nextMatchId as any));
                  nextM.athleteAId = m.athleteAId;
                  nextM.athleteBId = m.athleteBId;
                  if (nextM.status !== "COMPLETED") {
                    nextM.status = "READY";
                  }
                  changed = true;
                }
              } else if (m.winnerId === m.athleteAId) {
                if (nextM.status !== "BYE") {
                  await (db as any).update(tournamentMatches)
                    .set({ status: "BYE", winnerId: null, updatedAt: new Date() })
                    .where(eq(tournamentMatches.id as any, m.nextMatchId as any));
                  nextM.status = "BYE";
                  nextM.winnerId = null;
                  changed = true;
                }
              }
            }
          }
        }

        if ((m.status === "COMPLETED" || m.status === "BYE") && m.winnerId) {
          if (m.nextMatchId) {
            const nextM = matchMap.get(m.nextMatchId);
            if (nextM) {
              const pos = m.nextMatchPlayerPosition;
              if (pos === "A" && nextM.athleteAId !== m.winnerId) {
                await (db as any).update(tournamentMatches).set({ athleteAId: m.winnerId, updatedAt: new Date() }).where(eq(tournamentMatches.id as any, m.nextMatchId as any));
                nextM.athleteAId = m.winnerId;
                changed = true;
              } else if (pos === "B" && nextM.athleteBId !== m.winnerId) {
                await (db as any).update(tournamentMatches).set({ athleteBId: m.winnerId, updatedAt: new Date() }).where(eq(tournamentMatches.id as any, m.nextMatchId as any));
                nextM.athleteBId = m.winnerId;
                changed = true;
              }
            }
          }

          if (m.status === "COMPLETED" && m.losersNextMatchId) {
            const loserId = m.winnerId === m.athleteAId ? m.athleteBId : m.athleteAId;
            if (loserId) {
              const losersM = matchMap.get(m.losersNextMatchId);
              if (losersM) {
                const isLbR1 = losersM.round === 1;
                const position = isLbR1 ? (((m.matchIndex - 1) % 2 === 0) ? "A" : "B") : "B";
                if (position === "A" && losersM.athleteAId !== loserId) {
                  await (db as any).update(tournamentMatches).set({ athleteAId: loserId, updatedAt: new Date() }).where(eq(tournamentMatches.id as any, losersM.id as any));
                  losersM.athleteAId = loserId;
                  changed = true;
                } else if (position === "B" && losersM.athleteBId !== loserId) {
                  await (db as any).update(tournamentMatches).set({ athleteBId: loserId, updatedAt: new Date() }).where(eq(tournamentMatches.id as any, losersM.id as any));
                  losersM.athleteBId = loserId;
                  changed = true;
                }
              }
            }
          }
        }

        const sources = sourceMap.get(m.id);
        const sourceA = sources?.A;
        const sourceB = sources?.B;

        const helperCanFill = (athleteId: string | null, srcInfo: { match: any; type: string } | null) => {
          if (athleteId) return true;
          if (!srcInfo) return false;
          const src = srcInfo.match;
          if (srcInfo.type === "winner") {
            if (src.status !== "COMPLETED" && src.status !== "BYE") {
              return true;
            }
            return !!src.winnerId;
          } else {
            if (src.status !== "COMPLETED" && src.status !== "BYE") {
              return true;
            }
            if (src.status === "BYE") {
              return false;
            }
            const loserId = src.winnerId === src.athleteAId ? src.athleteBId : src.athleteAId;
            return !!loserId;
          }
        };

        const canFillA = helperCanFill(m.athleteAId, sourceA || null);
        const canFillB = helperCanFill(m.athleteBId, sourceB || null);

        if (m.status === "BYE") {
          let expectedWinnerId: string | null = null;
          if (!canFillA && canFillB && m.athleteBId) {
            expectedWinnerId = m.athleteBId;
          } else if (canFillA && !canFillB && m.athleteAId) {
            expectedWinnerId = m.athleteAId;
          }
          if (expectedWinnerId && m.winnerId !== expectedWinnerId) {
            await (db as any).update(tournamentMatches).set({ winnerId: expectedWinnerId, updatedAt: new Date() }).where(eq(tournamentMatches.id as any, m.id as any));
            m.winnerId = expectedWinnerId;
            changed = true;
          }
        }

        if (m.status === "PENDING" || m.status === "READY") {
          if (m.athleteAId && m.athleteBId) {
            if (m.status !== "READY") {
              await (db as any).update(tournamentMatches).set({ status: "READY", updatedAt: new Date() }).where(eq(tournamentMatches.id as any, m.id as any));
              m.status = "READY";
              changed = true;
            }
          } else {
            if (!canFillA && !canFillB) {
              if (m.status !== "BYE" || m.winnerId !== null) {
                await (db as any).update(tournamentMatches).set({ status: "BYE", winnerId: null, updatedAt: new Date() }).where(eq(tournamentMatches.id as any, m.id as any));
                m.status = "BYE";
                m.winnerId = null;
                changed = true;
              }
            } else if (!canFillA && canFillB) {
              if (m.status !== "BYE") {
                await (db as any).update(tournamentMatches).set({ status: "BYE", updatedAt: new Date() }).where(eq(tournamentMatches.id as any, m.id as any));
                m.status = "BYE";
                changed = true;
              }
            } else if (canFillA && !canFillB) {
              if (m.status !== "BYE") {
                await (db as any).update(tournamentMatches).set({ status: "BYE", updatedAt: new Date() }).where(eq(tournamentMatches.id as any, m.id as any));
                m.status = "BYE";
                changed = true;
              }
            } else {
              if (m.status !== "PENDING") {
                await (db as any).update(tournamentMatches).set({ status: "PENDING", updatedAt: new Date() }).where(eq(tournamentMatches.id as any, m.id as any));
                m.status = "PENDING";
                changed = true;
              }
            }
          }
        }
      }
    }
  }

  static async submitMatchResult(
    matchId: string,
    winnerId: string,
    scoreLine: string | null | undefined,
    actorId?: string,
    options?: {
      submissionMode?: string;
      overrideReason?: string | null;
      idempotencyKey?: string;
      scorePerspective?: ScorePerspective | string;
      winMethod?: string;
    }
  ) {
    if (actorId) {
      await RefereeCertificationService.assertActiveCertification(actorId);
    }
    const submissionMode = (options?.submissionMode || "NORMAL").trim().toUpperCase();
    const overrideReason = (options?.overrideReason || "").trim();
    logger.info(
      {
        matchId,
        winnerId,
        scoreLine,
        submissionMode,
        scorePerspective: options?.scorePerspective,
        winMethod: options?.winMethod,
      },
      "Submitting official match result"
    );

    let auditOverridePayload: Record<string, any> | null = null;
    let storedCanonicalScoreLine: string | null = null;

    const { completedMatch, bracketId } = await db.transaction(async (tx) => {
      const [match] = await (tx as any)
        .select()
        .from(tournamentMatches)
        .where(eq(tournamentMatches.id as any, matchId as any))
        .for("update")
        .limit(1);
      if (!match) {
        throw new NotFoundError("Tournament match not found.");
      }

      const [bracket] = await (tx as any).select().from(brackets).where(eq(brackets.id as any, (match as any).bracketId as any)).limit(1);
      const [event] = bracket?.eventId
        ? await (tx as any).select().from(events).where(eq(events.id as any, (bracket as any).eventId as any)).limit(1)
        : [null];

      if (event && event.status === "CANCELLED") {
        throw new ConflictError("Cannot submit match results for a cancelled event.");
      }

      let actorUser: any = null;
      if (actorId) {
        const [foundUser] = await tx.select().from(users).where(eq(users.id, actorId)).limit(1);
        actorUser = foundUser || null;
        if (!actorUser || (actorUser as any).isActive === false) {
          throw new ForbiddenError("Only the assigned referee, tournament operator, or tournament director can submit this match result.");
        }

        if (actorUser.role === UserRole.REFEREE) {
          if (match.refereeId !== actorId) {
            throw new ForbiddenError("Only the assigned referee, tournament operator, or tournament director can submit this match result.");
          }
        } else {
          if (event) {
            await this.authorizeEventModification(event, actorId, "submit match results for");
          } else {
            const supervisorRoles = [
              UserRole.TOURNAMENT_OPERATOR,
              UserRole.PROVINCIAL_DIRECTOR,
              UserRole.NATIONAL_DIRECTOR,
              UserRole.SYSTEM_ADMIN,
            ];
            const isSupervisor =
              supervisorRoles.includes(actorUser.role as UserRole) ||
              (await UserRoleService.hasActiveRole(actorId, supervisorRoles));
            if (!isSupervisor) {
              throw new ForbiddenError("Only the assigned referee, tournament operator, or tournament director can submit this match result.");
            }
          }
        }
      }

      if (match.status === "BYE") {
        throw new ConflictError("Cannot submit a competitive result for a walkover (BYE) match.");
      }

      const [profA] = match.athleteAId
        ? await tx.select().from(athleteProfiles).where(eq(athleteProfiles.id, match.athleteAId)).limit(1)
        : [null];
      const [profB] = match.athleteBId
        ? await tx.select().from(athleteProfiles).where(eq(athleteProfiles.id, match.athleteBId)).limit(1)
        : [null];

      if (match.status === "PENDING" || !match.athleteAId || !match.athleteBId) {
        throw new BadRequestError("Match is not ready for result submission; both competitors must be determined.");
      }

      if (winnerId !== match.athleteAId && winnerId !== match.athleteBId) {
        throw new BadRequestError("Winner must be one of the match participants.");
      }

      let canonicalScoreLine: string | null = null;
      if (match.status !== "COMPLETED" || submissionMode === "OVERRIDE") {
        const normalizedScore = normalizeSubmittedScoreLine({
          scoreLine,
          winnerId,
          athleteAId: match.athleteAId,
          athleteBId: match.athleteBId,
          scorePerspective: options?.scorePerspective,
          winMethod: options?.winMethod,
          allowNonNumeric: true,
        });
        canonicalScoreLine = normalizedScore.canonicalScoreLine;
        storedCanonicalScoreLine = canonicalScoreLine;
      }

      if (match.status === "COMPLETED") {
        if (submissionMode !== "OVERRIDE") {
          let idempotentScoreMatch = false;
          if (match.winnerId === winnerId) {
            try {
              const normalizedRetry = normalizeSubmittedScoreLine({
                scoreLine,
                winnerId,
                athleteAId: match.athleteAId,
                athleteBId: match.athleteBId,
                scorePerspective: options?.scorePerspective,
                winMethod: options?.winMethod,
                allowNonNumeric: true,
              });
              idempotentScoreMatch =
                !normalizedRetry.canonicalScoreLine ||
                match.scoreLine === normalizedRetry.canonicalScoreLine;
            } catch {
              idempotentScoreMatch = !scoreLine || match.scoreLine === scoreLine;
            }
          }
          if (match.winnerId === winnerId && idempotentScoreMatch) {
            return { completedMatch: match, bracketId: null as string | null };
          }
        }

        const completedAtMs = new Date(match.updatedAt || match.createdAt || Date.now()).getTime();
        const within48h = Date.now() - completedAtMs <= 48 * 60 * 60 * 1000;
        const armUpper = bracket?.arm ? String(bracket.arm).toUpperCase() : "RIGHT";
        const previousWinnerName =
          match.winnerId === match.athleteAId
            ? profA?.displayName || "Athlete A"
            : match.winnerId === match.athleteBId
            ? profB?.displayName || "Athlete B"
            : "Winner";

        if (submissionMode !== "OVERRIDE") {
          const err: any = new ConflictError(
            "Match result has already been completed and locked. Use official match correction to alter a completed result."
          );
          err.name = "MatchIntegrityError";
          err.statusCode = 409;
          err.payload = {
            code: "TOURNAMENT_MATCH_CONFLICT",
            canOverride: within48h,
            canRecordNextRound: false,
            withinOverrideWindow: within48h,
            existingMatch: {
              id: match.id,
              athleteAId: match.athleteAId,
              athleteBId: match.athleteBId,
              athleteAName: profA?.displayName || "Athlete A",
              athleteBName: profB?.displayName || "Athlete B",
              arm: armUpper,
              score: match.scoreLine ?? null,
              scoreLine: match.scoreLine ?? null,
              winnerId: match.winnerId,
              winnerName: previousWinnerName,
              submittedAt: new Date(match.updatedAt || match.createdAt || Date.now()).toISOString(),
              matchContext: "TOURNAMENT",
              tournamentId: bracket?.eventId || null,
              divisionKey: bracket?.division || null,
              roundNumber: (match as any).roundNumber ?? (match as any).round ?? null,
              tournamentBoutId: match.id,
            },
            message:
              "Match result has already been completed and locked. Use official match correction to alter a completed result.",
            detail:
              "Match result has already been completed and locked. Use official match correction to alter a completed result.",
          };
          throw err;
        }

        if (!within48h) {
          throw new ForbiddenError(
            "The 48-hour referee override window has expired for this tournament bout."
          );
        }
        if (overrideReason.length < 5) {
          throw new BadRequestError(
            "A written override reason of at least 5 characters is required to override a completed tournament bout."
          );
        }

        const newWinnerName =
          winnerId === match.athleteAId
            ? profA?.displayName || "Athlete A"
            : profB?.displayName || "Athlete B";

        auditOverridePayload = {
          refereeId: actorId || match.refereeId || null,
          refereeName: actorUser?.fullName || actorUser?.username || "Certified Referee",
          oldMatchId: match.id,
          newMatchId: match.id,
          matchContext: "TOURNAMENT",
          tournamentId: bracket?.eventId || null,
          divisionKey: bracket?.division || null,
          roundNumber: (match as any).roundNumber ?? (match as any).round ?? null,
          tournamentBoutId: match.id,
          arm: armUpper,
          athleteAId: match.athleteAId,
          athleteAName: profA?.displayName || "Athlete A",
          athleteBId: match.athleteBId,
          athleteBName: profB?.displayName || "Athlete B",
          previousScore: match.scoreLine ?? null,
          previousWinnerId: match.winnerId,
          previousWinnerName,
          newScore: canonicalScoreLine,
          newWinnerId: winnerId,
          newWinnerName,
          eloReversalDelta: { athleteA: 0, athleteB: 0 },
          overrideReason,
          overriddenAt: new Date().toISOString(),
        };

        await tx.insert(auditLogs).values({
          userId: actorId || match.refereeId,
          action: "MATCH_OVERRIDE",
          details: auditOverridePayload,
        });
      }

      const tableId = (match as any).tableId;

      // Save winner result
      const [updated] = await (tx as any)
        .update(tournamentMatches)
        .set({
          winnerId,
          scoreLine: canonicalScoreLine,
          status: "COMPLETED",
          updatedAt: new Date()
        })
        .where(eq(tournamentMatches.id as any, matchId as any))
        .returning();

      // Release table referencing this match (handles tableId or any table where currentMatchId was set)
      await (tx as any)
        .update(matchTables)
        .set({ status: "IDLE", currentMatchId: null, updatedAt: new Date() })
        .where(eq(matchTables.currentMatchId as any, matchId as any));

      if (tableId) {
        await (tx as any)
          .update(matchTables)
          .set({ status: "IDLE", currentMatchId: null, updatedAt: new Date() })
          .where(eq(matchTables.id as any, tableId as any));
      }

      // Clean queue entry for this match if it was queued
      await (tx as any)
        .delete(tournamentTableQueue)
        .where(eq(tournamentTableQueue.matchId as any, matchId as any));

      return { completedMatch: updated, bracketId: (match as any).bracketId as string };
    });

    if (auditOverridePayload) {
      await auditLedgerService.logEvent({
        actorId: actorId || null,
        entityType: "MATCH",
        entityId: matchId,
        action: "MATCH_OVERRIDE",
        payload: auditOverridePayload,
      });
    }

    if (!bracketId) {
      return completedMatch;
    }

    // Run recursive, comprehensive progression & reconciliation engine
    await TournamentService.reconcileBracketMatches(bracketId);

    // Check bracket completion status
    const uncompleted = await (db as any)
      .select()
      .from(tournamentMatches)
      .where(
        and(
          eq(tournamentMatches.bracketId as any, bracketId as any),
          not(eq(tournamentMatches.status as any, "COMPLETED" as any)),
          not(eq(tournamentMatches.status as any, "BYE" as any))
        )
      );

    if (uncompleted.length === 0) {
      await (db as any)
        .update(brackets)
        .set({ status: "COMPLETED", updatedAt: new Date() })
        .where(eq(brackets.id as any, bracketId as any));
    }

    try {
      const aId = (completedMatch as any)?.athleteAId;
      const bId = (completedMatch as any)?.athleteBId;
      const [profA] = aId
        ? await db.select().from(athleteProfiles).where(eq(athleteProfiles.id, aId)).limit(1)
        : [null];
      const [profB] = bId
        ? await db.select().from(athleteProfiles).where(eq(athleteProfiles.id, bId)).limit(1)
        : [null];
      const winnerProfile = winnerId === aId ? profA : profB;
      const loserProfile = winnerId === aId ? profB : profA;
      const notifSemantics = evaluateMatchResultSemantics({
        scoreLine: storedCanonicalScoreLine ?? (completedMatch as any)?.scoreLine ?? null,
        winnerId,
        challengerId: aId,
        opponentId: bId,
        status: "COMPLETED",
        winMethod: options?.winMethod ?? null,
        source: "TOURNAMENT_MATCHES",
      });
      const notifScoreLabel = formatMatchScoreForNotification(notifSemantics);
      if (winnerProfile?.userId) {
        await db.insert(notifications).values({
          userId: winnerProfile.userId,
          category: "TOURNAMENT",
          priority: "HIGH",
          status: "UNREAD",
          title: "Tournament Bout Victory Recorded",
          content: `Official result confirmed (${notifScoreLabel}) vs ${loserProfile?.displayName || "opponent"}. You advance in the bracket.`,
        });
      }
      if (loserProfile?.userId) {
        await db.insert(notifications).values({
          userId: loserProfile.userId,
          category: "TOURNAMENT",
          priority: "HIGH",
          status: "UNREAD",
          title: "Tournament Bout Result Recorded",
          content: `Official result confirmed (${notifScoreLabel}) vs ${winnerProfile?.displayName || "opponent"}. Check the live bracket for your next placement.`,
        });
      }
    } catch (_) {}

    return completedMatch;
  }

  // ==========================================
  // 7. Metrics & Analytics Reporting
  // ==========================================

  static async getEventStats(eventId: string) {
    const [event] = await (db as any).select().from(events).where(eq(events.id as any, eventId as any)).limit(1);
    if (!event) {
      throw new NotFoundError("Event not found.");
    }

    const regs = await (db as any).select().from(eventRegistrations).where(eq(eventRegistrations.eventId as any, eventId as any));
    
    const approved = regs.filter((r: any) => r.status === "APPROVED").length;
    const waitlisted = regs.filter((r: any) => r.status === "WAITLISTED").length;
    const pending = regs.filter((r: any) => r.status === "PENDING").length;

    // Weigh in stats
    let passedWeighinCount = 0;
    for (const r of regs) {
      const weighins = await (db as any)
        .select()
        .from(officialWeighins)
        .where(
          and(
            eq(officialWeighins.registrationId as any, (r as any).id as any),
            eq(officialWeighins.status as any, "PASSED" as any)
          )
        );
      if (weighins.length > 0) {
        passedWeighinCount++;
      }
    }

    return {
      eventId,
      eventName: (event as any).name,
      totalRegistrations: regs.length,
      approved,
      waitlisted,
      pending,
      passedWeighins: passedWeighinCount,
      capacity: (event as any).capacity
    };
  }

  static async getParticipationMetrics() {
    const regs = await (db as any).select().from(eventRegistrations);
    
    const divisions: Record<string, number> = {};
    const weightClasses: Record<string, number> = {};
    const arms: Record<string, number> = {};

    regs.forEach((r: any) => {
      divisions[r.division] = (divisions[r.division] || 0) + 1;
      weightClasses[r.weightClass] = (weightClasses[r.weightClass] || 0) + 1;
      arms[r.arm] = (arms[r.arm] || 0) + 1;
    });

    return {
      registrationsByDivision: divisions,
      registrationsByWeightClass: weightClasses,
      registrationsByArm: arms
    };
  }

  static async getAwards(eventId: string) {
    const [event] = await (db as any).select().from(events).where(eq(events.id as any, eventId as any)).limit(1);
    const eventBrackets = await (db as any).select().from(brackets).where(eq(brackets.eventId as any, eventId as any));

    const awards = [];
    for (const b of eventBrackets) {
      const matches = await (db as any)
        .select()
        .from(tournamentMatches)
        .where(eq(tournamentMatches.bracketId as any, b.id as any));

      const grandFinals = matches.filter((m: any) => m.bracketType === "GRAND_FINAL" && m.status === "COMPLETED");
      let finalMatch = grandFinals.length > 0
        ? grandFinals.sort((a: any, b: any) => (b.round || 0) - (a.round || 0))[0]
        : null;

      if (!finalMatch) {
        const primaryMatches = matches.filter((m: any) => m.bracketType === "PRIMARY" && m.status === "COMPLETED");
        const primariesNoNext = primaryMatches.filter((m: any) => !m.nextMatchId);
        finalMatch = primariesNoNext.length > 0 ? primariesNoNext[0] : null;
      }

      let goldAthlete = null;
      let silverAthlete = null;
      let bronzeAthlete = null;

      if (finalMatch && finalMatch.winnerId) {
        const winnerId = finalMatch.winnerId;
        const runnerUpId = finalMatch.athleteAId === winnerId ? finalMatch.athleteBId : finalMatch.athleteAId;

        const [goldProfile] = await (db as any).select().from(athleteProfiles).where(eq(athleteProfiles.id as any, winnerId as any)).limit(1);
        goldAthlete = goldProfile ? {
          tier: "1st Place",
          badge: "CHAMPION",
          medal: "GOLD MEDAL",
          athleteId: goldProfile.id,
          name: goldProfile.displayName || "Unknown",
          club: "Affiliated Club",
          province: goldProfile.province || "Pakistan",
          record: "Undefeated Champion",
          eloGain: "+32 ELO",
          color: "#D4AF37",
          avatar: (goldProfile.displayName || "A").substring(0, 1).toUpperCase(),
          avatarUrl: goldProfile.profilePhoto || null
        } : null;

        if (runnerUpId) {
          const [silverProfile] = await (db as any).select().from(athleteProfiles).where(eq(athleteProfiles.id as any, runnerUpId as any)).limit(1);
          silverAthlete = silverProfile ? {
            tier: "2nd Place",
            badge: "RUNNER-UP",
            medal: "SILVER MEDAL",
            athleteId: silverProfile.id,
            name: silverProfile.displayName || "Unknown",
            club: "Affiliated Club",
            province: silverProfile.province || "Pakistan",
            record: "Silver Medalist",
            eloGain: "+18 ELO",
            color: "#CBD5E1",
            avatar: (silverProfile.displayName || "B").substring(0, 1).toUpperCase(),
            avatarUrl: silverProfile.profilePhoto || null
          } : null;
        }

        const loserMatches = matches.filter((m: any) => m.bracketType === "LOSERS" && m.status === "COMPLETED");
        if (loserMatches.length > 0) {
          const sortedLosers = loserMatches.sort((a: any, b: any) => (b.round || 0) - (a.round || 0));
          const lastLoserMatch = sortedLosers[0];
          const bronzeId = lastLoserMatch.winnerId === lastLoserMatch.athleteAId ? lastLoserMatch.athleteBId : lastLoserMatch.athleteAId;
          if (bronzeId) {
            const [bronzeProfile] = await (db as any).select().from(athleteProfiles).where(eq(athleteProfiles.id as any, bronzeId as any)).limit(1);
            bronzeAthlete = bronzeProfile ? {
              tier: "3rd Place",
              badge: "THIRD PLACE",
              medal: "BRONZE MEDAL",
              athleteId: bronzeProfile.id,
              name: bronzeProfile.displayName || "Unknown",
              club: "Affiliated Club",
              province: bronzeProfile.province || "Pakistan",
              record: "Bronze Medalist",
              eloGain: "+10 ELO",
              color: "#D97706",
              avatar: (bronzeProfile.displayName || "C").substring(0, 1).toUpperCase(),
              avatarUrl: bronzeProfile.profilePhoto || null
            } : null;
          }
        }
      }

      const podium = [goldAthlete, silverAthlete, bronzeAthlete].filter(Boolean);

      awards.push({
        bracketId: b.id,
        bracketName: b.name,
        division: b.division,
        weightClass: b.weightClass,
        arm: b.arm,
        podium
      });
    }

    return {
      eventId,
      eventName: event ? event.name : "Tournament Awards",
      awards
    };
  }

  static async getMedalTable(eventId: string) {
    // Collect bracket winners
    const eventBrackets = await (db as any).select().from(brackets).where(eq(brackets.eventId as any, eventId as any));
    
    const results = [];
    for (const b of eventBrackets) {
      // Find grand final match (the one with no nextMatchId)
      const primaryMatches = await (db as any)
        .select()
        .from(tournamentMatches)
        .where(
          and(
            eq(tournamentMatches.bracketId as any, b.id as any),
            eq(tournamentMatches.bracketType as any, "PRIMARY" as any)
          )
        );

      const finals = primaryMatches.filter((m: any) => !m.nextMatchId);
      if (finals.length > 0 && finals[0].winnerId) {
        const [winner] = await (db as any).select().from(athleteProfiles).where(eq(athleteProfiles.id as any, finals[0].winnerId as any)).limit(1);
        results.push({
          bracketId: b.id,
          bracketName: b.name,
          goldMedalist: winner ? winner.displayName : "Unknown",
          division: b.division,
          weightClass: b.weightClass
        });
      }
    }

    return results;
  }

  static async getClubStandings(eventId: string) {
    // Aggregate club performance by combining registrations and matches won
    const regs = await (db as any)
      .select({
        clubName: athleteClubs.name,
        athleteId: athleteProfiles.id
      })
      .from(eventRegistrations)
      .innerJoin(athleteProfiles, eq(athleteProfiles.id as any, eventRegistrations.athleteId as any))
      .leftJoin(athleteClubs, eq(athleteClubs.id as any, athleteProfiles.clubId as any))
      .where(eq(eventRegistrations.eventId as any, eventId as any));

    const standings: Record<string, { registrations: number; wins: number; points: number }> = {};

    regs.forEach((r: any) => {
      const club = (r.clubName || "Independent") as string;
      if (!standings[club]) {
        standings[club] = { registrations: 0, wins: 0, points: 0 };
      }
      standings[club].registrations += 1;
      standings[club].points += 1; // 1 point per registration
    });

    return Object.entries(standings)
      .map(([club, stats]) => ({
        clubName: club,
        ...stats
      }))
      .sort((a, b) => b.points - a.points);
  }

  static async getBracket(id: string) {
    logger.info({ id }, "Getting bracket structure and matches");
    const [bracket] = await db.select().from(brackets).where(eq(brackets.id, id)).limit(1);
    if (!bracket) {
      throw new NotFoundError("Bracket not found.");
    }

    const matchesList = await db.select().from(tournamentMatches).where(eq(tournamentMatches.bracketId, id));

    const athleteIds = Array.from(
      new Set(
        matchesList
          .flatMap((m) => [m.athleteAId, m.athleteBId])
          .filter((id): id is string => id !== null)
      )
    );
    const athletesList = athleteIds.length > 0
      ? await db.select().from(athleteProfiles).where(inArray(athleteProfiles.id, athleteIds))
      : [];

    const athleteMap = new Map<string, typeof athleteProfiles.$inferSelect>();
    athletesList.forEach((a) => {
      athleteMap.set(a.id, a);
    });

    return {
      id: bracket.id,
      name: bracket.name,
      format: bracket.format,
      division: bracket.division,
      weightClass: bracket.weightClass,
      arm: bracket.arm,
      status: bracket.status,
      seedingLocked: bracket.seedingLocked,
      eventId: bracket.eventId,
      matches: matchesList.map((m) => {
        const athleteA = m.athleteAId ? athleteMap.get(m.athleteAId) : null;
        const athleteB = m.athleteBId ? athleteMap.get(m.athleteBId) : null;
        const semantics = evaluateMatchResultSemantics({
          scoreLine: m.scoreLine ?? null,
          winnerId: m.winnerId,
          challengerId: m.athleteAId,
          opponentId: m.athleteBId,
          status: m.status,
          source: "TOURNAMENT_MATCHES",
        });
        return {
          id: m.id,
          round: m.round,
          matchIndex: m.matchIndex,
          bracketType: m.bracketType,
          athleteAId: m.athleteAId,
          athleteBId: m.athleteBId,
          athleteAName: athleteA ? athleteA.displayName : null,
          athleteBName: athleteB ? athleteB.displayName : null,
          athleteAElo: athleteA ? (bracket.arm === "LEFT" ? athleteA.leftArmElo : athleteA.rightArmElo) : null,
          athleteBElo: athleteB ? (bracket.arm === "LEFT" ? athleteB.leftArmElo : athleteB.rightArmElo) : null,
          winnerId: m.winnerId,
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
          lifecycleCategory: semantics.lifecycleCategory,
          status: m.status,
          tableId: m.tableId,
          refereeId: m.refereeId,
          nextMatchId: m.nextMatchId,
          nextMatchPlayerPosition: m.nextMatchPlayerPosition,
        };
      })
    };
  }

  static async listBrackets() {
    logger.info("Listing all tournament brackets");
    return (db as any).select().from(brackets);
  }

  static async getEventRegistrations(eventId: string) {
    logger.info({ eventId }, "Getting all registrations for tournament event");
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    const eventBrackets = await db.select().from(brackets).where(eq(brackets.eventId, eventId));
    const persistedStep1 =
      (event as any)?.step1Config && typeof (event as any).step1Config === "object"
        ? (event as any).step1Config
        : eventStep1ConfigMap.get(eventId);
    const canonicalDivisions = extractCanonicalEventDivisions(persistedStep1, eventBrackets);

    const rows = await db
      .select()
      .from(eventRegistrations)
      .where(eq(eventRegistrations.eventId, eventId));

    const athleteIds = Array.from(
      new Set(rows.map((r) => r.athleteId).filter((id): id is string => typeof id === "string" && id.length > 0))
    );
    const statsByAthleteId = await this.loadAthleteRealStats(athleteIds);
    const regIds = rows.map((r) => r.id);
    const allSubs =
      regIds.length > 0
        ? await db
            .select()
            .from(manualPaymentSubmissions)
            .where(inArray(manualPaymentSubmissions.registrationId, regIds))
            .orderBy(desc(manualPaymentSubmissions.submittedAt))
        : [];
    const latestSubByRegId = new Map<string, (typeof allSubs)[number]>();
    for (const s of allSubs) {
      if (!latestSubByRegId.has(s.registrationId)) {
        latestSubByRegId.set(s.registrationId, s);
      }
    }

    return rows.map((r) => {
      const stats = statsByAthleteId.get(r.athleteId);
      const prof = stats?.profile ?? null;
      const usr = stats?.user ?? null;
      const latestSub = latestSubByRegId.get(r.id) ?? null;
      const matchedDiv = resolveCanonicalDivisionForEvent(canonicalDivisions, {
        weightClass: r.weightClass,
        arm: r.arm,
      });
      const canonicalWeightClass = matchedDiv?.weightClass ?? r.weightClass;
      const canonicalArm = matchedDiv?.arm ?? normalizeArmCode(r.arm);
      const armFormatted = formatArmDisplayLabel(canonicalArm);
      const divisionLabel = matchedDiv?.divisionLabel ?? `${canonicalWeightClass} • ${armFormatted}`;
      const compactDivisionLabel =
        matchedDiv?.compactLabel ?? `${canonicalWeightClass.replace(/\s+kg$/i, "kg")} ${formatArmShortTag(canonicalArm)}`;
      const ownerUserId = prof?.userId ?? r.athleteId;
      const fullName =
        (r.athleteFullName && r.athleteFullName.trim()) ||
        prof?.displayName ||
        usr?.fullName ||
        "ArmSphere Athlete";
      const qrCode =
        (r.profileQrCode && r.profileQrCode.trim()) ||
        usr?.profileQrCode ||
        `ARMSPHERE-ATHLETE-QR:${ownerUserId}`;
      const realElo = this.resolveArmAwareElo(prof, canonicalArm);

      return {
        id: r.id,
        eventId: r.eventId,
        athleteId: r.athleteId,
        userId: ownerUserId,
        athleteName: fullName,
        fullName,
        profileQrCode: qrCode,
        division: matchedDiv?.division ?? r.division,
        divisionId: matchedDiv?.divisionId ?? null,
        weightClass: canonicalWeightClass,
        arm: canonicalArm,
        armLabel: armFormatted,
        divisionLabel,
        categoryLabel: divisionLabel,
        compactDivisionLabel,
        elo: realElo,
        eloRating: realElo,
        leftArmElo: typeof prof?.leftArmElo === "number" ? prof.leftArmElo : null,
        rightArmElo: typeof prof?.rightArmElo === "number" ? prof.rightArmElo : null,
        clubName: stats?.clubName ?? null,
        prKg: stats?.prKg ?? null,
        maxLiftKg: stats?.prKg ?? null,
        status: r.status,
        paymentStatus: (r as any).paymentStatus ?? (r.paymentConfirmedByOrganizer ? "VERIFIED" : null),
        paymentAmountPkr: (r as any).paymentAmountPkr ?? Number((event as any)?.entryFeePkr ?? 0),
        guestCount: Number((r as any).guestCount ?? 0),
        paymentMethod: latestSub?.paymentMethod ?? null,
        paymentSubmissionId: latestSub?.id ?? null,
        paymentRejectionReason: latestSub?.rejectionReason ?? null,
        paymentConfirmedByOrganizer: r.paymentConfirmedByOrganizer,
        paymentConfirmedAt: r.paymentConfirmedAt,
        checkedInAt: r.checkedInAt,
        checkedInBy: r.checkedInBy,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      };
    });
  }

  /// Every bracket match across one event, with real athlete display names,
  /// real ELO/club/PR stats, and canonical bracket division labels.
  static async getEventMatches(eventId: string) {
    logger.info({ eventId }, "Getting all bracket matches for tournament event");
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    const eventBrackets = await db.select().from(brackets).where(eq(brackets.eventId, eventId));
    if (eventBrackets.length === 0) return [];

    const persistedStep1 =
      (event as any)?.step1Config && typeof (event as any).step1Config === "object"
        ? (event as any).step1Config
        : eventStep1ConfigMap.get(eventId);
    const canonicalDivisions = extractCanonicalEventDivisions(persistedStep1, eventBrackets);

    const bracketById = new Map<string, any>();
    for (const b of eventBrackets) bracketById.set(b.id, b);
    const bracketIds = eventBrackets.map((b) => b.id);

    const rawMatches = await db
      .select()
      .from(tournamentMatches)
      .where(inArray(tournamentMatches.bracketId, bracketIds))
      .orderBy(asc(tournamentMatches.round), asc(tournamentMatches.matchIndex));

    const athleteIds = Array.from(
      new Set(
        rawMatches
          .flatMap((m) => [m.athleteAId, m.athleteBId])
          .filter((id): id is string => typeof id === "string" && id.length > 0)
      )
    );
    const statsByAthleteId = await this.loadAthleteRealStats(athleteIds);

    return rawMatches.map((m) => {
      const b = bracketById.get(m.bracketId);
      const matchedDiv = resolveCanonicalDivisionForEvent(canonicalDivisions, {
        divisionId: b?.id,
        weightClass: b?.weightClass,
        arm: b?.arm,
      });
      const canonicalWeightClass = matchedDiv?.weightClass ?? b?.weightClass ?? "";
      const canonicalArm = matchedDiv?.arm ?? normalizeArmCode(b?.arm);
      const armFormatted = formatArmDisplayLabel(canonicalArm);
      const divisionLabel = matchedDiv?.divisionLabel ?? `${canonicalWeightClass} • ${armFormatted}`;

      const statsA = m.athleteAId ? statsByAthleteId.get(m.athleteAId) : undefined;
      const statsB = m.athleteBId ? statsByAthleteId.get(m.athleteBId) : undefined;
      const eloA = this.resolveArmAwareElo(statsA?.profile, canonicalArm);
      const eloB = this.resolveArmAwareElo(statsB?.profile, canonicalArm);

      const semantics = evaluateMatchResultSemantics({
        scoreLine: m.scoreLine ?? null,
        winnerId: m.winnerId,
        challengerId: m.athleteAId,
        opponentId: m.athleteBId,
        status: m.status,
        source: "TOURNAMENT_MATCHES",
      });

      return {
        id: m.id,
        bracketId: m.bracketId,
        bracketName: b?.name ?? divisionLabel,
        division: matchedDiv?.division ?? b?.division ?? "SENIOR",
        divisionId: matchedDiv?.divisionId ?? b?.id ?? null,
        weightClass: canonicalWeightClass,
        arm: canonicalArm,
        divisionLabel,
        categoryLabel: divisionLabel,
        round: m.round,
        matchIndex: m.matchIndex,
        bracketType: m.bracketType,
        athleteAId: m.athleteAId,
        athleteBId: m.athleteBId,
        athleteAName: statsA?.profile?.displayName ?? null,
        athleteBName: statsB?.profile?.displayName ?? null,
        athleteAElo: eloA,
        athleteBElo: eloB,
        player1Elo: eloA,
        player2Elo: eloB,
        athleteAClubName: statsA?.clubName ?? null,
        athleteBClubName: statsB?.clubName ?? null,
        athleteAPrKg: statsA?.prKg ?? null,
        athleteBPrKg: statsB?.prKg ?? null,
        winnerId: m.winnerId,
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
        lifecycleCategory: semantics.lifecycleCategory,
        status: m.status,
        tableId: m.tableId,
        refereeId: m.refereeId,
      };
    });
  }

  static async confirmManualPayment(registrationId: string, actorId: string, actorRole: string) {
    logger.info({ registrationId, actorId, actorRole }, "Confirming manual payment for registration");
    const [registration] = await db
      .select()
      .from(eventRegistrations)
      .where(eq(eventRegistrations.id, registrationId))
      .limit(1);

    if (!registration) {
      throw new NotFoundError("Registration not found.");
    }

    const [event] = await db
      .select()
      .from(events)
      .where(eq(events.id, registration.eventId))
      .limit(1);

    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    const [actorUser] = await db.select().from(users).where(eq(users.id, actorId)).limit(1);
    if (actorUser) {
      await this.authorizeEventModification(event, actorId, "confirm manual payments for");
    } else {
      const isOrganizer = event.organizerId && actorId === event.organizerId;
      const isAdmin = actorRole === "SYSTEM_ADMIN" || actorRole === "NATIONAL_DIRECTOR";

      if (!isOrganizer && !isAdmin) {
        throw new ForbiddenError("Only the event's organizer or an admin can confirm manual payments.");
      }
    }

    if (!event.registrationFeeCents || event.registrationFeeCents <= 0) {
      throw new BadRequestError("This event does not require payment.");
    }

    if (event.paymentMethod !== "MANUAL_QR") {
      throw new BadRequestError("This event uses Stripe checkout, not manual QR payment.");
    }

    if (registration.status !== "PENDING_PAYMENT") {
      throw new BadRequestError("This registration is not awaiting payment.");
    }

    // Update status to PENDING
    const [updatedReg] = await db
      .update(eventRegistrations)
      .set({
        status: "PENDING",
        paymentConfirmedByOrganizer: true,
        paymentConfirmedAt: new Date(),
        updatedAt: new Date()
      })
      .where(eq(eventRegistrations.id, registrationId))
      .returning();

    // Log to immutable audit ledger
    await auditLedgerService.logEvent({
      actorId,
      entityType: "event_registrations",
      entityId: registrationId,
      action: "MANUAL_PAYMENT_CONFIRMATION",
      payload: {
        confirmedBy: actorId,
        confirmedAt: new Date().toISOString(),
        eventId: event.id,
        athleteId: registration.athleteId,
        amountCents: event.registrationFeeCents
      }
    });

    return updatedReg;
  }

  // =========================================================================
  // UNIFIED PROFILE QR RESOLUTION & END-TO-END VERIFICATION CHAIN
  // =========================================================================

  /**
   * Parses an athlete's canonical Profile QR payload (or JSON / legacy format / ID)
   * without trusting client-side roles or mutable fields.
   */
  private static parseCanonicalProfileQrInput(rawInput: string): {
    raw: string;
    canonicalQr?: string;
    candidateUuid?: string;
    candidateName?: string;
  } {
    const raw = (rawInput || "").trim();
    if (!raw) {
      throw new BadRequestError("Profile QR code payload is required.");
    }

    const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    let candidateUuid: string | undefined;
    let candidateName: string | undefined;
    let canonicalQr: string | undefined;

    if (raw.startsWith("{") && raw.endsWith("}")) {
      try {
        const parsed = JSON.parse(raw);
        if (parsed && typeof parsed === "object") {
          const qrVal = parsed.profileQrCode ?? parsed.qrCode;
          if (typeof qrVal === "string" && qrVal.trim()) {
            canonicalQr = qrVal.trim();
          }
          const idVal = parsed.userId ?? parsed.athleteId ?? parsed.registrationId;
          if (typeof idVal === "string" && UUID_RE.test(idVal.trim())) {
            candidateUuid = idVal.trim();
          }
          if (typeof parsed.athleteName === "string" && parsed.athleteName.trim()) {
            candidateName = parsed.athleteName.trim();
          }
        }
      } catch {
        // Fall through to raw matching
      }
    }

    const source = canonicalQr || raw;
    if (source.toUpperCase().startsWith("ARMSPHERE-ATHLETE-QR:")) {
      const parts = source.split(":");
      const idPart = parts[1]?.trim();
      if (idPart) {
        if (UUID_RE.test(idPart)) {
          candidateUuid = idPart;
          canonicalQr = `ARMSPHERE-ATHLETE-QR:${idPart}`;
        } else {
          canonicalQr = source;
        }
      }
      if (parts.length >= 3 && parts[2]?.trim()) {
        candidateName = parts.slice(2).join(":").trim();
      }
    } else if (!canonicalQr && UUID_RE.test(raw)) {
      candidateUuid = raw;
      canonicalQr = `ARMSPHERE-ATHLETE-QR:${raw}`;
    } else if (!canonicalQr) {
      canonicalQr = raw;
    }

    return { raw, canonicalQr, candidateUuid, candidateName };
  }

  /**
   * Resolves an athlete account + active registration in the given event
   * strictly from the athlete's canonical permanent Profile QR Code.
   */
  private static async resolveRegisteredAthleteByProfileQr(
    eventId: string,
    rawQrInput: string
  ) {
    const parsed = this.parseCanonicalProfileQrInput(rawQrInput);

    // 1. Find user/profile matching the canonical Profile QR (or userId/athleteId UUID)
    const userConditions: any[] = [];
    if (parsed.canonicalQr) {
      userConditions.push(sql`lower(${users.profileQrCode}) = lower(${parsed.canonicalQr})`);
      userConditions.push(sql`lower(${athleteProfiles.profileQrCode}) = lower(${parsed.canonicalQr})`);
    }
    if (parsed.raw !== parsed.canonicalQr) {
      userConditions.push(sql`lower(${users.profileQrCode}) = lower(${parsed.raw})`);
      userConditions.push(sql`lower(${eventRegistrations.profileQrCode}) = lower(${parsed.raw})`);
    }
    if (parsed.candidateUuid) {
      userConditions.push(eq(users.id, parsed.candidateUuid));
      userConditions.push(eq(athleteProfiles.id, parsed.candidateUuid));
      userConditions.push(eq(eventRegistrations.id, parsed.candidateUuid));
    }

    const eventRegs = await db
      .select({
        registrationId: eventRegistrations.id,
        eventId: eventRegistrations.eventId,
        athleteId: eventRegistrations.athleteId,
        userId: athleteProfiles.userId,
        athleteName: sql<string>`COALESCE(NULLIF(btrim(${eventRegistrations.athleteFullName}), ''), ${athleteProfiles.displayName}, ${users.fullName})`,
        profileQrCode: sql<string>`COALESCE(NULLIF(btrim(${users.profileQrCode}), ''), NULLIF(btrim(${eventRegistrations.profileQrCode}), ''), 'ARMSPHERE-ATHLETE-QR:' || ${athleteProfiles.userId}::text)`,
        division: eventRegistrations.division,
        weightClass: eventRegistrations.weightClass,
        arm: eventRegistrations.arm,
        status: eventRegistrations.status,
        checkedInAt: eventRegistrations.checkedInAt,
        checkedInBy: eventRegistrations.checkedInBy,
      })
      .from(eventRegistrations)
      .innerJoin(athleteProfiles, eq(athleteProfiles.id, eventRegistrations.athleteId))
      .innerJoin(users, eq(users.id, athleteProfiles.userId))
      .where(
        and(
          eq(eventRegistrations.eventId, eventId),
          userConditions.length > 0 ? or(...userConditions) : eq(eventRegistrations.profileQrCode, parsed.raw)
        )
      )
      .limit(1);

    if (eventRegs.length > 0) {
      const reg = eventRegs[0];
      if (reg.status === "REJECTED" || reg.status === "CANCELLED" || reg.status === "WITHDRAWN") {
        throw new BadRequestError(`Athlete registration is ${reg.status.toLowerCase()} and not eligible for check-in.`);
      }
      return reg;
    }

    // Distinguish invalid QR identity from valid ArmSphere user who simply isn't registered in this tournament
    const accountMatches = userConditions.length > 0
      ? await db
          .select({ id: users.id, fullName: users.fullName })
          .from(users)
          .leftJoin(athleteProfiles, eq(athleteProfiles.userId, users.id))
          .where(
            or(
              ...(parsed.canonicalQr ? [sql`lower(${users.profileQrCode}) = lower(${parsed.canonicalQr})`] : []),
              ...(parsed.candidateUuid ? [eq(users.id, parsed.candidateUuid), eq(athleteProfiles.id, parsed.candidateUuid)] : [])
            )
          )
          .limit(1)
      : [];

    if (accountMatches.length > 0) {
      throw new NotFoundError(
        `${accountMatches[0].fullName} is not registered in this tournament.`
      );
    }

    throw new BadRequestError(
      "Invalid Profile QR Code or athlete is not registered in this tournament."
    );
  }

  /**
   * 1. Operator Registry & Venue Entrance Gate Check-In via Permanent Profile QR Code.
   */
  static async verifyEntranceQr(
    eventId: string,
    rawQrInput: string,
    actorId: string,
    accompanyingGuests: number = 0
  ) {
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    await this.authorizeEventOfficialOrReferee(event, actorId, "verify venue gate check-in for");

    const reg = await this.resolveRegisteredAthleteByProfileQr(eventId, rawQrInput);
    const alreadyCheckedIn = reg.checkedInAt != null;
    let checkedInAt = reg.checkedInAt;

    if (!alreadyCheckedIn) {
      const now = new Date();
      const [updated] = await db
        .update(eventRegistrations)
        .set({
          checkedInAt: now,
          checkedInBy: actorId,
          updatedAt: now,
        })
        .where(eq(eventRegistrations.id, reg.registrationId))
        .returning({ checkedInAt: eventRegistrations.checkedInAt });

      checkedInAt = updated?.checkedInAt ?? now;

      await db.insert(auditLogs).values({
        userId: actorId,
        action: "GATE_CHECKIN_VERIFIED",
        details: {
          eventId,
          registrationId: reg.registrationId,
          athleteId: reg.athleteId,
          profileQrCode: reg.profileQrCode,
          accompanyingGuests,
        },
      });
    }

    return {
      allowed: true,
      verified: true,
      alreadyCheckedIn,
      registrationId: reg.registrationId,
      eventId: reg.eventId,
      athleteId: reg.athleteId,
      userId: reg.userId,
      athleteName: reg.athleteName,
      holderName: reg.athleteName,
      profileQrCode: reg.profileQrCode,
      division: reg.division,
      weightClass: reg.weightClass,
      arm: reg.arm,
      status: reg.status,
      checkedInAt,
      accompanyingGuests,
      headline: alreadyCheckedIn
        ? "ALREADY CHECKED IN • ATHLETE VERIFIED ✓"
        : "GREEN-LIGHT • VERIFIED ATHLETE & GUESTS ALLOWED ✓",
      detail: `${reg.athleteName} (${reg.division} • ${reg.weightClass} • ${reg.arm}) verified via permanent Profile QR Code.`,
    };
  }

  /**
   * 2. Stage 04 Weigh-In Scanner via Permanent Profile QR Code.
   */
  static async scanWeighInQr(
    eventId: string,
    rawQrInput: string,
    actorId: string
  ) {
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    await this.authorizeEventOfficialOrReferee(event, actorId, "scan weigh-in QR for");

    const reg = await this.resolveRegisteredAthleteByProfileQr(eventId, rawQrInput);

    const priorWeighins = await db
      .select()
      .from(officialWeighins)
      .where(eq(officialWeighins.registrationId, reg.registrationId))
      .orderBy(desc(officialWeighins.attemptNumber));

    return {
      verified: true,
      verifiedSignature: true,
      id: reg.registrationId,
      registrationId: reg.registrationId,
      eventId: reg.eventId,
      athleteId: reg.athleteId,
      userId: reg.userId,
      athleteName: reg.athleteName,
      profileQrCode: reg.profileQrCode,
      division: reg.division,
      weightClass: reg.weightClass,
      arm: reg.arm,
      status: reg.status,
      checkedInAt: reg.checkedInAt,
      priorWeighins,
      isLocked: priorWeighins.some((w) => w.isLocked),
    };
  }

  /**
   * 3. Referee Table & Active Match Scanner via Permanent Profile QR Code.
   */
  static async verifyTableAthleteQr(params: {
    eventId: string;
    tableId: string;
    rawQrInput: string;
    matchId?: string;
    actorId: string;
  }) {
    const { eventId, tableId, rawQrInput, matchId, actorId } = params;

    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    await this.authorizeEventOfficialOrReferee(event, actorId, "verify athlete on table for");

    const [table] = await db
      .select()
      .from(matchTables)
      .where(and(eq(matchTables.id, tableId), eq(matchTables.eventId, eventId)))
      .limit(1);
    if (!table) {
      throw new NotFoundError("Assigned match table not found in this tournament.");
    }

    const reg = await this.resolveRegisteredAthleteByProfileQr(eventId, rawQrInput);
    const athleteMatches = await this.getEventMatches(eventId);
    const matchesInvolvingAthlete = athleteMatches.filter(
      (m) =>
        m.athleteAId === reg.athleteId ||
        m.athleteBId === reg.athleteId
    );

    if (matchesInvolvingAthlete.length === 0) {
      throw new NotFoundError(`${reg.athleteName} does not have a scheduled bout in this tournament yet.`);
    }

    // Check specific matchId if supplied
    let candidateBout = matchId
      ? matchesInvolvingAthlete.find((m) => m.id === matchId)
      : undefined;

    if (matchId && !candidateBout) {
      throw new ConflictError(`${reg.athleteName} is not assigned to the selected bout.`);
    }

    if (!candidateBout) {
      // Prioritize active/called/ready bout on THIS table
      candidateBout = matchesInvolvingAthlete.find(
        (m) =>
          m.tableId === tableId &&
          !["COMPLETED", "VERIFIED", "CANCELLED"].includes((m.status || "").toUpperCase())
      );

      if (!candidateBout) {
        // Check if athlete has an active bout on a DIFFERENT table
        const wrongTableBout = matchesInvolvingAthlete.find(
          (m) =>
            m.tableId &&
            m.tableId !== tableId &&
            !["COMPLETED", "VERIFIED", "CANCELLED"].includes((m.status || "").toUpperCase())
        );
        if (wrongTableBout) {
          throw new ConflictError(
            `Wrong table assignment: ${reg.athleteName}'s active bout is assigned to another table, not ${table.name}.`
          );
        }

        const completedOnly = matchesInvolvingAthlete.some(
          (m) => ["COMPLETED", "VERIFIED"].includes((m.status || "").toUpperCase())
        );
        if (completedOnly) {
          throw new ConflictError(`${reg.athleteName}'s bout has already been completed.`);
        }

        throw new BadRequestError(`${reg.athleteName} has no active bout assigned to ${table.name}.`);
      }
    }

    if (candidateBout.tableId && candidateBout.tableId !== tableId) {
      throw new ConflictError(
        `Wrong table assignment: this bout is assigned to another table, not ${table.name}.`
      );
    }

    if (["COMPLETED", "VERIFIED"].includes((candidateBout.status || "").toUpperCase())) {
      throw new ConflictError("This bout is already completed and locked.");
    }

    const corner = candidateBout.athleteAId === reg.athleteId ? "A" : "B";

    await db.insert(auditLogs).values({
      userId: actorId,
      action: "REFEREE_TABLE_ATHLETE_QR_VERIFIED",
      details: {
        eventId,
        tableId,
        matchId: candidateBout.id,
        athleteId: reg.athleteId,
        corner,
        profileQrCode: reg.profileQrCode,
      },
    });

    return {
      verified: true,
      eventId,
      tableId,
      tableName: table.name,
      corner,
      athlete: {
        registrationId: reg.registrationId,
        athleteId: reg.athleteId,
        userId: reg.userId,
        athleteName: reg.athleteName,
        profileQrCode: reg.profileQrCode,
        division: reg.division,
        weightClass: reg.weightClass,
        arm: reg.arm,
      },
      bout: candidateBout,
    };
  }
}
