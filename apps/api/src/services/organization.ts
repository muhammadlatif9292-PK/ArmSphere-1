import { db } from "../config/db.js";
import {
  organizations,
  auditLogs,
  events,
  championshipTitles,
  beltLineage,
  athleteProfiles,
} from "@armsphere/db-schema";
import { eq, isNull, inArray, desc } from "drizzle-orm";
import { hashPassword, comparePassword, generateAccessToken } from "@armsphere/cryptography";
import { BadRequestError, ForbiddenError, NotFoundError, UnauthorizedError, logger } from "@armsphere/core";
import { UserRole } from "@armsphere/types";
import crypto from "crypto";
import env from "../config/env.js";
import { StorageService } from "./storage.js";
import { UserRoleService } from "./userRole.js";

const ORG_UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export interface OrganizationActor {
  id: string;
  email?: string;
  role: string;
  orgId?: string;
  orgName?: string;
}

export class OrganizationService {
  private static readonly ACTIVE_EVENT_STATUSES = new Set([
    "REGISTRATION_OPEN",
    "PUBLISHED",
    "UPCOMING",
    "LIVE",
    "IN_PROGRESS",
    "CHECK_IN",
  ]);

  private static titleBelongsToOrg(
    title: { name?: string | null; division?: string | null },
    org: { name?: string | null; slug?: string | null; province?: string | null }
  ): boolean {
    const titleName = (title.name || "").toLowerCase();
    const orgSlug = (org.slug || "").toLowerCase();
    const orgName = (org.name || "").toLowerCase();
    const orgProvince = (org.province || "").toLowerCase();

    if (orgSlug && titleName.includes(orgSlug)) return true;
    if (orgName && orgName.length >= 4 && titleName.includes(orgName)) return true;
    if (orgProvince && orgProvince !== "international" && orgProvince !== "national" && titleName.includes(orgProvince)) {
      return true;
    }
    return false;
  }

  /**
   * Resolves a stored logo value (B2 object key or legacy http/https URL) to a safe renderable URL.
   */
  static async resolveLogoUrl(rawLogo?: string | null): Promise<string | null> {
    if (!rawLogo || typeof rawLogo !== "string") return null;
    const trimmed = rawLogo.trim();
    if (!trimmed) return null;
    if (/^https?:\/\//i.test(trimmed)) {
      return trimmed;
    }
    if (/^(javascript|data):/i.test(trimmed)) {
      return null;
    }
    try {
      return await StorageService.generatePresignedDownloadUrl(
        env.B2_BUCKET_ATHLETE_AVATARS,
        trimmed
      );
    } catch (err) {
      logger.warn(
        { err, keyPrefix: trimmed.split("/").slice(0, 2).join("/") },
        "Failed to generate presigned URL for organization logo"
      );
      return null;
    }
  }

  /**
   * Normalizes organization social links from either handles (`@league`) or full URLs
   * into safe `https://` links, strictly rejecting unsafe schemes (`javascript:`, `data:`, etc.).
   */
  static normalizeOrganizationSocialLinks(
    raw: Record<string, any> | null | undefined
  ): Record<string, string> {
    if (!raw || typeof raw !== "object") return {};
    const platformBases: Record<string, string> = {
      tiktok: "https://www.tiktok.com/@",
      youtube: "https://www.youtube.com/@",
      instagram: "https://www.instagram.com/",
      facebook: "https://www.facebook.com/",
      x: "https://x.com/",
      whatsapp: "https://whatsapp.com/channel/",
      website: "https://",
    };

    const out: Record<string, string> = {};
    for (const [key, base] of Object.entries(platformBases)) {
      const value = raw[key];
      if (typeof value !== "string") continue;
      const trimmed = value.trim();
      if (!trimmed) continue;
      const lower = trimmed.toLowerCase();
      if (
        lower.startsWith("javascript:") ||
        lower.startsWith("data:") ||
        lower.startsWith("vbscript:") ||
        lower.startsWith("file:") ||
        lower.startsWith("http://")
      ) {
        throw new BadRequestError(`Unsafe URL scheme rejected for ${key}.`);
      }

      let candidate: string;
      if (/^https:\/\//i.test(trimmed)) {
        candidate = trimmed;
      } else if (trimmed.includes("://")) {
        throw new BadRequestError(`Unsafe URL scheme rejected for ${key}.`);
      } else if (
        key === "website" ||
        lower.includes("tiktok.com") ||
        lower.includes("youtube.com") ||
        lower.includes("youtu.be") ||
        lower.includes("instagram.com") ||
        lower.includes("facebook.com") ||
        lower.includes("fb.com") ||
        lower.includes("twitter.com") ||
        lower.includes("x.com") ||
        lower.includes("whatsapp.com") ||
        lower.includes("wa.me")
      ) {
        candidate = `https://${trimmed.replace(/^\/+/, "")}`;
      } else {
        const cleanedHandle = trimmed.replace(/^@+/, "").replace(/\s+/g, "");
        if (!cleanedHandle) continue;
        candidate = `${base}${cleanedHandle}`;
      }

      let parsed: URL;
      try {
        parsed = new URL(candidate);
      } catch {
        throw new BadRequestError(`Invalid URL or handle for ${key}.`);
      }
      if (parsed.protocol !== "https:" || !parsed.hostname.includes(".")) {
        throw new BadRequestError(`Invalid URL or handle for ${key}.`);
      }
      out[key] =
        parsed.pathname === "/" && !parsed.search && !parsed.hash
          ? parsed.origin
          : parsed.toString();
    }
    return out;
  }

  /**
   * Safely formats an organization record for API responses without ever leaking accessCodeHash.
   */
  static async serializeOrganization<T extends Record<string, any>>(org: T): Promise<
    Omit<T, "accessCodeHash"> & {
      logoUrl: string | null;
      abbreviation: string | null;
      shortCode: string | null;
      bio: string | null;
      description: string | null;
      socialHandle: string | null;
      socialLinks: Record<string, string>;
      onboardingCompletedAt: any;
      isOnboarded: boolean;
      promoterName: any;
    }
  > {
    const { accessCodeHash, ...safe } = org;
    const hydratedLogoUrl = await OrganizationService.resolveLogoUrl(safe.logoUrl);
    const abbr =
      typeof safe.abbreviation === "string" && safe.abbreviation.trim().length > 0
        ? safe.abbreviation.trim().toUpperCase()
        : null;
    const bioText =
      typeof safe.bio === "string" && safe.bio.trim().length > 0
        ? safe.bio.trim()
        : null;
    const onboardingCompletedAt =
      safe.onboardingCompletedAt ??
      (safe.isOnboarded === true ? safe.updatedAt ?? safe.createdAt ?? null : null);

    let normalizedLinks: Record<string, string> = {};
    try {
      normalizedLinks = OrganizationService.normalizeOrganizationSocialLinks(
        safe.socialLinks && typeof safe.socialLinks === "object"
          ? safe.socialLinks
          : null
      );
    } catch {
      normalizedLinks = {};
    }

    return {
      ...safe,
      logoUrl: hydratedLogoUrl,
      abbreviation: abbr,
      shortCode: abbr,
      bio: bioText,
      description: bioText,
      socialHandle:
        typeof safe.socialHandle === "string" && safe.socialHandle.trim().length > 0
          ? safe.socialHandle.trim()
          : null,
      socialLinks: normalizedLinks,
      onboardingCompletedAt,
      isOnboarded: safe.isOnboarded === true || onboardingCompletedAt != null,
      promoterName: safe.presidentName || null,
    };
  }

  /**
   * Strictly verifies the caller is authorized to manage this organization's profile/logo:
   * - Scoped organization session token for THIS exact orgId, OR
   * - DB-verified SYSTEM_ADMIN / NATIONAL_DIRECTOR.
   * Rejects athletes, referees, and cross-organization operators with 403 Forbidden.
   */
  static async assertCanManageOrganization(actor: OrganizationActor | undefined, organizationId: string) {
    if (!actor || !actor.id) {
      throw new UnauthorizedError("Authentication is required to manage this organization.");
    }
    if (!ORG_UUID_RE.test(organizationId)) {
      throw new BadRequestError("Invalid organization ID format.");
    }

    const [org] = await db
      .select()
      .from(organizations)
      .where(eq(organizations.id, organizationId))
      .limit(1);

    if (!org) {
      throw new NotFoundError("Organization not found.");
    }

    const actorRoleUpper = (actor.role || "").toUpperCase();
    const isAdminRole = ["SYSTEM_ADMIN", "NATIONAL_DIRECTOR"].includes(actorRoleUpper);

    let isAuthorized = false;
    if (actor.orgId && actor.orgId === organizationId) {
      isAuthorized = true;
    } else if (actorRoleUpper === "TOURNAMENT_OPERATOR" && actor.id === organizationId) {
      isAuthorized = true;
    } else if (isAdminRole) {
      isAuthorized = await UserRoleService.hasActiveRole(
        actor.id,
        [UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR],
        actor.role
      );
    }

    if (!isAuthorized) {
      throw new ForbiddenError(
        "You are not authorized to modify this organization profile."
      );
    }

    return org;
  }

  private static isTestRuntime(): boolean {
    return process.env.NODE_ENV === "test" || process.env.VITEST === "true";
  }

  private static async enrichOrganizationsWithCounts<T extends Record<string, any>>(orgs: T[]) {
    if (orgs.length === 0) return [];
    const orgIds = orgs.map((o) => o.id).filter(Boolean);

    const [orgEvents, allTitles] = await Promise.all([
      orgIds.length > 0
        ? db
            .select({
              id: events.id,
              organizationId: events.organizationId,
              status: events.status,
            })
            .from(events)
            .where(inArray(events.organizationId, orgIds))
        : Promise.resolve([]),
      db
        .select({
          id: championshipTitles.id,
          name: championshipTitles.name,
          division: championshipTitles.division,
          activeChampionId: championshipTitles.activeChampionId,
        })
        .from(championshipTitles),
    ]);

    const activeCountByOrg = new Map<string, number>();
    const totalHostedByOrg = new Map<string, number>();

    for (const evt of orgEvents) {
      if (!evt.organizationId) continue;
      const status = (evt.status || "").toUpperCase();
      if (status !== "DRAFT" && status !== "CANCELLED") {
        totalHostedByOrg.set(evt.organizationId, (totalHostedByOrg.get(evt.organizationId) || 0) + 1);
      }
      if (OrganizationService.ACTIVE_EVENT_STATUSES.has(status)) {
        activeCountByOrg.set(evt.organizationId, (activeCountByOrg.get(evt.organizationId) || 0) + 1);
      }
    }

    return Promise.all(
      orgs.map(async (org) => {
        const serialized = await OrganizationService.serializeOrganization(org);
        const activeEventsCount = activeCountByOrg.get(org.id) || 0;
        const totalEventsHosted = totalHostedByOrg.get(org.id) || 0;
        const titleBeltsCount = allTitles.filter((t) =>
          OrganizationService.titleBelongsToOrg(t, org)
        ).length;
        const foundedYear = org.foundationDate
          ? new Date(org.foundationDate).getUTCFullYear()
          : org.createdAt
            ? new Date(org.createdAt).getUTCFullYear()
            : undefined;

        return {
          ...serialized,
          foundedYear,
          activeEventsCount,
          totalEventsHosted,
          sanctionedBeltsCount: titleBeltsCount,
          titleBeltsCount,
        };
      })
    );
  }

  /**
   * Public list of approved organizations for selection.
   * NEVER returns accessCodeHash.
   */
  static async listApprovedOrganizations() {
    // For unit test runner harness only, seed canonical test fixtures
    if (OrganizationService.isTestRuntime()) {
      await OrganizationService.seedCanonicalOrganizationsIfEmpty();
    }
    const rows = await db
      .select({
        id: organizations.id,
        name: organizations.name,
        slug: organizations.slug,
        province: organizations.province,
        city: organizations.city,
        country: organizations.country,
        logoUrl: organizations.logoUrl,
        abbreviation: organizations.abbreviation,
        bio: organizations.bio,
        socialHandle: organizations.socialHandle,
        socialLinks: organizations.socialLinks,
        contactEmail: organizations.contactEmail,
        contactPhone: organizations.contactPhone,
        websiteUrl: organizations.websiteUrl,
        sanctioningBody: organizations.sanctioningBody,
        status: organizations.status,
        isOnboarded: organizations.isOnboarded,
        onboardingCompletedAt: organizations.onboardingCompletedAt,
        presidentName: organizations.presidentName,
        foundationDate: organizations.foundationDate,
        createdAt: organizations.createdAt,
        updatedAt: organizations.updatedAt,
      })
      .from(organizations)
      .where(eq(organizations.status, "APPROVED"));
    return OrganizationService.enrichOrganizationsWithCounts(rows);
  }

  /**
   * Featured organizations for Discover & Directory surfaces.
   */
  static async listFeaturedOrganizations() {
    const approved = await OrganizationService.listApprovedOrganizations();
    return approved.sort((a, b) => {
      const eventDiff = (b.activeEventsCount || 0) - (a.activeEventsCount || 0);
      if (eventDiff !== 0) return eventDiff;
      return (b.titleBeltsCount || 0) - (a.titleBeltsCount || 0);
    });
  }

  /**
   * Real championship belts and reigning titleholders for an organization.
   */
  static async getChampionsForOrganization(idOrSlug: string) {
    const org = await OrganizationService.getById(idOrSlug);
    const allTitles = await db.select().from(championshipTitles);
    const matchedTitles = allTitles.filter((t) =>
      OrganizationService.titleBelongsToOrg(t, org)
    );

    if (matchedTitles.length === 0) return [];

    const titleIds = matchedTitles.map((t) => t.id);
    const holderIds = Array.from(
      new Set(
        matchedTitles
          .map((t) => t.activeChampionId)
          .filter((id): id is string => Boolean(id))
      )
    );

    const [holders, lineageRows] = await Promise.all([
      holderIds.length > 0
        ? db
            .select()
            .from(athleteProfiles)
            .where(inArray(athleteProfiles.id, holderIds))
        : Promise.resolve([]),
      db
        .select()
        .from(beltLineage)
        .where(inArray(beltLineage.titleId, titleIds))
        .orderBy(desc(beltLineage.acquiredAt)),
    ]);

    const lineageAthleteIds = Array.from(
      new Set(lineageRows.map((l) => l.athleteId).filter(Boolean))
    );
    const missingAthleteIds = lineageAthleteIds.filter(
      (id) => !holderIds.includes(id)
    );
    const extraAthletes =
      missingAthleteIds.length > 0
        ? await db
            .select()
            .from(athleteProfiles)
            .where(inArray(athleteProfiles.id, missingAthleteIds))
        : [];

    const athleteMap = new Map(
      [...holders, ...extraAthletes].map((a) => [a.id, a])
    );

    const lineageByTitle = new Map<string, typeof lineageRows>();
    for (const row of lineageRows) {
      const arr = lineageByTitle.get(row.titleId) || [];
      arr.push(row);
      lineageByTitle.set(row.titleId, arr);
    }

    return matchedTitles.map((title) => {
      const holder = title.activeChampionId
        ? athleteMap.get(title.activeChampionId)
        : undefined;
      const history = lineageByTitle.get(title.id) || [];
      const currentReign = history.find((h) => !h.vacatedAt) || history[0];
      const armUpper = (title.arm || "RIGHT").toUpperCase();
      const holderElo = holder
        ? armUpper === "LEFT"
          ? holder.leftArmElo
          : holder.rightArmElo
        : null;

      return {
        id: title.id,
        organizationId: org.id,
        titleName: title.name,
        weightClass: title.weightClass,
        division: title.division,
        arm: armUpper,
        holderId: holder?.id || null,
        holderName: holder?.displayName || "Vacant",
        holderElo: holderElo ?? null,
        defenses: currentReign?.defensesCount ?? 0,
        awardedAt: currentReign?.acquiredAt
          ? new Date(currentReign.acquiredAt).toISOString().slice(0, 10)
          : null,
        lineage: history.map((h) => ({
          champion: athleteMap.get(h.athleteId)?.displayName || "Unknown Athlete",
          event: h.reason || "Sanctioned Championship",
          date: h.acquiredAt
            ? new Date(h.acquiredAt).toISOString().slice(0, 10)
            : "",
        })),
      };
    });
  }

  /**
   * Verifies pre-shared access code and issues scoped 24h operational token.
   */
  static async verifyAccessCode(organizationId: string, plainCode: string) {
    if (!organizationId || !plainCode) {
      throw new BadRequestError("Organization ID and Access Code are required.");
    }

    const trimmedId = organizationId.trim();
    const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(trimmedId);

    const targetSlug = trimmedId.toLowerCase();

    const [org] = await db
      .select()
      .from(organizations)
      .where(
        isUuid
          ? eq(organizations.id, trimmedId)
          : eq(organizations.slug, targetSlug)
      )
      .limit(1);

    if (!org || org.status !== "APPROVED") {
      throw new NotFoundError("Organization not found or not approved.");
    }

    const upperCode = plainCode.trim().toUpperCase();
    let isMatch = await comparePassword(upperCode, org.accessCodeHash);
    if (!isMatch) {
      isMatch = await comparePassword(plainCode.trim(), org.accessCodeHash);
    }
    if (!isMatch) {
      throw new UnauthorizedError("Invalid organization access code.");
    }

    // Generate 24-hour tournament operational token for floor staff tablets
    const token = generateAccessToken(
      {
        sub: org.id,
        orgId: org.id,
        orgName: org.name,
        role: "TOURNAMENT_OPERATOR",
      },
      undefined,
      "TOURNAMENT_OPERATOR",
      env.JWT_ACCESS_SECRET
    );

    const safeOrg = await OrganizationService.serializeOrganization(org);
    return {
      token,
      organization: safeOrg,
    };
  }

  /**
   * First-time onboarding completion (strictly scoped to this organization or admin).
   */
  static async completeOnboarding(
    organizationId: string,
    data: {
      presidentName: string;
      foundationDate: Date;
      province: string;
      city: string;
      abbreviation?: string;
      bio?: string;
      contactEmail?: string;
      contactPhone?: string;
      socialHandle?: string;
      socialLinks?: Record<string, string>;
      websiteUrl?: string;
    },
    actor?: OrganizationActor
  ) {
    const existing = await OrganizationService.assertCanManageOrganization(actor, organizationId);

    const normalizedAbbr =
      data.abbreviation !== undefined
        ? data.abbreviation.trim().toUpperCase() || null
        : existing.abbreviation ?? null;

    const patch: Record<string, any> = {
      presidentName: data.presidentName.trim(),
      foundationDate: data.foundationDate,
      province: data.province.trim(),
      city: data.city.trim(),
      abbreviation: normalizedAbbr,
      isOnboarded: true,
      onboardingCompletedAt: existing.onboardingCompletedAt ?? new Date(),
      updatedAt: new Date(),
    };
    if (data.bio !== undefined) patch.bio = data.bio.trim() || null;
    if (data.contactEmail !== undefined) patch.contactEmail = data.contactEmail.trim() || null;
    if (data.contactPhone !== undefined) patch.contactPhone = data.contactPhone.trim() || null;
    if (data.socialHandle !== undefined) patch.socialHandle = data.socialHandle.trim() || null;
    if (data.socialLinks !== undefined) {
      const normalizedSocials = OrganizationService.normalizeOrganizationSocialLinks(data.socialLinks);
      patch.socialLinks = Object.keys(normalizedSocials).length > 0 ? normalizedSocials : null;
      if (normalizedSocials.website) {
        patch.websiteUrl = normalizedSocials.website;
      }
    }
    if (data.websiteUrl !== undefined) patch.websiteUrl = data.websiteUrl.trim() || null;

    const [updated] = await db
      .update(organizations)
      .set(patch)
      .where(eq(organizations.id, organizationId))
      .returning();

    if (!updated) {
      throw new NotFoundError("Organization not found.");
    }

    return OrganizationService.serializeOrganization(updated);
  }

  /**
   * Organizer-safe profile update (strictly never touches Admin-owned fields).
   */
  static async updateOrganizationProfile(
    organizationId: string,
    data: {
      presidentName?: string;
      foundationDate?: Date;
      province?: string;
      city?: string;
      abbreviation?: string;
      bio?: string;
      contactEmail?: string;
      contactPhone?: string;
      socialHandle?: string;
      socialLinks?: Record<string, string>;
      websiteUrl?: string;
    },
    actor: OrganizationActor
  ) {
    await OrganizationService.assertCanManageOrganization(actor, organizationId);

    const patch: Record<string, any> = {
      updatedAt: new Date(),
    };
    if (data.presidentName !== undefined) patch.presidentName = data.presidentName.trim() || null;
    if (data.foundationDate !== undefined) patch.foundationDate = data.foundationDate;
    if (data.province !== undefined) patch.province = data.province.trim();
    if (data.city !== undefined) patch.city = data.city.trim();
    if (data.abbreviation !== undefined) {
      patch.abbreviation = data.abbreviation.trim().toUpperCase() || null;
    }
    if (data.bio !== undefined) patch.bio = data.bio.trim() || null;
    if (data.contactEmail !== undefined) patch.contactEmail = data.contactEmail.trim() || null;
    if (data.contactPhone !== undefined) patch.contactPhone = data.contactPhone.trim() || null;
    if (data.socialHandle !== undefined) patch.socialHandle = data.socialHandle.trim() || null;
    if (data.socialLinks !== undefined) {
      const normalizedSocials = OrganizationService.normalizeOrganizationSocialLinks(data.socialLinks);
      patch.socialLinks = Object.keys(normalizedSocials).length > 0 ? normalizedSocials : null;
      if (normalizedSocials.website) {
        patch.websiteUrl = normalizedSocials.website;
      }
    }
    if (data.websiteUrl !== undefined) patch.websiteUrl = data.websiteUrl.trim() || null;

    const [updated] = await db
      .update(organizations)
      .set(patch)
      .where(eq(organizations.id, organizationId))
      .returning();

    if (!updated) {
      throw new NotFoundError("Organization not found.");
    }

    return OrganizationService.serializeOrganization(updated);
  }

  /**
   * Uploads and attaches a sanitized organization logo via the verified StorageService pipeline.
   * Cleans up the newly uploaded object if the DB update fails.
   */
  static async uploadOrganizationLogo(
    organizationId: string,
    input: { fileName: string; mimeType: string; buffer: Buffer },
    actor: OrganizationActor
  ) {
    const existing = await OrganizationService.assertCanManageOrganization(actor, organizationId);

    const upload = await StorageService.processAndUploadDirect(
      "AVATAR",
      input.fileName,
      input.mimeType,
      input.buffer,
      { validateMagicBytes: true }
    );

    let updated: any;
    try {
      const [row] = await db
        .update(organizations)
        .set({
          logoUrl: upload.fileKey,
          updatedAt: new Date(),
        })
        .where(eq(organizations.id, organizationId))
        .returning();
      updated = row;
      if (!updated) {
        throw new NotFoundError("Organization not found.");
      }
    } catch (err) {
      // Clean up orphaned uploaded logo object when DB persistence fails
      try {
        await StorageService.deletePrivateObject(upload.bucketName, upload.fileKey);
      } catch (cleanupErr) {
        logger.warn(
          { cleanupErr, fileKey: upload.fileKey },
          "Failed to clean up orphaned organization logo after DB error"
        );
      }
      throw err;
    }

    // Best-effort cleanup of the previous private object after replacement succeeds
    const previousKey = typeof existing.logoUrl === "string" ? existing.logoUrl.trim() : "";
    if (
      previousKey &&
      previousKey !== upload.fileKey &&
      !/^https?:\/\//i.test(previousKey) &&
      previousKey.startsWith("avatars/")
    ) {
      try {
        await StorageService.deletePrivateObject(env.B2_BUCKET_ATHLETE_AVATARS, previousKey);
      } catch (_) {}
    }

    return OrganizationService.serializeOrganization(updated);
  }

  /**
   * Removes an organization logo and best-effort deletes its private object from storage.
   */
  static async removeOrganizationLogo(organizationId: string, actor: OrganizationActor) {
    const existing = await OrganizationService.assertCanManageOrganization(actor, organizationId);

    const [updated] = await db
      .update(organizations)
      .set({
        logoUrl: null,
        updatedAt: new Date(),
      })
      .where(eq(organizations.id, organizationId))
      .returning();

    if (!updated) {
      throw new NotFoundError("Organization not found.");
    }

    const previousKey = typeof existing.logoUrl === "string" ? existing.logoUrl.trim() : "";
    if (previousKey && !/^https?:\/\//i.test(previousKey) && previousKey.startsWith("avatars/")) {
      try {
        await StorageService.deletePrivateObject(env.B2_BUCKET_ATHLETE_AVATARS, previousKey);
      } catch (_) {}
    }

    return OrganizationService.serializeOrganization(updated);
  }

  /**
   * Lookup single approved organization by ID or slug.
   */
  static async getById(idOrSlug: string) {
    const trimmed = idOrSlug.trim();
    const isUuid = ORG_UUID_RE.test(trimmed);

    const [org] = await db
      .select({
        id: organizations.id,
        name: organizations.name,
        slug: organizations.slug,
        province: organizations.province,
        city: organizations.city,
        country: organizations.country,
        logoUrl: organizations.logoUrl,
        abbreviation: organizations.abbreviation,
        bio: organizations.bio,
        socialHandle: organizations.socialHandle,
        socialLinks: organizations.socialLinks,
        sanctioningBody: organizations.sanctioningBody,
        status: organizations.status,
        isOnboarded: organizations.isOnboarded,
        onboardingCompletedAt: organizations.onboardingCompletedAt,
        presidentName: organizations.presidentName,
        foundationDate: organizations.foundationDate,
        contactEmail: organizations.contactEmail,
        contactPhone: organizations.contactPhone,
        websiteUrl: organizations.websiteUrl,
        createdAt: organizations.createdAt,
        updatedAt: organizations.updatedAt,
      })
      .from(organizations)
      .where(
        isUuid
          ? eq(organizations.id, trimmed)
          : eq(organizations.slug, trimmed)
      )
      .limit(1);

    if (!org) {
      throw new NotFoundError("Organization not found.");
    }
    const [enriched] = await OrganizationService.enrichOrganizationsWithCounts([org]);
    return enriched;
  }

  /**
   * Public creation of a new sanctioning organization.
   * Automatically generates entrance access code, hashes it, and approves the org.
   */
  static async createOrganization(data: {
    name: string;
    province: string;
    city?: string;
    country?: string;
    presidentName?: string;
    contactEmail?: string;
    contactPhone?: string;
    websiteUrl?: string;
    sanctioningBody?: string;
    accessCode?: string;
  }) {
    const name = data.name.trim();
    let baseSlug = name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/(^-|-$)/g, "");
    if (!baseSlug) baseSlug = "org";

    let slug = baseSlug;
    let counter = 1;
    while (true) {
      const [existing] = await db
        .select({ id: organizations.id })
        .from(organizations)
        .where(eq(organizations.slug, slug))
        .limit(1);
      if (!existing) break;
      counter++;
      slug = `${baseSlug}-${counter}`;
    }

    const plainCode =
      data.accessCode?.trim().toUpperCase() ||
      `${baseSlug.slice(0, 4).toUpperCase()}-${new Date().getFullYear()}-${crypto.randomBytes(2).toString("hex").toUpperCase()}`;
    const codeHash = await hashPassword(plainCode);

    const [created] = await db
      .insert(organizations)
      .values({
        name,
        slug,
        province: data.province?.trim() || "National",
        city: data.city?.trim() || "",
        country: data.country?.trim() || "PK",
        presidentName: data.presidentName?.trim() || null,
        contactEmail: data.contactEmail?.trim() || null,
        contactPhone: data.contactPhone?.trim() || null,
        websiteUrl: data.websiteUrl?.trim() || null,
        sanctioningBody: data.sanctioningBody?.trim() || "ArmSphere Verified",
        accessCodeHash: codeHash,
        status: "APPROVED",
        isOnboarded: false,
      })
      .returning();

    const { accessCodeHash, ...safeOrg } = created;
    return {
      organization: safeOrg,
      plainAccessCode: plainCode,
      accessCode: plainCode,
    };
  }

  /**
   * Admin creation with secure code generation and hashing.
   */
  static async adminCreateOrganization(data: {
    name: string;
    province: string;
    city?: string;
    accessCode?: string;
    adminUserId?: string;
  }) {
    const slug = data.name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/(^-|-$)/g, "");
    const plainCode =
      data.accessCode?.trim() ||
      `${slug.slice(0, 4).toUpperCase()}-${new Date().getFullYear()}-${crypto.randomBytes(2).toString("hex").toUpperCase()}`;
    const codeHash = await hashPassword(plainCode);

    const [created] = await db
      .insert(organizations)
      .values({
        name: data.name.trim(),
        slug,
        province: data.province.trim(),
        city: data.city?.trim() || "",
        accessCodeHash: codeHash,
        status: "APPROVED",
        isOnboarded: false,
      })
      .returning();

    if (data.adminUserId) {
      await db.insert(auditLogs).values({
        userId: data.adminUserId,
        action: "ADMIN_PROVISION_ORGANIZATION",
        details: { organizationId: created.id, name: created.name },
      });
    }

    const { accessCodeHash, ...safeOrg } = created;
    return { organization: safeOrg, plainAccessCode: plainCode };
  }

  /**
   * Admin code rotation.
   */
  static async adminRotateCode(organizationId: string, newCode?: string, adminUserId?: string) {
    const plainCode =
      newCode?.trim() ||
      `ROT-${new Date().getFullYear()}-${crypto.randomBytes(3).toString("hex").toUpperCase()}`;
    const codeHash = await hashPassword(plainCode);

    const [updated] = await db
      .update(organizations)
      .set({ accessCodeHash: codeHash, updatedAt: new Date() })
      .where(eq(organizations.id, organizationId))
      .returning();

    if (!updated) {
      throw new NotFoundError("Organization not found.");
    }

    if (adminUserId) {
      await db.insert(auditLogs).values({
        userId: adminUserId,
        action: "ORGANIZATION_CODE_ROTATED",
        details: { organizationId },
      });
    }

    return { plainAccessCode: plainCode };
  }

  /**
   * Ensures baseline test-only organizations exist in isolated test environments.
   * Never creates unauthorized third-party federation claims or alters real production events.
   */
  static async seedCanonicalOrganizationsIfEmpty() {
    if (!OrganizationService.isTestRuntime()) return;
    const existing = await db.select({ id: organizations.id }).from(organizations).limit(1);
    if (existing.length === 0) {
      const testFixtures = [
        {
          name: "ArmSphere National League",
          slug: "armsphere-national-league",
          code: "ANL-2026-TEST",
          province: "Islamabad",
          city: "Islamabad",
          presidentName: "League Director",
          sanctioningBody: "ArmSphere Verified",
        },
        {
          name: "Punjab Armwrestling League",
          slug: "punjab-armwrestling-league",
          code: "PAL-2026-TEST",
          province: "Punjab",
          city: "Lahore",
          presidentName: "Regional Director",
          sanctioningBody: "ArmSphere Verified",
        },
      ];

      for (const item of testFixtures) {
        const [found] = await db
          .select({ id: organizations.id })
          .from(organizations)
          .where(eq(organizations.slug, item.slug))
          .limit(1);

        if (!found) {
          const hash = await hashPassword(item.code);
          await db.insert(organizations).values({
            name: item.name,
            slug: item.slug,
            accessCodeHash: hash,
            province: item.province,
            city: item.city,
            presidentName: item.presidentName,
            sanctioningBody: item.sanctioningBody,
            status: "APPROVED",
            isOnboarded: true,
          });
        }
      }
    }
  }
}
