import crypto from "crypto";
import { and, asc, desc, eq, ilike, isNull, lt, or, sql } from "drizzle-orm";
import { db } from "../config/db.js";
import {
  auditLogs,
  launchCampaigns,
  launchInterestSubmissions,
  themeEntitlements,
  users,
  waitlistClaims,
  waitlistEntries,
  waitlistPositions,
} from "@armsphere/db-schema";
import {
  BadRequestError,
  ConflictError,
  ForbiddenError,
  NotFoundError,
  ServiceUnavailableError,
  UnauthorizedError,
  logger,
} from "@armsphere/core";
import { EmailDeliveryService } from "./emailDelivery.js";
import { rootDbError } from "../utils/dbErrors.js";

export const DEFAULT_LAUNCH_CAMPAIGN_SLUG = "launch-hub";
export const STANDARD_THEME_ID = "classic_arena" as const;
export const PREMIUM_THEME_ID = "forged_mythic" as const;
export const GRANTABLE_THEME_IDS = [PREMIUM_THEME_ID] as const;

export const WAITLIST_STATUSES = [
  "pending_verification",
  "verified",
  "claimed",
  "rejected",
] as const;
export type WaitlistStatus = (typeof WAITLIST_STATUSES)[number];

export const WAITLIST_ROLE_INTERESTS = [
  "ATHLETE",
  "REFEREE",
  "ORGANIZER",
  "CLUB_LEADER",
  "FAN",
  "OTHER",
] as const;
export type WaitlistRoleInterest = (typeof WAITLIST_ROLE_INTERESTS)[number];

export const THEME_ENTITLEMENT_SOURCES = [
  "founder_50",
  "launch_wave",
  "admin_grant",
] as const;
export type ThemeEntitlementSource = (typeof THEME_ENTITLEMENT_SOURCES)[number];

export type LaunchMode = "coming_soon" | "scheduled" | "launch_wave_open" | "post_launch";

const WAITLIST_VERIFY_TTL_MS = 24 * 60 * 60 * 1000; // 24 hours
const WAITLIST_CLAIM_TTL_MS = 24 * 60 * 60 * 1000; // 24 hours
const WAITLIST_RESEND_COOLDOWN_MS = 60 * 1000; // 60 seconds
const TOKEN_HEX_REGEX = /^[0-9a-f]{64}$/;

export function normalizeWaitlistEmail(email: string): string {
  return email.trim().toLowerCase();
}

function sha256(value: string): string {
  return crypto.createHash("sha256").update(value).digest("hex");
}

function generateOneTimeToken(): string {
  return crypto.randomBytes(32).toString("hex");
}

export function formatFounderBadgeLabel(founderNumber: number | null | undefined): string | null {
  if (typeof founderNumber !== "number" || !Number.isInteger(founderNumber) || founderNumber < 1) {
    return null;
  }
  return `Founder #${String(founderNumber).padStart(3, "0")}`;
}

export function deriveLaunchMode(
  campaign: { launchAtUtc: Date | string | null; launchWindowDays: number } | null | undefined,
  now: Date = new Date()
): { launchMode: LaunchMode; launchAtUtc: string | null; launchWindowEndsAt: string | null } {
  if (!campaign?.launchAtUtc) {
    return {
      launchMode: "coming_soon",
      launchAtUtc: null,
      launchWindowEndsAt: null,
    };
  }

  const launchDate = new Date(campaign.launchAtUtc);
  const launchMs = launchDate.getTime();
  const windowEndDate = new Date(launchMs + campaign.launchWindowDays * 24 * 60 * 60 * 1000);
  const nowMs = now.getTime();

  let launchMode: LaunchMode;
  if (nowMs < launchMs) {
    launchMode = "scheduled";
  } else if (nowMs < windowEndDate.getTime()) {
    launchMode = "launch_wave_open";
  } else {
    launchMode = "post_launch";
  }

  return {
    launchMode,
    launchAtUtc: launchDate.toISOString(),
    launchWindowEndsAt: windowEndDate.toISOString(),
  };
}

function isUniqueViolation(err: unknown): boolean {
  const root = rootDbError(err);
  return root.code === "23505" || String(root.message ?? "").toLowerCase().includes("unique");
}

function isValidTokenFormat(token: string): boolean {
  return TOKEN_HEX_REGEX.test(token);
}

const GENERIC_JOIN_RESPONSE = {
  status: "verification_pending" as const,
  message: "If this email is eligible, a verification link has been sent. Please check your inbox.",
};

const GENERIC_CLAIM_REQUEST_RESPONSE = {
  status: "claim_email_sent_if_eligible" as const,
  message: "If a verified waitlist spot matches your account email, a one-time claim link has been sent.",
};

export interface JoinWaitlistInput {
  email: string;
  displayName?: string | null;
  roleInterest?: WaitlistRoleInterest | null;
  consentMarketing?: boolean;
  publicDisplayOptIn?: boolean;
}

export interface AdminUpdateCampaignInput {
  enabled?: boolean;
  launchAtUtc?: string | null;
  founderCap?: number;
  launchWindowDays?: number;
  reason: string;
}

export interface AdminCorrectEntryInput {
  status?: "pending_verification" | "rejected";
  displayName?: string | null;
  publicDisplayOptIn?: boolean;
  reason: string;
}

export interface AdminListEntriesFilter {
  status?: WaitlistStatus;
  founder?: boolean;
  publicDisplayOptIn?: boolean;
  search?: string;
  limit?: number;
  offset?: number;
}

export const GENERIC_INTEREST_RESPONSE = {
  status: "recorded" as const,
  message: "You're on the ArmSphere interest list. We'll let you know when the app is ready.",
};

function escapeCsvCell(value: string): string {
  const needsFormulaGuard = /^[=+\-@\t\r]/.test(value);
  const safe = needsFormulaGuard ? `'${value}` : value;
  return `"${safe.replace(/"/g, '""')}"`;
}

const CURSOR_UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function encodeLaunchInterestCursor(createdAt: Date, id: string): string {
  return Buffer.from(
    JSON.stringify({ createdAt: createdAt.toISOString(), id }),
    "utf8"
  ).toString("base64url");
}

export function decodeLaunchInterestCursor(raw: string): { createdAt: Date; id: string } {
  try {
    const parsed = JSON.parse(Buffer.from(raw, "base64url").toString("utf8"));
    if (
      !parsed ||
      typeof parsed !== "object" ||
      typeof parsed.createdAt !== "string" ||
      typeof parsed.id !== "string" ||
      !CURSOR_UUID_REGEX.test(parsed.id)
    ) {
      throw new Error("Invalid cursor shape");
    }
    const createdAt = new Date(parsed.createdAt);
    if (Number.isNaN(createdAt.getTime())) {
      throw new Error("Invalid cursor timestamp");
    }
    return { createdAt, id: parsed.id };
  } catch {
    throw new BadRequestError("Invalid pagination cursor.");
  }
}

export class WaitlistService {
  /**
   * Simplified pre-launch interest submission (POST /api/v1/launch-interest).
   *
   * Security & privacy invariants:
   * - Requires ONLY a normalized email address (no password, no account creation, no Resend dependency).
   * - Deduplicates strictly at the database level via UNIQUE(email).
   * - Honeypot field (`website`) silently returns generic 202 without inserting or counting.
   * - Never logs raw emails. Never sends confirmation/verification emails.
   * - Returns identical generic response for both new and duplicate submissions.
   */
  static async submitLaunchInterest(input: { email: string; website?: string | null }) {
    if (typeof input.website === "string" && input.website.trim().length > 0) {
      return GENERIC_INTEREST_RESPONSE;
    }

    const email = normalizeWaitlistEmail(input.email);
    const now = new Date();

    try {
      await db.insert(launchInterestSubmissions).values({
        email,
        createdAt: now,
      });
    } catch (err) {
      if (!isUniqueViolation(err)) {
        throw err;
      }
      // Duplicate normalized email — silently preserve generic privacy-safe response.
    }

    return GENERIC_INTEREST_RESPONSE;
  }

  /**
   * Public aggregate interest count (GET /api/v1/launch-interest/count).
   *
   * Privacy safeguard: rounds DOWN to increments of 5 (values 0..4 return 0) so
   * individual submissions cannot be probed via before/after count checks.
   * Exact totals remain strictly available to SYSTEM_ADMIN via adminListLaunchInterest().
   */
  static async getLaunchInterestCount(): Promise<{
    count: number;
    approximate: true;
    threshold: number;
  }> {
    const rows = await db
      .select({ total: sql<number>`count(*)::int` })
      .from(launchInterestSubmissions);
    const total = rows[0]?.total;
    const exact = typeof total === "number" && Number.isFinite(total) ? Math.max(0, total) : 0;
    const threshold = 5;
    const bucket = Math.floor(exact / threshold) * threshold;
    return { count: bucket, approximate: true, threshold };
  }

  /**
   * Owner-only (`SYSTEM_ADMIN`) keyset cursor-paginated list of pre-launch interest submissions.
   * Ordered stably by (created_at DESC, id DESC) so new signups arriving during browsing
   * never shift page boundaries, duplicate rows, or strand Load More.
   * Fetches limit + 1 rows to compute a server-authoritative `hasMore` flag.
   */
  static async adminListLaunchInterest(filter: { search?: string; limit?: number; cursor?: string } = {}) {
    const limit = Math.min(Math.max(filter.limit ?? 50, 1), 200);
    const search = filter.search?.trim() ?? "";

    const escapedSearch = search.replace(/[\\%_]/g, "\\$&");
    const searchClause = search
      ? ilike(launchInterestSubmissions.email, `%${escapedSearch}%`)
      : undefined;

    const decodedCursor = filter.cursor ? decodeLaunchInterestCursor(filter.cursor) : null;
    const cursorClause = decodedCursor
      ? or(
          lt(launchInterestSubmissions.createdAt, decodedCursor.createdAt),
          and(
            eq(launchInterestSubmissions.createdAt, decodedCursor.createdAt),
            lt(launchInterestSubmissions.id, decodedCursor.id)
          )
        )
      : undefined;

    const pageWhere =
      searchClause && cursorClause
        ? and(searchClause, cursorClause)
        : searchClause ?? cursorClause;

    const countQuery = db
      .select({ total: sql<number>`count(*)::int` })
      .from(launchInterestSubmissions);
    const dataQuery = db
      .select({
        id: launchInterestSubmissions.id,
        email: launchInterestSubmissions.email,
        createdAt: launchInterestSubmissions.createdAt,
      })
      .from(launchInterestSubmissions);

    const [countRows, rawRows] = await Promise.all([
      searchClause ? countQuery.where(searchClause) : countQuery,
      (pageWhere ? dataQuery.where(pageWhere) : dataQuery)
        .orderBy(desc(launchInterestSubmissions.createdAt), desc(launchInterestSubmissions.id))
        .limit(limit + 1),
    ]);

    const hasMore = rawRows.length > limit;
    const pageRows = hasMore ? rawRows.slice(0, limit) : rawRows;
    const lastRow = pageRows.length > 0 ? pageRows[pageRows.length - 1] : null;
    const nextCursor =
      hasMore && lastRow
        ? encodeLaunchInterestCursor(new Date(lastRow.createdAt), lastRow.id)
        : null;

    const total = Number(countRows[0]?.total ?? 0);
    const items = pageRows.map((row) => ({
      id: row.id,
      email: row.email,
      createdAt: new Date(row.createdAt).toISOString(),
    }));

    return { items, total, limit, hasMore, nextCursor };
  }

  /**
   * Owner-only CSV export of pre-launch interest submissions.
   */
  static async adminExportLaunchInterestCsv(): Promise<string> {
    const rows = await db
      .select({
        email: launchInterestSubmissions.email,
        createdAt: launchInterestSubmissions.createdAt,
      })
      .from(launchInterestSubmissions)
      .orderBy(asc(launchInterestSubmissions.createdAt));

    const lines = ["email,submitted_at_utc"];
    for (const row of rows) {
      lines.push(`${escapeCsvCell(row.email)},${escapeCsvCell(new Date(row.createdAt).toISOString())}`);
    }
    return lines.join("\n") + "\n";
  }

  private static async getDefaultCampaign() {
    const [campaign] = await db
      .select()
      .from(launchCampaigns)
      .where(eq(launchCampaigns.slug, DEFAULT_LAUNCH_CAMPAIGN_SLUG))
      .limit(1);
    return campaign ?? null;
  }

  /**
   * Public waitlist signup.
   *
   * Security invariants:
   * - Never trusts client-supplied cohort, founder, position, status, or theme fields.
   * - Fails closed when registration is disabled or production email delivery is unconfigured.
   * - Uses anti-enumeration responses for duplicate, verified, claimed, and rejected emails.
   * - Never returns or logs raw verification tokens.
   */
  static async joinWaitlist(input: JoinWaitlistInput) {
    const campaign = await this.getDefaultCampaign();
    if (!campaign || !campaign.enabled) {
      throw new ServiceUnavailableError("Waitlist registration is currently closed.", {
        code: "WAITLIST_DISABLED",
      });
    }

    if (!EmailDeliveryService.isConfigured()) {
      throw new ServiceUnavailableError(
        "Waitlist email delivery is not configured. Registration is temporarily unavailable.",
        { code: "EMAIL_PROVIDER_UNCONFIGURED" }
      );
    }

    const email = normalizeWaitlistEmail(input.email);
    const displayName = input.displayName?.trim() || null;
    const roleInterest = input.roleInterest ?? null;
    const consentMarketing = Boolean(input.consentMarketing);
    const publicDisplayOptIn = Boolean(input.publicDisplayOptIn);
    const now = new Date();

    const [existing] = await db
      .select()
      .from(waitlistEntries)
      .where(eq(waitlistEntries.email, email))
      .limit(1);

    if (existing) {
      if (existing.status !== "pending_verification") {
        // Anti-enumeration: never reveal whether an email is already verified/claimed/rejected.
        // Never mutate an already verified/claimed/rejected entry from an unauthenticated request.
        return GENERIC_JOIN_RESPONSE;
      }

      if (
        existing.verificationSentAt &&
        now.getTime() - new Date(existing.verificationSentAt).getTime() < WAITLIST_RESEND_COOLDOWN_MS
      ) {
        return GENERIC_JOIN_RESPONSE;
      }

      const rawToken = generateOneTimeToken();
      const tokenHash = sha256(rawToken);
      const expiresAt = new Date(now.getTime() + WAITLIST_VERIFY_TTL_MS);

      const priorSnapshot = {
        verificationTokenHash: existing.verificationTokenHash,
        verificationSentAt: existing.verificationSentAt,
        verificationExpiresAt: existing.verificationExpiresAt,
        displayName: existing.displayName,
        roleInterest: existing.roleInterest,
        consentMarketing: existing.consentMarketing,
        publicDisplayOptIn: existing.publicDisplayOptIn,
        updatedAt: existing.updatedAt,
      };

      await db
        .update(waitlistEntries)
        .set({
          displayName: displayName ?? existing.displayName,
          roleInterest: roleInterest ?? existing.roleInterest,
          consentMarketing,
          publicDisplayOptIn,
          verificationTokenHash: tokenHash,
          verificationSentAt: now,
          verificationExpiresAt: expiresAt,
          updatedAt: now,
        })
        .where(eq(waitlistEntries.id, existing.id));

      try {
        await EmailDeliveryService.sendWaitlistVerificationEmail({
          to: existing.email,
          verifyToken: rawToken,
          expiresAt,
          displayName: displayName ?? existing.displayName,
        });
      } catch (err) {
        await db
          .update(waitlistEntries)
          .set(priorSnapshot)
          .where(eq(waitlistEntries.id, existing.id));
        logger.error({ err, entryId: existing.id }, "Waitlist verification email dispatch failed; rolled back token");
        throw new ServiceUnavailableError(
          "Waitlist email delivery is temporarily unavailable. Please try again later.",
          { code: "EMAIL_DELIVERY_FAILED" }
        );
      }

      await db.insert(auditLogs).values({
        userId: null,
        action: "WAITLIST_VERIFICATION_REISSUED",
        details: { entryId: existing.id, expiresAt },
      });

      return GENERIC_JOIN_RESPONSE;
    }

    const rawToken = generateOneTimeToken();
    const tokenHash = sha256(rawToken);
    const expiresAt = new Date(now.getTime() + WAITLIST_VERIFY_TTL_MS);

    let inserted: typeof waitlistEntries.$inferSelect;
    try {
      const [row] = await db
        .insert(waitlistEntries)
        .values({
          campaignId: campaign.id,
          email,
          displayName,
          roleInterest,
          status: "pending_verification",
          verificationTokenHash: tokenHash,
          verificationSentAt: now,
          verificationExpiresAt: expiresAt,
          consentMarketing,
          publicDisplayOptIn,
          createdAt: now,
          updatedAt: now,
        })
        .returning();
      inserted = row;
    } catch (err) {
      if (isUniqueViolation(err)) {
        // Concurrent duplicate signup on normalized unique email — stay silent & anti-enumerating.
        return GENERIC_JOIN_RESPONSE;
      }
      throw err;
    }

    try {
      await EmailDeliveryService.sendWaitlistVerificationEmail({
        to: email,
        verifyToken: rawToken,
        expiresAt,
        displayName,
      });
    } catch (err) {
      await db.delete(waitlistEntries).where(eq(waitlistEntries.id, inserted.id));
      logger.error({ err, entryId: inserted.id }, "Waitlist verification email dispatch failed; removed pending entry");
      throw new ServiceUnavailableError(
        "Waitlist email delivery is temporarily unavailable. Please try again later.",
        { code: "EMAIL_DELIVERY_FAILED" }
      );
    }

    await db.insert(auditLogs).values({
      userId: null,
      action: "WAITLIST_ENTRY_JOINED",
      details: {
        entryId: inserted.id,
        roleInterest,
        consentMarketing,
        publicDisplayOptIn,
        expiresAt,
      },
    });

    return GENERIC_JOIN_RESPONSE;
  }

  /**
   * Read-only preview for GET /waitlist/verify?token=...
   *
   * EMAIL-SCANNER SAFEGUARD: NEVER mutates database state, NEVER assigns a position,
   * and NEVER consumes the verification token. Safe against SafeLinks/prefetch crawlers.
   */
  static async previewVerificationToken(rawToken: string): Promise<{
    state: "invalid" | "expired" | "rejected" | "pending_confirmation";
    consentMarketing?: boolean;
    publicDisplayOptIn?: boolean;
  }> {
    const token = rawToken.trim().toLowerCase();
    if (!isValidTokenFormat(token)) {
      return { state: "invalid" };
    }

    const tokenHash = sha256(token);
    const [entry] = await db
      .select({
        id: waitlistEntries.id,
        status: waitlistEntries.status,
        verificationExpiresAt: waitlistEntries.verificationExpiresAt,
        consentMarketing: waitlistEntries.consentMarketing,
        publicDisplayOptIn: waitlistEntries.publicDisplayOptIn,
      })
      .from(waitlistEntries)
      .where(eq(waitlistEntries.verificationTokenHash, tokenHash))
      .limit(1);

    if (!entry) {
      return { state: "invalid" };
    }

    if (entry.status === "rejected") {
      return { state: "rejected" };
    }

    if (entry.status !== "pending_verification") {
      return { state: "invalid" };
    }

    if (!entry.verificationExpiresAt || new Date(entry.verificationExpiresAt).getTime() <= Date.now()) {
      return { state: "expired" };
    }

    return {
      state: "pending_confirmation",
      consentMarketing: Boolean(entry.consentMarketing),
      publicDisplayOptIn: Boolean(entry.publicDisplayOptIn),
    };
  }

  /**
   * Explicit POST /waitlist/verify/confirm handler.
   *
   * Consumes the one-time token and atomically assigns a gap-free position while holding
   * row locks in canonical order: launch_campaigns FOR UPDATE -> waitlist_entries FOR UPDATE.
   */
  static async confirmVerificationToken(
    rawToken: string,
    consentChoices?: { consentMarketing?: boolean; publicDisplayOptIn?: boolean }
  ) {
    const token = rawToken.trim().toLowerCase();
    if (!isValidTokenFormat(token)) {
      throw new BadRequestError("The verification token is invalid, expired, or has already been used.");
    }

    const tokenHash = sha256(token);
    const now = new Date();

    return db.transaction(async (tx) => {
      const [candidate] = await tx
        .select({
          id: waitlistEntries.id,
          campaignId: waitlistEntries.campaignId,
        })
        .from(waitlistEntries)
        .where(eq(waitlistEntries.verificationTokenHash, tokenHash))
        .limit(1);

      if (!candidate) {
        throw new BadRequestError("The verification token is invalid, expired, or has already been used.");
      }

      // Canonical lock ordering prevents deadlocks under concurrent verifications.
      const [lockedCampaign] = await tx
        .select()
        .from(launchCampaigns)
        .where(eq(launchCampaigns.id, candidate.campaignId))
        .for("update")
        .limit(1);

      if (!lockedCampaign) {
        throw new ServiceUnavailableError("Launch campaign configuration is missing.");
      }

      const [lockedEntry] = await tx
        .select()
        .from(waitlistEntries)
        .where(eq(waitlistEntries.id, candidate.id))
        .for("update")
        .limit(1);

      if (!lockedEntry || lockedEntry.verificationTokenHash !== tokenHash) {
        throw new BadRequestError("The verification token is invalid, expired, or has already been used.");
      }

      if (lockedEntry.status === "rejected") {
        throw new ForbiddenError("This waitlist entry is not eligible for verification.");
      }

      if (lockedEntry.status === "verified" || lockedEntry.status === "claimed") {
        const [existingPos] = await tx
          .select()
          .from(waitlistPositions)
          .where(eq(waitlistPositions.entryId, lockedEntry.id))
          .limit(1);

        if (existingPos) {
          return {
            status: lockedEntry.status,
            alreadyVerified: true,
            position: existingPos.position,
            founder: existingPos.founder,
            founderNumber: existingPos.founderNumber,
            founderBadgeLabel: formatFounderBadgeLabel(existingPos.founderNumber),
            cohort: existingPos.founder ? "founder_50" : "launch_wave",
            ...deriveLaunchMode(lockedCampaign, now),
          };
        }
        throw new ConflictError("Waitlist entry is already verified.");
      }

      if (!lockedEntry.verificationExpiresAt || new Date(lockedEntry.verificationExpiresAt).getTime() <= now.getTime()) {
        throw new BadRequestError(
          "The verification token has expired. Submit your email again to receive a new verification link."
        );
      }

      const position = lockedCampaign.nextPosition;
      const beforeLaunchCutoff =
        !lockedCampaign.launchAtUtc || now.getTime() < new Date(lockedCampaign.launchAtUtc).getTime();
      const isFounder = beforeLaunchCutoff && position <= lockedCampaign.founderCap;
      const founderNumber = isFounder ? position : null;

      await tx
        .update(launchCampaigns)
        .set({
          nextPosition: position + 1,
          updatedAt: now,
        })
        .where(eq(launchCampaigns.id, lockedCampaign.id));

      await tx.insert(waitlistPositions).values({
        entryId: lockedEntry.id,
        campaignId: lockedCampaign.id,
        position,
        founder: isFounder,
        founderNumber,
        assignedAt: now,
      });

      const launchMeta = deriveLaunchMode(lockedCampaign, now);
      const cohort: "founder_50" | "launch_wave" | "standard" = isFounder
        ? "founder_50"
        : launchMeta.launchMode === "post_launch"
          ? "standard"
          : "launch_wave";

      const updateEntryFields: Record<string, unknown> = {
        status: "verified",
        verifiedAt: now,
        verificationTokenHash: null,
        verificationExpiresAt: null,
        updatedAt: now,
      };
      if (typeof consentChoices?.consentMarketing === "boolean") {
        updateEntryFields.consentMarketing = consentChoices.consentMarketing;
      }
      if (typeof consentChoices?.publicDisplayOptIn === "boolean") {
        updateEntryFields.publicDisplayOptIn = consentChoices.publicDisplayOptIn;
      }

      // Single-use token: clear hash & expiry on verification so leaked links cannot be replayed.
      await tx
        .update(waitlistEntries)
        .set(updateEntryFields as any)
        .where(eq(waitlistEntries.id, lockedEntry.id));

      await tx.insert(auditLogs).values({
        userId: null,
        action: "WAITLIST_ENTRY_VERIFIED",
        details: {
          entryId: lockedEntry.id,
          position,
          founder: isFounder,
          founderNumber,
          cohort,
        },
      });

      return {
        status: "verified" as const,
        alreadyVerified: false,
        position,
        founder: isFounder,
        founderNumber,
        founderBadgeLabel: formatFounderBadgeLabel(founderNumber),
        cohort,
        launchWindowDays: lockedCampaign.launchWindowDays,
        ...launchMeta,
      };
    });
  }

  /**
   * Sends a one-time claim token strictly to the verified waitlist email address.
   *
   * SECURITY INVARIANT: ArmSphere accounts do not store an immutable email_verified
   * column on `users`. Requiring a fresh one-time claim token emailed ONLY to the
   * verified waitlist address prevents account-takeover claiming via unverified signup.
   */
  static async requestClaimToken(userId: string) {
    const [user] = await db
      .select({ id: users.id, email: users.email })
      .from(users)
      .where(eq(users.id, userId))
      .limit(1);

    if (!user) {
      throw new UnauthorizedError("Authenticated user not found.");
    }

    if (!EmailDeliveryService.isConfigured()) {
      throw new ServiceUnavailableError(
        "Email delivery is not configured. Claim verification is temporarily unavailable.",
        { code: "EMAIL_PROVIDER_UNCONFIGURED" }
      );
    }

    const email = normalizeWaitlistEmail(user.email);
    const [entry] = await db
      .select()
      .from(waitlistEntries)
      .where(eq(waitlistEntries.email, email))
      .limit(1);

    if (!entry || entry.status !== "verified") {
      return GENERIC_CLAIM_REQUEST_RESPONSE;
    }

    const now = new Date();
    if (
      entry.claimTokenSentAt &&
      now.getTime() - new Date(entry.claimTokenSentAt).getTime() < WAITLIST_RESEND_COOLDOWN_MS
    ) {
      return GENERIC_CLAIM_REQUEST_RESPONSE;
    }

    const [positionRow] = await db
      .select()
      .from(waitlistPositions)
      .where(eq(waitlistPositions.entryId, entry.id))
      .limit(1);

    if (!positionRow) {
      return GENERIC_CLAIM_REQUEST_RESPONSE;
    }

    const rawClaimToken = generateOneTimeToken();
    const claimTokenHash = sha256(rawClaimToken);
    const expiresAt = new Date(now.getTime() + WAITLIST_CLAIM_TTL_MS);

    const priorSnapshot = {
      claimTokenHash: entry.claimTokenHash,
      claimTokenSentAt: entry.claimTokenSentAt,
      claimTokenExpiresAt: entry.claimTokenExpiresAt,
      updatedAt: entry.updatedAt,
    };

    await db
      .update(waitlistEntries)
      .set({
        claimTokenHash,
        claimTokenSentAt: now,
        claimTokenExpiresAt: expiresAt,
        updatedAt: now,
      })
      .where(eq(waitlistEntries.id, entry.id));

    try {
      await EmailDeliveryService.sendWaitlistClaimEmail({
        to: entry.email,
        claimToken: rawClaimToken,
        expiresAt,
        position: positionRow.position,
        founder: positionRow.founder,
        founderNumber: positionRow.founderNumber,
      });
    } catch (err) {
      await db
        .update(waitlistEntries)
        .set(priorSnapshot)
        .where(eq(waitlistEntries.id, entry.id));
      logger.error({ err, entryId: entry.id }, "Waitlist claim email dispatch failed; rolled back token");
      throw new ServiceUnavailableError(
        "Email delivery is temporarily unavailable. Please try again later.",
        { code: "EMAIL_DELIVERY_FAILED" }
      );
    }

    await db.insert(auditLogs).values({
      userId,
      action: "WAITLIST_CLAIM_TOKEN_SENT",
      details: { entryId: entry.id, expiresAt },
    });

    return GENERIC_CLAIM_REQUEST_RESPONSE;
  }

  /**
   * Authenticated, idempotent waitlist claim linking a verified waitlist spot to a user
   * and granting the server-authoritative permanent `forged_mythic` entitlement.
   */
  static async claimWaitlistEntry(userId: string, rawClaimToken: string) {
    const token = rawClaimToken.trim().toLowerCase();
    if (!isValidTokenFormat(token)) {
      throw new BadRequestError("The claim token is invalid, expired, or has already been used.");
    }

    const [user] = await db
      .select({ id: users.id, email: users.email })
      .from(users)
      .where(eq(users.id, userId))
      .limit(1);

    if (!user) {
      throw new UnauthorizedError("Authenticated user not found.");
    }

    const userEmail = normalizeWaitlistEmail(user.email);
    const tokenHash = sha256(token);
    const now = new Date();

    const claimOutcome = await db.transaction(async (tx) => {
      // Idempotency check: if this exact token was already consumed into waitlist_claims.
      const [priorClaim] = await tx
        .select()
        .from(waitlistClaims)
        .where(eq(waitlistClaims.claimTokenHash, tokenHash))
        .limit(1);

      if (priorClaim) {
        if (priorClaim.userId === userId) {
          return { alreadyClaimed: true as const };
        }
        throw new ConflictError("This claim token has already been used.");
      }

      const [candidate] = await tx
        .select({
          id: waitlistEntries.id,
          campaignId: waitlistEntries.campaignId,
        })
        .from(waitlistEntries)
        .where(eq(waitlistEntries.claimTokenHash, tokenHash))
        .limit(1);

      if (!candidate) {
        throw new BadRequestError("The claim token is invalid, expired, or has already been used.");
      }

      // Canonical lock order: launch_campaigns -> waitlist_entries.
      const [lockedCampaign] = await tx
        .select()
        .from(launchCampaigns)
        .where(eq(launchCampaigns.id, candidate.campaignId))
        .for("update")
        .limit(1);

      if (!lockedCampaign) {
        throw new ServiceUnavailableError("Launch campaign configuration is missing.");
      }

      const [lockedEntry] = await tx
        .select()
        .from(waitlistEntries)
        .where(eq(waitlistEntries.id, candidate.id))
        .for("update")
        .limit(1);

      if (!lockedEntry || lockedEntry.claimTokenHash !== tokenHash) {
        const [entryClaim] = await tx
          .select()
          .from(waitlistClaims)
          .where(eq(waitlistClaims.entryId, candidate.id))
          .limit(1);
        if (entryClaim?.userId === userId) {
          return { alreadyClaimed: true as const };
        }
        throw new BadRequestError("The claim token is invalid, expired, or has already been used.");
      }

      if (lockedEntry.email !== userEmail) {
        throw new ForbiddenError("This claim token does not belong to the signed-in account email.");
      }

      if (lockedEntry.status === "claimed") {
        const [entryClaim] = await tx
          .select()
          .from(waitlistClaims)
          .where(eq(waitlistClaims.entryId, lockedEntry.id))
          .limit(1);
        if (entryClaim?.userId === userId) {
          return { alreadyClaimed: true as const };
        }
        throw new ConflictError("This waitlist spot has already been claimed.");
      }

      if (lockedEntry.status !== "verified") {
        throw new ForbiddenError("Only verified waitlist entries can be claimed.");
      }

      if (!lockedEntry.claimTokenExpiresAt || new Date(lockedEntry.claimTokenExpiresAt).getTime() <= now.getTime()) {
        throw new BadRequestError("The claim token has expired. Request a new claim link to continue.");
      }

      const [existingUserClaim] = await tx
        .select()
        .from(waitlistClaims)
        .where(eq(waitlistClaims.userId, userId))
        .limit(1);

      if (existingUserClaim) {
        if (existingUserClaim.entryId === lockedEntry.id) {
          return { alreadyClaimed: true as const };
        }
        throw new ConflictError("This account has already claimed a waitlist spot.");
      }

      const [positionRow] = await tx
        .select()
        .from(waitlistPositions)
        .where(eq(waitlistPositions.entryId, lockedEntry.id))
        .limit(1);

      if (!positionRow) {
        throw new ConflictError("Waitlist entry does not have an assigned position.");
      }

      let grantSource: "founder_50" | "launch_wave";
      let grantFounderNumber: number | null;

      if (positionRow.founder && positionRow.founderNumber !== null) {
        grantSource = "founder_50";
        grantFounderNumber = positionRow.founderNumber;
      } else {
        if (!lockedCampaign.launchAtUtc) {
          throw new ConflictError("Launch Wave claiming opens once the launch window begins.");
        }
        const launchMs = new Date(lockedCampaign.launchAtUtc).getTime();
        const windowEndMs = launchMs + lockedCampaign.launchWindowDays * 24 * 60 * 60 * 1000;
        if (now.getTime() < launchMs) {
          throw new ConflictError("Launch Wave claiming opens once the launch window begins.");
        }
        if (now.getTime() > windowEndMs) {
          throw new ConflictError("The Launch Wave claim window has closed.");
        }
        grantSource = "launch_wave";
        grantFounderNumber = null;
      }

      await tx.insert(waitlistClaims).values({
        entryId: lockedEntry.id,
        userId,
        claimTokenHash: tokenHash,
        claimedAt: now,
      });

      await tx
        .update(waitlistEntries)
        .set({
          status: "claimed",
          claimTokenHash: null,
          claimTokenExpiresAt: null,
          updatedAt: now,
        })
        .where(eq(waitlistEntries.id, lockedEntry.id));

      const [existingEntitlement] = await tx
        .select()
        .from(themeEntitlements)
        .where(
          and(
            eq(themeEntitlements.userId, userId),
            eq(themeEntitlements.themeId, PREMIUM_THEME_ID)
          )
        )
        .limit(1);

      if (existingEntitlement) {
        // Never downgrade an active founder_50 entitlement.
        const preserveFounder =
          existingEntitlement.source === "founder_50" && existingEntitlement.revokedAt === null;
        if (!preserveFounder) {
          await tx
            .update(themeEntitlements)
            .set({
              source: grantSource,
              founderNumber: grantFounderNumber,
              waitlistEntryId: lockedEntry.id,
              reason: `Waitlist claim (${grantSource})`,
              revokedAt: null,
              grantedAt: now,
              updatedAt: now,
            })
            .where(eq(themeEntitlements.id, existingEntitlement.id));
        }
      } else {
        await tx.insert(themeEntitlements).values({
          userId,
          themeId: PREMIUM_THEME_ID,
          source: grantSource,
          founderNumber: grantFounderNumber,
          waitlistEntryId: lockedEntry.id,
          grantedByUserId: null,
          reason: `Waitlist claim (${grantSource})`,
          revokedAt: null,
          grantedAt: now,
          updatedAt: now,
        });
      }

      await tx.insert(auditLogs).values({
        userId,
        action: "WAITLIST_ENTRY_CLAIMED",
        details: {
          entryId: lockedEntry.id,
          source: grantSource,
          position: positionRow.position,
          founderNumber: grantFounderNumber,
        },
      });

      return { alreadyClaimed: false as const };
    });

    const summary = await this.getThemeEntitlements(userId);
    return {
      claimed: true,
      alreadyClaimed: claimOutcome.alreadyClaimed,
      ...summary,
    };
  }

  /**
   * Read-only server-authoritative theme entitlement resolution for GET /me/theme-entitlements.
   * Non-entitled accounts always resolve strictly to `classic_arena`.
   */
  static async getThemeEntitlements(userId: string) {
    const [activeEntitlements, claimRows, campaign, userRows] = await Promise.all([
      db
        .select()
        .from(themeEntitlements)
        .where(
          and(
            eq(themeEntitlements.userId, userId),
            isNull(themeEntitlements.revokedAt)
          )
        ),
      db
        .select()
        .from(waitlistClaims)
        .where(eq(waitlistClaims.userId, userId))
        .limit(1),
      this.getDefaultCampaign(),
      db
        .select({ role: users.role })
        .from(users)
        .where(eq(users.id, userId))
        .limit(1),
    ]);

    const normalizedRole = (userRows[0]?.role ?? "").trim().toUpperCase();
    const isAdminUser = normalizedRole === "SYSTEM_ADMIN" || normalizedRole === "ADMIN";

    const forgedEntitlement = activeEntitlements.find((e) => e.themeId === PREMIUM_THEME_ID) ?? null;
    const hasForgedMythic = forgedEntitlement !== null || isAdminUser;
    const entitledThemes = hasForgedMythic
      ? [STANDARD_THEME_ID, PREMIUM_THEME_ID]
      : [STANDARD_THEME_ID];

    let cohort: "founder_50" | "launch_wave" | "admin_grant" | "standard" = "standard";
    let founderNumber: number | null = null;

    if (forgedEntitlement) {
      if (forgedEntitlement.source === "founder_50") {
        cohort = "founder_50";
        founderNumber = forgedEntitlement.founderNumber ?? null;
      } else if (forgedEntitlement.source === "launch_wave") {
        cohort = "launch_wave";
      } else {
        cohort = "admin_grant";
      }
    } else if (isAdminUser) {
      cohort = "admin_grant";
    }

    let waitlist: {
      status: string;
      position: number | null;
      founder: boolean;
      founderNumber: number | null;
      founderBadgeLabel: string | null;
      claimedAt: string;
    } | null = null;

    const claim = claimRows[0];
    if (claim) {
      const [[entry], [pos]] = await Promise.all([
        db
          .select({ status: waitlistEntries.status })
          .from(waitlistEntries)
          .where(eq(waitlistEntries.id, claim.entryId))
          .limit(1),
        db
          .select()
          .from(waitlistPositions)
          .where(eq(waitlistPositions.entryId, claim.entryId))
          .limit(1),
      ]);

      waitlist = {
        status: entry?.status ?? "claimed",
        position: pos?.position ?? null,
        founder: Boolean(pos?.founder),
        founderNumber: pos?.founderNumber ?? null,
        founderBadgeLabel: formatFounderBadgeLabel(pos?.founderNumber),
        claimedAt: new Date(claim.claimedAt).toISOString(),
      };
    }

    const launchMeta = deriveLaunchMode(campaign);

    return {
      entitledThemes,
      defaultTheme: STANDARD_THEME_ID,
      hasForgedMythic,
      cohort,
      founderNumber,
      founderBadgeLabel: formatFounderBadgeLabel(founderNumber),
      entitlements: activeEntitlements.map((e) => ({
        themeId: e.themeId,
        source: e.source,
        founderNumber: e.founderNumber ?? null,
        founderBadgeLabel: formatFounderBadgeLabel(e.founderNumber),
        grantedAt: new Date(e.grantedAt).toISOString(),
      })),
      waitlist,
      campaign: {
        ...launchMeta,
        launchWindowDays: campaign?.launchWindowDays ?? 30,
        registrationEnabled: Boolean(campaign?.enabled),
      },
    };
  }

  // --- ADMIN OPERATIONS (mounted under /admin/waitlist/*) ---

  static async adminGetSummary() {
    const [campaign, entries, positions, entitlements] = await Promise.all([
      this.getDefaultCampaign(),
      db
        .select({
          id: waitlistEntries.id,
          status: waitlistEntries.status,
          publicDisplayOptIn: waitlistEntries.publicDisplayOptIn,
        })
        .from(waitlistEntries),
      db
        .select({
          entryId: waitlistPositions.entryId,
          founder: waitlistPositions.founder,
        })
        .from(waitlistPositions),
      db
        .select({
          source: themeEntitlements.source,
          revokedAt: themeEntitlements.revokedAt,
        })
        .from(themeEntitlements),
    ]);

    const statusByEntry = new Map(entries.map((e) => [e.id, e.status]));
    const pendingVerification = entries.filter((e) => e.status === "pending_verification").length;
    const verified = entries.filter((e) => e.status === "verified").length;
    const claimed = entries.filter((e) => e.status === "claimed").length;
    const rejected = entries.filter((e) => e.status === "rejected").length;

    const foundersAssigned = positions.filter((p) => p.founder).length;
    const foundersClaimed = positions.filter(
      (p) => p.founder && statusByEntry.get(p.entryId) === "claimed"
    ).length;
    const launchWaveEligible = positions.filter((p) => !p.founder).length;
    const launchWaveClaimed = positions.filter(
      (p) => !p.founder && statusByEntry.get(p.entryId) === "claimed"
    ).length;
    const founderIds = new Set(positions.filter((p) => p.founder).map((p) => p.entryId));
    const founderWallOptInCount = entries.filter(
      (e) => founderIds.has(e.id) && e.publicDisplayOptIn && e.status !== "rejected"
    ).length;

    const activeEntitlements = entitlements.filter((e) => e.revokedAt === null);
    const adminGrantCount = activeEntitlements.filter((e) => e.source === "admin_grant").length;
    const founderCap = campaign?.founderCap ?? 50;
    const launchMeta = deriveLaunchMode(campaign);

    return {
      campaign: campaign
        ? {
            id: campaign.id,
            slug: campaign.slug,
            enabled: campaign.enabled,
            founderCap: campaign.founderCap,
            launchWindowDays: campaign.launchWindowDays,
            nextPosition: campaign.nextPosition,
            ...launchMeta,
          }
        : null,
      counts: {
        totalEntries: entries.length,
        pendingVerification,
        verified,
        claimed,
        rejected,
        foundersAssigned,
        foundersClaimed,
        foundersRemaining: Math.max(0, founderCap - foundersAssigned),
        launchWaveEligible,
        launchWaveClaimed,
        founderWallOptInCount,
        adminGrantCount,
      },
      emailProviderConfigured: EmailDeliveryService.hasLiveProviderConfigured(),
    };
  }

  static async adminListEntries(filter: AdminListEntriesFilter = {}) {
    const limit = Math.min(Math.max(filter.limit ?? 50, 1), 200);
    const offset = Math.max(filter.offset ?? 0, 0);

    const [entries, positions, claims] = await Promise.all([
      db
        .select({
          id: waitlistEntries.id,
          campaignId: waitlistEntries.campaignId,
          email: waitlistEntries.email,
          displayName: waitlistEntries.displayName,
          roleInterest: waitlistEntries.roleInterest,
          status: waitlistEntries.status,
          verificationSentAt: waitlistEntries.verificationSentAt,
          verificationExpiresAt: waitlistEntries.verificationExpiresAt,
          verifiedAt: waitlistEntries.verifiedAt,
          consentMarketing: waitlistEntries.consentMarketing,
          publicDisplayOptIn: waitlistEntries.publicDisplayOptIn,
          rejectedReason: waitlistEntries.rejectedReason,
          createdAt: waitlistEntries.createdAt,
          updatedAt: waitlistEntries.updatedAt,
        })
        .from(waitlistEntries)
        .orderBy(desc(waitlistEntries.createdAt)),
      db.select().from(waitlistPositions).orderBy(asc(waitlistPositions.position)),
      db
        .select({
          entryId: waitlistClaims.entryId,
          userId: waitlistClaims.userId,
          claimedAt: waitlistClaims.claimedAt,
        })
        .from(waitlistClaims),
    ]);

    const positionByEntry = new Map(positions.map((p) => [p.entryId, p]));
    const claimByEntry = new Map(claims.map((c) => [c.entryId, c]));

    let combined = entries.map((entry) => {
      const pos = positionByEntry.get(entry.id) ?? null;
      const claim = claimByEntry.get(entry.id) ?? null;
      return {
        id: entry.id,
        campaignId: entry.campaignId,
        email: entry.email,
        displayName: entry.displayName,
        roleInterest: entry.roleInterest,
        status: entry.status,
        verificationSentAt: entry.verificationSentAt,
        verificationExpiresAt: entry.verificationExpiresAt,
        verifiedAt: entry.verifiedAt,
        consentMarketing: entry.consentMarketing,
        publicDisplayOptIn: entry.publicDisplayOptIn,
        rejectedReason: entry.rejectedReason,
        createdAt: entry.createdAt,
        updatedAt: entry.updatedAt,
        position: pos?.position ?? null,
        founder: Boolean(pos?.founder),
        founderNumber: pos?.founderNumber ?? null,
        founderBadgeLabel: formatFounderBadgeLabel(pos?.founderNumber),
        assignedAt: pos?.assignedAt ?? null,
        claimedByUserId: claim?.userId ?? null,
        claimedAt: claim?.claimedAt ?? null,
      };
    });

    if (filter.status) {
      combined = combined.filter((item) => item.status === filter.status);
    }
    if (typeof filter.founder === "boolean") {
      combined = combined.filter((item) => item.founder === filter.founder);
    }
    if (typeof filter.publicDisplayOptIn === "boolean") {
      combined = combined.filter((item) => item.publicDisplayOptIn === filter.publicDisplayOptIn);
    }
    if (filter.search?.trim()) {
      const q = filter.search.trim().toLowerCase();
      combined = combined.filter(
        (item) =>
          item.email.toLowerCase().includes(q) ||
          (item.displayName && item.displayName.toLowerCase().includes(q))
      );
    }

    const total = combined.length;
    const items = combined.slice(offset, offset + limit);

    return { items, total, limit, offset };
  }

  static async adminUpdateCampaign(actorId: string, input: AdminUpdateCampaignInput) {
    const campaign = await this.getDefaultCampaign();
    if (!campaign) {
      throw new NotFoundError("Default launch campaign not found.");
    }

    let nextLaunchAtUtc: Date | null = campaign.launchAtUtc ? new Date(campaign.launchAtUtc) : null;
    if (input.launchAtUtc !== undefined) {
      if (input.launchAtUtc === null) {
        nextLaunchAtUtc = null;
      } else {
        const parsed = new Date(input.launchAtUtc);
        if (Number.isNaN(parsed.getTime())) {
          throw new BadRequestError("launchAtUtc must be a valid ISO-8601 timestamp or null.");
        }
        nextLaunchAtUtc = parsed;
      }
    }

    const nextEnabled = input.enabled !== undefined ? input.enabled : campaign.enabled;
    const nextFounderCap = input.founderCap !== undefined ? input.founderCap : campaign.founderCap;
    const nextLaunchWindowDays =
      input.launchWindowDays !== undefined ? input.launchWindowDays : campaign.launchWindowDays;

    const before = {
      enabled: campaign.enabled,
      launchAtUtc: campaign.launchAtUtc ? new Date(campaign.launchAtUtc).toISOString() : null,
      founderCap: campaign.founderCap,
      launchWindowDays: campaign.launchWindowDays,
    };

    const now = new Date();
    const [updated] = await db
      .update(launchCampaigns)
      .set({
        enabled: nextEnabled,
        launchAtUtc: nextLaunchAtUtc,
        founderCap: nextFounderCap,
        launchWindowDays: nextLaunchWindowDays,
        updatedAt: now,
      })
      .where(eq(launchCampaigns.id, campaign.id))
      .returning();

    const after = {
      enabled: updated.enabled,
      launchAtUtc: updated.launchAtUtc ? new Date(updated.launchAtUtc).toISOString() : null,
      founderCap: updated.founderCap,
      launchWindowDays: updated.launchWindowDays,
    };

    await db.insert(auditLogs).values({
      userId: actorId,
      action: "WAITLIST_CAMPAIGN_UPDATED",
      details: { campaignId: campaign.id, reason: input.reason, before, after },
    });

    return {
      ...updated,
      ...deriveLaunchMode(updated, now),
    };
  }

  static async adminResendVerification(actorId: string, entryId: string) {
    if (!EmailDeliveryService.isConfigured()) {
      throw new ServiceUnavailableError(
        "Email delivery is not configured. Cannot resend verification email.",
        { code: "EMAIL_PROVIDER_UNCONFIGURED" }
      );
    }

    const [entry] = await db
      .select()
      .from(waitlistEntries)
      .where(eq(waitlistEntries.id, entryId))
      .limit(1);

    if (!entry) {
      throw new NotFoundError("Waitlist entry not found.");
    }

    if (entry.status !== "pending_verification") {
      throw new ConflictError("Verification emails can only be resent for pending entries.");
    }

    const now = new Date();
    const rawToken = generateOneTimeToken();
    const tokenHash = sha256(rawToken);
    const expiresAt = new Date(now.getTime() + WAITLIST_VERIFY_TTL_MS);

    const priorSnapshot = {
      verificationTokenHash: entry.verificationTokenHash,
      verificationSentAt: entry.verificationSentAt,
      verificationExpiresAt: entry.verificationExpiresAt,
      updatedAt: entry.updatedAt,
    };

    await db
      .update(waitlistEntries)
      .set({
        verificationTokenHash: tokenHash,
        verificationSentAt: now,
        verificationExpiresAt: expiresAt,
        updatedAt: now,
      })
      .where(eq(waitlistEntries.id, entry.id));

    try {
      await EmailDeliveryService.sendWaitlistVerificationEmail({
        to: entry.email,
        verifyToken: rawToken,
        expiresAt,
        displayName: entry.displayName,
      });
    } catch (err) {
      await db
        .update(waitlistEntries)
        .set(priorSnapshot)
        .where(eq(waitlistEntries.id, entry.id));
      logger.error({ err, entryId: entry.id }, "Admin waitlist verification resend failed; rolled back token");
      throw new ServiceUnavailableError("Email delivery failed while resending verification.", {
        code: "EMAIL_DELIVERY_FAILED",
      });
    }

    await db.insert(auditLogs).values({
      userId: actorId,
      action: "WAITLIST_VERIFICATION_RESENT",
      details: { entryId: entry.id, expiresAt },
    });

    return { sent: true, entryId: entry.id, expiresAt: expiresAt.toISOString() };
  }

  static async adminCorrectEntry(actorId: string, entryId: string, input: AdminCorrectEntryInput) {
    return db.transaction(async (tx) => {
      const [entry] = await tx
        .select()
        .from(waitlistEntries)
        .where(eq(waitlistEntries.id, entryId))
        .for("update")
        .limit(1);

      if (!entry) {
        throw new NotFoundError("Waitlist entry not found.");
      }

      if (input.status !== undefined) {
        if (entry.status === "claimed") {
          throw new ConflictError("Cannot change the status of a claimed waitlist entry.");
        }
        if (input.status === "pending_verification") {
          const [pos] = await tx
            .select({ id: waitlistPositions.id })
            .from(waitlistPositions)
            .where(eq(waitlistPositions.entryId, entry.id))
            .limit(1);
          if (pos) {
            throw new ConflictError("Cannot revert an entry with an assigned position to pending_verification.");
          }
        }
      }

      const before = {
        status: entry.status,
        displayName: entry.displayName,
        publicDisplayOptIn: entry.publicDisplayOptIn,
        rejectedReason: entry.rejectedReason,
      };

      const now = new Date();
      const patch: Record<string, unknown> = { updatedAt: now };

      if (input.status !== undefined) {
        patch.status = input.status;
        if (input.status === "rejected") {
          patch.rejectedReason = input.reason;
          patch.verificationTokenHash = null;
          patch.verificationExpiresAt = null;
          patch.claimTokenHash = null;
          patch.claimTokenExpiresAt = null;
        } else if (input.status === "pending_verification") {
          patch.rejectedReason = null;
        }
      }
      if (input.displayName !== undefined) {
        patch.displayName = input.displayName?.trim() || null;
      }
      if (input.publicDisplayOptIn !== undefined) {
        patch.publicDisplayOptIn = input.publicDisplayOptIn;
      }

      const [updated] = await tx
        .update(waitlistEntries)
        .set(patch as any)
        .where(eq(waitlistEntries.id, entry.id))
        .returning({
          id: waitlistEntries.id,
          email: waitlistEntries.email,
          displayName: waitlistEntries.displayName,
          roleInterest: waitlistEntries.roleInterest,
          status: waitlistEntries.status,
          publicDisplayOptIn: waitlistEntries.publicDisplayOptIn,
          rejectedReason: waitlistEntries.rejectedReason,
          updatedAt: waitlistEntries.updatedAt,
        });

      const safeUpdated = {
        id: updated.id,
        email: updated.email,
        displayName: updated.displayName,
        roleInterest: updated.roleInterest,
        status: updated.status,
        publicDisplayOptIn: updated.publicDisplayOptIn,
        rejectedReason: updated.rejectedReason,
        updatedAt: updated.updatedAt,
      };

      const after = {
        status: safeUpdated.status,
        displayName: safeUpdated.displayName,
        publicDisplayOptIn: safeUpdated.publicDisplayOptIn,
        rejectedReason: safeUpdated.rejectedReason,
      };

      await tx.insert(auditLogs).values({
        userId: actorId,
        action: "WAITLIST_ENTRY_CORRECTED",
        details: { entryId: entry.id, reason: input.reason, before, after },
      });

      return safeUpdated;
    });
  }

  /**
   * Grants permanent `forged_mythic` (source: `launch_wave`) to a newly created account
   * when the campaign is enabled AND server-assigned account creation time falls strictly inside:
   *   launch_at_utc <= account_created_at < launch_at_utc + launch_window_days
   *
   * Rules:
   * - No numerical cap (no Founder 50/100 limit).
   * - No Hub interest submission required; Hub submission alone grants nothing.
   * - Immediate no-op when campaign is missing, disabled, or `launch_at_utc` is NULL.
   * - Permanent once granted and idempotent across retries.
   * - Preserves active `admin_grant` and legacy `founder_50` entitlements.
   */
  static async grantLaunchWaveForNewUserIfEligible(
    userId: string,
    accountCreatedAt: Date = new Date()
  ): Promise<boolean> {
    const campaign = await this.getDefaultCampaign();
    if (!campaign || !campaign.enabled || !campaign.launchAtUtc) {
      return false;
    }

    const launchMs = new Date(campaign.launchAtUtc).getTime();
    const windowEndMs = launchMs + campaign.launchWindowDays * 24 * 60 * 60 * 1000;
    const createdMs = new Date(accountCreatedAt).getTime();
    if (Number.isNaN(launchMs) || Number.isNaN(createdMs)) {
      return false;
    }
    if (createdMs < launchMs || createdMs >= windowEndMs) {
      return false;
    }

    const [existing] = await db
      .select()
      .from(themeEntitlements)
      .where(and(eq(themeEntitlements.userId, userId), eq(themeEntitlements.themeId, PREMIUM_THEME_ID)))
      .limit(1);

    if (existing && existing.revokedAt === null) {
      return false;
    }

    const now = new Date();
    if (existing) {
      await db
        .update(themeEntitlements)
        .set({
          source: "launch_wave",
          founderNumber: null,
          reason: "Early launch period new account signup",
          revokedAt: null,
          grantedAt: now,
          updatedAt: now,
        })
        .where(eq(themeEntitlements.id, existing.id));
    } else {
      await db.insert(themeEntitlements).values({
        userId,
        themeId: PREMIUM_THEME_ID,
        source: "launch_wave",
        founderNumber: null,
        waitlistEntryId: null,
        grantedByUserId: null,
        reason: "Early launch period new account signup",
        revokedAt: null,
        grantedAt: now,
        updatedAt: now,
      });
    }

    await db.insert(auditLogs).values({
      userId,
      action: "THEME_ENTITLEMENT_LAUNCH_WAVE_GRANTED",
      details: {
        themeId: PREMIUM_THEME_ID,
        source: "launch_wave",
        launchWindowDays: campaign.launchWindowDays,
      },
    });

    return true;
  }

  /**
   * Unlinks and anonymizes waitlist PII when a user deletes their account so
   * deleted accounts cannot be re-identified via adminListEntries.
   */
  static async anonymizeDeletedUser(userId: string, originalEmail: string): Promise<void> {
    const now = new Date();
    const suffix = userId.replace(/-/g, "").slice(0, 12);
    const anonymizedEmail = `deleted-${suffix}@deleted.armsphere.invalid`;

    const [claim] = await db
      .select()
      .from(waitlistClaims)
      .where(eq(waitlistClaims.userId, userId))
      .limit(1);

    if (claim) {
      await db
        .update(waitlistEntries)
        .set({
          email: anonymizedEmail,
          displayName: null,
          consentMarketing: false,
          publicDisplayOptIn: false,
          verificationTokenHash: null,
          verificationExpiresAt: null,
          claimTokenHash: null,
          claimTokenExpiresAt: null,
          updatedAt: now,
        })
        .where(eq(waitlistEntries.id, claim.entryId));

      await db.delete(waitlistClaims).where(eq(waitlistClaims.id, claim.id));
    }

    const normalizedOriginal = normalizeWaitlistEmail(originalEmail);
    const [matchingEntry] = await db
      .select({ id: waitlistEntries.id })
      .from(waitlistEntries)
      .where(eq(waitlistEntries.email, normalizedOriginal))
      .limit(1);

    if (matchingEntry && matchingEntry.id !== claim?.entryId) {
      await db
        .update(waitlistEntries)
        .set({
          email: `deleted-${matchingEntry.id.replace(/-/g, "").slice(0, 12)}@deleted.armsphere.invalid`,
          displayName: null,
          consentMarketing: false,
          publicDisplayOptIn: false,
          verificationTokenHash: null,
          verificationExpiresAt: null,
          claimTokenHash: null,
          claimTokenExpiresAt: null,
          updatedAt: now,
        })
        .where(eq(waitlistEntries.id, matchingEntry.id));
    }

    await db
      .update(themeEntitlements)
      .set({
        revokedAt: now,
        reason: "Account deleted",
        updatedAt: now,
      })
      .where(and(eq(themeEntitlements.userId, userId), isNull(themeEntitlements.revokedAt)));
  }

  static async adminGrantThemeEntitlement(
    actorId: string,
    input: { userId: string; themeId: typeof PREMIUM_THEME_ID; reason: string }
  ) {
    const [targetUser] = await db
      .select({ id: users.id })
      .from(users)
      .where(eq(users.id, input.userId))
      .limit(1);

    if (!targetUser) {
      throw new NotFoundError("Target user not found.");
    }

    const now = new Date();
    const [existing] = await db
      .select()
      .from(themeEntitlements)
      .where(
        and(
          eq(themeEntitlements.userId, input.userId),
          eq(themeEntitlements.themeId, input.themeId)
        )
      )
      .limit(1);

    if (existing && existing.source === "founder_50" && existing.revokedAt === null) {
      throw new ConflictError("User already holds an active Founder entitlement; refusing to overwrite it.");
    }

    let entitlement: typeof themeEntitlements.$inferSelect;
    if (existing) {
      const [updated] = await db
        .update(themeEntitlements)
        .set({
          source: "admin_grant",
          founderNumber: null,
          grantedByUserId: actorId,
          reason: input.reason,
          revokedAt: null,
          grantedAt: now,
          updatedAt: now,
        })
        .where(eq(themeEntitlements.id, existing.id))
        .returning();
      entitlement = updated;
    } else {
      const [inserted] = await db
        .insert(themeEntitlements)
        .values({
          userId: input.userId,
          themeId: input.themeId,
          source: "admin_grant",
          founderNumber: null,
          waitlistEntryId: null,
          grantedByUserId: actorId,
          reason: input.reason,
          revokedAt: null,
          grantedAt: now,
          updatedAt: now,
        })
        .returning();
      entitlement = inserted;
    }

    await db.insert(auditLogs).values({
      userId: actorId,
      action: "THEME_ENTITLEMENT_ADMIN_GRANTED",
      details: {
        entitlementId: entitlement.id,
        targetUserId: input.userId,
        themeId: input.themeId,
        reason: input.reason,
      },
    });

    return entitlement;
  }

  static async adminRevokeThemeEntitlement(
    actorId: string,
    input: {
      userId: string;
      themeId: typeof PREMIUM_THEME_ID;
      reason: string;
      confirmFounderRevoke?: boolean;
    }
  ) {
    const [existing] = await db
      .select()
      .from(themeEntitlements)
      .where(
        and(
          eq(themeEntitlements.userId, input.userId),
          eq(themeEntitlements.themeId, input.themeId),
          isNull(themeEntitlements.revokedAt)
        )
      )
      .limit(1);

    if (!existing) {
      throw new NotFoundError("Active theme entitlement not found for this user.");
    }

    if (existing.source === "founder_50" && !input.confirmFounderRevoke) {
      throw new ConflictError(
        "Refusing to revoke a Founder entitlement without explicit confirmFounderRevoke=true."
      );
    }

    const now = new Date();
    const [updated] = await db
      .update(themeEntitlements)
      .set({
        revokedAt: now,
        reason: input.reason,
        updatedAt: now,
      })
      .where(eq(themeEntitlements.id, existing.id))
      .returning();

    await db.insert(auditLogs).values({
      userId: actorId,
      action: "THEME_ENTITLEMENT_ADMIN_REVOKED",
      details: {
        entitlementId: existing.id,
        targetUserId: input.userId,
        themeId: input.themeId,
        previousSource: existing.source,
        previousFounderNumber: existing.founderNumber,
        reason: input.reason,
      },
    });

    return updated;
  }
}
