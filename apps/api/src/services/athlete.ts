import { eq, and, ilike, or, SQL, desc, notInArray, inArray, sql } from "drizzle-orm";
import { db } from "../config/db.js";
import { 
  users, 
  athleteProfiles, 
  athleteClubs, 
  athleteVerifications, 
  athleteDocuments, 
  athleteBiometrics, 
  athleteBiometricHistory,
  athleteMeasurements, 
  athleteSocialLinks, 
  athleteProfileHistory,
  auditLogs,
  blockedUsers,
  tournamentMatches,
  brackets,
  matches,
  championshipTitles,
  refereeCertifications,
  organizations,
  teams,
  userRoleGrants,
  officialWeighins,
  eventRegistrations,
  events
} from "@armsphere/db-schema";
import { 
  NotFoundError, 
  BadRequestError, 
  ForbiddenError, 
  ConflictError, 
  logger 
} from "@armsphere/core";
import {
  buildDeduplicatedHeadToHead,
  computeDeduplicatedCareerRecord,
} from "../utils/careerRecord.js";
import {
  UserRole,
  IdentityVerificationStatus,
  PhoneVerificationStatus,
  BiometricsVerificationStatus,
  BiometricsSource,
} from "@armsphere/types";
import { auditLedgerService } from "./auditLedger.js";
import {
  generateLocationFuzzSeed,
  normalizeLocationVisibility,
  sanitizeAthleteLocationForViewer,
} from "./locationPrivacy.js";
import {
  formatMaskedCnicFromLast4,
  maskPhoneE164,
  normalizeIdentityStatus,
  normalizePhoneStatus,
} from "./identityVerification.js";
import { resolveCertIssuerMeta } from "./certificationHelpers.js";

export const PHYSICAL_BIOMETRIC_FIELDS = [
  "forearmCircumference",
  "bicepCircumference",
  "handLength",
  "handWidth",
  "palmLength",
  "armSpan",
] as const;

export type PhysicalBiometricField = (typeof PHYSICAL_BIOMETRIC_FIELDS)[number];

export const PHYSICAL_BIOMETRIC_BOUNDS_CM: Record<
  PhysicalBiometricField,
  { min: number; max: number; label: string }
> = {
  forearmCircumference: { min: 15, max: 70, label: "Forearm Circumference" },
  bicepCircumference: { min: 18, max: 80, label: "Bicep Circumference" },
  handLength: { min: 10, max: 35, label: "Hand Length" },
  handWidth: { min: 5, max: 20, label: "Hand Width" },
  palmLength: { min: 6, max: 25, label: "Palm Length" },
  armSpan: { min: 110, max: 260, label: "Arm Span" },
};

const OFFICIAL_BIOMETRICS_ROLES = new Set<string>([
  UserRole.REFEREE,
  UserRole.TOURNAMENT_OPERATOR,
  UserRole.PROVINCIAL_DIRECTOR,
  UserRole.NATIONAL_DIRECTOR,
  UserRole.SYSTEM_ADMIN,
]);

function roundTo2(val: number): number {
  return Math.round(val * 100) / 100;
}

function validateCanonicalBiometricPayload(
  raw: Record<string, unknown>
): Partial<Record<PhysicalBiometricField, number | null>> {
  const sanitized: Partial<Record<PhysicalBiometricField, number | null>> = {};
  for (const field of PHYSICAL_BIOMETRIC_FIELDS) {
    if (!Object.prototype.hasOwnProperty.call(raw, field)) continue;
    const val = raw[field];
    if (val === undefined) continue;
    if (val === null) {
      sanitized[field] = null;
      continue;
    }
    if (typeof val !== "number" || !Number.isFinite(val)) {
      throw new BadRequestError(
        `${PHYSICAL_BIOMETRIC_BOUNDS_CM[field].label} must be a valid positive number in cm.`,
        { code: "INVALID_BIOMETRIC_VALUE", details: { field } }
      );
    }
    const { min, max, label } = PHYSICAL_BIOMETRIC_BOUNDS_CM[field];
    if (val <= 0 || val < min || val > max) {
      throw new BadRequestError(
        `${label} must be between ${min} cm and ${max} cm.`,
        { code: "BIOMETRIC_OUT_OF_RANGE", details: { field, minCm: min, maxCm: max } }
      );
    }
    sanitized[field] = roundTo2(val);
  }
  return sanitized;
}

export interface CreateProfileInput {
  displayName: string;
  biography?: string;
  province: string;
  city: string;
  clubId?: string;
  handedness: string;
  dominantArm: string;
  dateOfBirth: string; // ISO string
  gender: string;
  weightClass: string;
  height?: number;
  weight?: number;
  reach?: number;
  profilePhoto?: string;
  latitude?: number | null;
  longitude?: number | null;
  locationVisibility?: string;
}

export interface UpdateProfileInput {
  displayName?: string;
  biography?: string;
  province?: string;
  city?: string;
  clubId?: string | null;
  handedness?: string;
  dominantArm?: string;
  dateOfBirth?: string;
  gender?: string;
  weightClass?: string;
  height?: number;
  weight?: number;
  reach?: number;
  profilePhoto?: string;
  profileVisibility?: string;
  isSearchable?: boolean;
  latitude?: number | null;
  longitude?: number | null;
  locationVisibility?: string;
}

export class AthleteService {
  /**
   * Helper to ensure athlete_verification record exists with default UNVERIFIED status
   */
  private static async ensureVerificationRecord(athleteId: string) {
    const [existing] = await db
      .select()
      .from(athleteVerifications)
      .where(eq(athleteVerifications.athleteId, athleteId))
      .limit(1);

    if (!existing) {
      await db.insert(athleteVerifications).values({
        athleteId,
        status: "UNVERIFIED",
      });
    }
  }

  /**
   * Create standard athlete profile
   */
  static async createProfile(userId: string, input: CreateProfileInput, ipAddress?: string, userAgent?: string) {
    // 1. Verify user exists
    const [user] = await db
      .select()
      .from(users)
      .where(eq(users.id, userId))
      .limit(1);

    if (!user) {
      throw new NotFoundError("User account not found");
    }

    // 2. Ensure profile doesn't already exist
    const [existing] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.userId, userId))
      .limit(1);

    if (existing) {
      throw new ConflictError("Athlete profile already exists for this user. Use PATCH instead.");
    }

    // 3. Insert profile
    const [profile] = await db
      .insert(athleteProfiles)
      .values({
        userId,
        displayName: input.displayName,
        biography: input.biography,
        province: input.province,
        city: input.city,
        clubId: input.clubId || null,
        handedness: input.handedness,
        dominantArm: input.dominantArm,
        dateOfBirth: new Date(input.dateOfBirth),
        gender: input.gender,
        weightClass: input.weightClass,
        height: input.height || null,
        weight: input.weight || null,
        reach: input.reach || null,
        profilePhoto: input.profilePhoto || null,
        latitude: input.latitude ?? null,
        longitude: input.longitude ?? null,
        locationVisibility: normalizeLocationVisibility(input.locationVisibility),
        locationFuzzSeed: generateLocationFuzzSeed(userId),
        profileQrCode: (user as any).profileQrCode || `ARMSPHERE-ATHLETE-QR:${userId}`,
      })
      .returning();

    // 4. Initialize supporting structures
    await this.ensureVerificationRecord(userId);

    // Initial Biometrics entry
    await db.insert(athleteBiometrics).values({
      athleteId: userId,
    });

    // Initial Measurements entry
    await db.insert(athleteMeasurements).values({
      athleteId: userId,
      height: input.height || null,
      weight: input.weight || null,
      reach: input.reach || null,
    });

    // Initial Social Links entry
    await db.insert(athleteSocialLinks).values({
      athleteId: userId,
    });

    // 5. Audit Logging
    await db.insert(auditLogs).values({
      userId,
      action: "ATHLETE_PROFILE_CREATE",
      details: { profileId: profile.id, displayName: profile.displayName },
      ipAddress,
      userAgent,
    });

    // 6. Push history record
    await db.insert(athleteProfileHistory).values({
      athleteId: userId,
      changedBy: userId,
      oldData: null,
      newData: profile,
    });

    return sanitizeAthleteLocationForViewer(profile, userId);
  }

  /**
   * Retrieve complete athlete profile aggregated with verification status, biometrics, measurements, and social links
   *
   * Accepts either an auth user id (self flows) or an athlete profile id
   * (search / leaderboard / social list rows carry profile ids) so that
   * profile navigation works from every surface.
   */
  static async getProfileByUserId(userIdOrProfileId: string, viewerUserId?: string, viewerRole?: string) {
    let [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.userId, userIdOrProfileId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    if (!profile && UUID_RE.test(userIdOrProfileId)) {
      [profile] = await db
        .select()
        .from(athleteProfiles)
        .where(and(eq(athleteProfiles.id, userIdOrProfileId), eq(athleteProfiles.isDeleted, false)))
        .limit(1);
    }

    if (!profile) {
      throw new NotFoundError("Athlete profile not found");
    }

    // Supporting tables are keyed by the owner's auth user id
    const ownerUserId = profile.userId;

    if (viewerUserId && viewerUserId !== ownerUserId) {
      if (profile.profileVisibility === "GYM_ONLY") {
        // Fetch viewer's profile to check their clubId
        const [viewerProfile] = await db
          .select()
          .from(athleteProfiles)
          .where(eq(athleteProfiles.userId, viewerUserId))
          .limit(1);

        if (!viewerProfile || !profile.clubId || viewerProfile.clubId !== profile.clubId) {
          throw new ForbiddenError("You cannot view this profile because it is set to Gym-only visibility.");
        }
      }
    }

    const candidateIds = Array.from(new Set([profile.id, profile.userId].filter(Boolean)));

    // Fetch all supporting tables + match history in parallel instead of 8 sequential round trips
    const [
      userRows,
      clubRows,
      verificationRows,
      biometricsRows,
      measurementsRows,
      socialsRows,
      verifiedMatches,
      completedTourneyMatches,
      activeTitles,
      certRows,
      roleGrantRows,
    ] = await Promise.all([
      Promise.resolve(
        db
          .select({
            profileQrCode: users.profileQrCode,
            fullName: users.fullName,
            role: users.role,
            phoneVerificationStatus: users.phoneVerificationStatus,
            phoneNumberE164: users.phoneNumberE164,
          })
          .from(users)
          .where(eq(users.id, ownerUserId))
          .limit(1)
      ).catch(() => []),
      profile.clubId
        ? Promise.resolve(
            db
              .select()
              .from(athleteClubs)
              .where(eq(athleteClubs.id, profile.clubId))
              .limit(1)
          ).catch(() => [])
        : Promise.resolve([]),
      Promise.resolve(
        db
          .select()
          .from(athleteVerifications)
          .where(eq(athleteVerifications.athleteId, ownerUserId))
          .limit(1)
      ).catch(() => []),
      Promise.resolve(
        db
          .select()
          .from(athleteBiometrics)
          .where(eq(athleteBiometrics.athleteId, ownerUserId))
          .limit(1)
      ).catch(() => []),
      Promise.resolve(
        db
          .select()
          .from(athleteMeasurements)
          .where(eq(athleteMeasurements.athleteId, ownerUserId))
          .limit(1)
      ).catch(() => []),
      Promise.resolve(
        db
          .select()
          .from(athleteSocialLinks)
          .where(eq(athleteSocialLinks.athleteId, ownerUserId))
          .limit(1)
      ).catch(() => []),
      Promise.resolve(
        db
          .select()
          .from(matches)
          .where(
            and(
              or(
                inArray(matches.challengerId, candidateIds),
                inArray(matches.opponentId, candidateIds)
              ),
              inArray(matches.status, ["VERIFIED", "COMPLETED"])
            )
          )
      ).catch(() => []),
      Promise.resolve(
        db
          .select()
          .from(tournamentMatches)
          .where(
            and(
              or(
                inArray(tournamentMatches.athleteAId, candidateIds),
                inArray(tournamentMatches.athleteBId, candidateIds)
              ),
              inArray(tournamentMatches.status, ["COMPLETED", "VERIFIED"])
            )
          )
      ).catch(() => []),
      Promise.resolve(
        db
          .select()
          .from(championshipTitles)
          .where(eq(championshipTitles.activeChampionId, profile.id))
      ).catch(() => []),
      Promise.resolve(
        db
          .select({
            id: refereeCertifications.id,
            userId: refereeCertifications.userId,
            issuerType: refereeCertifications.issuerType,
            issuingOrganizationId: refereeCertifications.issuingOrganizationId,
            issuingTeamId: refereeCertifications.issuingTeamId,
            certificationLevel: refereeCertifications.certificationLevel,
            legacyTierLabel: refereeCertifications.legacyTierLabel,
            issuedAt: refereeCertifications.issuedAt,
            expiresAt: refereeCertifications.expiresAt,
            issuingBody: refereeCertifications.issuingBody,
            status: refereeCertifications.status,
            notes: refereeCertifications.notes,
            overrideNote: refereeCertifications.overrideNote,
            revokedReason: refereeCertifications.revokedReason,
            revokedAt: refereeCertifications.revokedAt,
          })
          .from(refereeCertifications)
          .where(eq(refereeCertifications.userId, ownerUserId))
          .orderBy(desc(refereeCertifications.issuedAt))
      ).catch(() => []),
      Promise.resolve(
        db
          .select({
            role: userRoleGrants.role,
            status: userRoleGrants.status,
          })
          .from(userRoleGrants)
          .where(and(eq(userRoleGrants.userId, ownerUserId), eq(userRoleGrants.status, "ACTIVE")))
      ).catch(() => []),
    ]);

    const club = clubRows[0] || null;
    const verification = verificationRows[0] || null;
    const rawBiometrics = biometricsRows[0] || null;
    const measurements = measurementsRows[0] || null;
    const socials = socialsRows[0] || null;

    // Resolve verifier official name if anthropometrics were officially verified
    let verifiedByOfficialName: string | null = null;
    if (rawBiometrics && (rawBiometrics as any).verifiedBy) {
      try {
        const [officialRow] = await db
          .select({ fullName: users.fullName })
          .from(users)
          .where(eq(users.id, (rawBiometrics as any).verifiedBy))
          .limit(1);
        verifiedByOfficialName = officialRow?.fullName ?? null;
      } catch (_) {}
    }

    const biometrics = rawBiometrics
      ? {
          ...rawBiometrics,
          canonicalUnit: (rawBiometrics as any).canonicalUnit || "cm",
          verificationStatus:
            (rawBiometrics as any).verificationStatus ||
            BiometricsVerificationStatus.SELF_REPORTED,
          measurementSource:
            (rawBiometrics as any).measurementSource ||
            BiometricsSource.SELF_REPORTED,
          verifiedBy: (rawBiometrics as any).verifiedBy ?? null,
          verifiedByOfficialName,
          verifiedAt: (rawBiometrics as any).verifiedAt ?? null,
          verifiedEventId: (rawBiometrics as any).verifiedEventId ?? null,
          version: Number((rawBiometrics as any).version ?? 1),
        }
      : null;

    // Load event-scoped official weigh-ins SEPARATELY from self-reported anthropometrics.
    // An official weigh-in confirms event body weight only; it does NOT verify the 6 Tale-of-the-Tape fields.
    let officialWeighInsList: Array<Record<string, any>> = [];
    try {
      const athleteRegs = await db
        .select()
        .from(eventRegistrations)
        .where(inArray(eventRegistrations.athleteId, candidateIds));
      if (athleteRegs.length > 0) {
        const regIds = athleteRegs.map((r: any) => r.id).filter(Boolean);
        const eventIds = Array.from(new Set(athleteRegs.map((r: any) => r.eventId).filter(Boolean)));
        const [weighInRows, eventRows] = await Promise.all([
          db
            .select()
            .from(officialWeighins)
            .where(inArray(officialWeighins.registrationId, regIds)),
          eventIds.length > 0
            ? db.select().from(events).where(inArray(events.id, eventIds))
            : Promise.resolve([]),
        ]);
        const officialUserIds = Array.from(
          new Set(weighInRows.map((w: any) => w.certifiedBy).filter(Boolean))
        );
        const officialUsers =
          officialUserIds.length > 0
            ? await db
                .select({ id: users.id, fullName: users.fullName })
                .from(users)
                .where(inArray(users.id, officialUserIds))
            : [];
        const regById = new Map<string, any>(athleteRegs.map((r: any) => [r.id, r]));
        const eventById = new Map<string, any>((eventRows as any[]).map((e: any) => [e.id, e]));
        const officialById = new Map<string, string>(
          (officialUsers as any[]).map((u: any) => [u.id, u.fullName])
        );

        officialWeighInsList = (weighInRows as any[])
          .map((w) => {
            const reg = regById.get(w.registrationId);
            const ev = reg ? eventById.get(reg.eventId) : null;
            return {
              id: w.id,
              registrationId: w.registrationId,
              eventId: reg?.eventId ?? null,
              eventTitle: ev?.name ?? ev?.title ?? "Official Event",
              eventDate: ev?.startDate ?? null,
              weight: w.weight,
              unit: w.unit || "kg",
              weightClass: reg?.weightClass ?? null,
              division: reg?.division ?? null,
              arm: reg?.arm ?? null,
              attemptNumber: w.attemptNumber,
              status: w.status,
              isLocked: Boolean(w.isLocked),
              certifiedBy: w.certifiedBy,
              officialName: officialById.get(w.certifiedBy) ?? "Authorized Official",
              recordedAt: w.createdAt,
            };
          })
          .sort(
            (a, b) =>
              new Date(b.recordedAt || 0).getTime() - new Date(a.recordedAt || 0).getTime()
          );
      }
    } catch (_) {}

    const certOrgIds = Array.from(
      new Set((certRows as any[]).map((c) => c.issuingOrganizationId).filter(Boolean))
    ) as string[];
    const certTeamIds = Array.from(
      new Set((certRows as any[]).map((c) => c.issuingTeamId).filter(Boolean))
    ) as string[];

    const [certOrgRows, certTeamRows] = await Promise.all([
      certOrgIds.length > 0
        ? Promise.resolve(
            db
              .select({
                id: organizations.id,
                name: organizations.name,
                abbreviation: organizations.abbreviation,
                logoUrl: organizations.logoUrl,
              })
              .from(organizations)
              .where(inArray(organizations.id, certOrgIds))
          ).catch(() => [] as any[])
        : Promise.resolve([] as any[]),
      certTeamIds.length > 0
        ? Promise.resolve(
            db
              .select({
                id: teams.id,
                name: teams.name,
              })
              .from(teams)
              .where(inArray(teams.id, certTeamIds))
          ).catch(() => [] as any[])
        : Promise.resolve([] as any[]),
    ]);

    const certOrgById = new Map<string, any>(
      (certOrgRows as any[]).map((o) => [o.id, o])
    );
    const certTeamById = new Map<string, any>(
      (certTeamRows as any[]).map((t) => [t.id, t])
    );

    let resolveLogoUrlFn: ((raw?: string | null) => Promise<string | null>) | null = null;
    if ((certOrgRows as any[]).some((o) => Boolean(o?.logoUrl))) {
      try {
        const { OrganizationService } = await import("./organization.js");
        resolveLogoUrlFn = OrganizationService.resolveLogoUrl.bind(OrganizationService);
      } catch (_) {}
    }

    const formattedCertifications = await Promise.all(
      (certRows as any[]).map(async (c) => {
        const orgRow = c.issuingOrganizationId
          ? certOrgById.get(c.issuingOrganizationId)
          : null;
        const teamRow = c.issuingTeamId ? certTeamById.get(c.issuingTeamId) : null;
        const issuerMeta = resolveCertIssuerMeta(
          {
            ...c,
            organizationName: orgRow?.name ?? null,
            organizationAbbreviation: orgRow?.abbreviation ?? null,
            teamName: teamRow?.name ?? null,
          },
          orgRow,
          teamRow
        );
        const rawLogoUrl = orgRow?.logoUrl ?? null;
        const hydratedLogoUrl =
          resolveLogoUrlFn && rawLogoUrl
            ? await resolveLogoUrlFn(rawLogoUrl).catch(() => null)
            : null;
        return {
          id: c.id,
          userId: c.userId,
          ...issuerMeta,
          issuingOrganizationId: issuerMeta.issuerOrganizationId,
          issuingOrganizationName: issuerMeta.issuerDisplayName,
          issuingOrganizationAbbreviation: issuerMeta.issuerAbbreviation,
          issuingOrganizationLogoUrl: hydratedLogoUrl,
          organizationLogoUrl: hydratedLogoUrl,
          issuingTeamId: issuerMeta.issuerTeamId,
          issuingTeamName: teamRow?.name ?? null,
          issuingBody: issuerMeta.issuerDisplayName,
          certificationLevel: c.certificationLevel,
          legacyTierLabel: c.legacyTierLabel ?? null,
          issuedAt: c.issuedAt,
          expiresAt: c.expiresAt,
          status: c.status,
          notes: c.notes ?? null,
          overrideNote: c.overrideNote ?? null,
          revokedReason: c.revokedReason ?? null,
          revokedAt: c.revokedAt ?? null,
        };
      })
    );

    const tourneyBracketIds = Array.from(
      new Set((completedTourneyMatches as any[]).map((tm) => tm?.bracketId).filter(Boolean))
    ) as string[];
    const tourneyBracketRows =
      tourneyBracketIds.length > 0
        ? await Promise.resolve(
            db
              .select({ id: brackets.id, arm: brackets.arm })
              .from(brackets)
              .where(inArray(brackets.id, tourneyBracketIds))
          ).catch(() => [] as any[])
        : [];
    const bracketArmById = new Map<string, string>(
      tourneyBracketRows
        .filter((b: any) => b?.id && b?.arm)
        .map((b: any) => [b.id, String(b.arm).toUpperCase()])
    );

    const {
      wins,
      losses,
      rightArmWins,
      rightArmLosses,
      leftArmWins,
      leftArmLosses,
      winRateRight,
      winRateLeft,
      winRate,
    } = computeDeduplicatedCareerRecord({
      candidateIds,
      verifiedMatches: verifiedMatches as any[],
      completedTourneyMatches: completedTourneyMatches as any[],
      bracketArmById,
    });

    const titlesCount = (activeTitles as any[]).length;

    // Compute real leaderboard rank matching RankingsService.getLeaderboard() ordering
    // (isDeleted = false, isSearchable = true, ELO DESC, id ASC).
    // Brand-new 0-match athletes sitting at default 1000/1000 stay unranked (null) until rated.
    let rightArmRank: number | null = null;
    let leftArmRank: number | null = null;
    const profileRightElo = Number((profile as any).rightArmElo ?? 1000);
    const profileLeftElo = Number((profile as any).leftArmElo ?? 1000);
    const hasCompetitiveActivity =
      wins + losses > 0 || profileRightElo !== 1000 || profileLeftElo !== 1000;
    if (
      hasCompetitiveActivity &&
      (profile as any).isDeleted !== true &&
      (profile as any).isSearchable !== false &&
      (profile as any).id
    ) {
      const profileId = String((profile as any).id);
      const [rightAheadRows, leftAheadRows] = await Promise.all([
        Promise.resolve(
          db
            .select({ count: sql<number>`COUNT(*)::int` })
            .from(athleteProfiles)
            .where(
              and(
                eq(athleteProfiles.isDeleted, false),
                eq(athleteProfiles.isSearchable, true),
                or(
                  sql`${athleteProfiles.rightArmElo} > ${profileRightElo}`,
                  and(
                    sql`${athleteProfiles.rightArmElo} = ${profileRightElo}`,
                    sql`${athleteProfiles.id}::text < ${profileId}`
                  )
                )
              )
            )
        ).catch(() => null),
        Promise.resolve(
          db
            .select({ count: sql<number>`COUNT(*)::int` })
            .from(athleteProfiles)
            .where(
              and(
                eq(athleteProfiles.isDeleted, false),
                eq(athleteProfiles.isSearchable, true),
                or(
                  sql`${athleteProfiles.leftArmElo} > ${profileLeftElo}`,
                  and(
                    sql`${athleteProfiles.leftArmElo} = ${profileLeftElo}`,
                    sql`${athleteProfiles.id}::text < ${profileId}`
                  )
                )
              )
            )
        ).catch(() => null),
      ]);
      const rightAhead = Number(rightAheadRows?.[0]?.count);
      const leftAhead = Number(leftAheadRows?.[0]?.count);
      if (Number.isFinite(rightAhead) && rightAhead >= 0) {
        rightArmRank = rightAhead + 1;
      }
      if (Number.isFinite(leftAhead) && leftAhead >= 0) {
        leftArmRank = leftAhead + 1;
      }
    }

    const isOwner = viewerUserId === ownerUserId;
    const isPrivileged = !!(viewerRole && ["SYSTEM_ADMIN", "NATIONAL_DIRECTOR", "PROVINCIAL_DIRECTOR"].includes(viewerRole.toUpperCase()));

    const safeProfile = sanitizeAthleteLocationForViewer(profile, viewerUserId);
    if (!isOwner) {
      delete (safeProfile as any).stripeCustomerId;
    }
    const canonicalQr =
      (userRows[0] as any)?.profileQrCode ||
      (profile as any).profileQrCode ||
      `ARMSPHERE-ATHLETE-QR:${ownerUserId}`;

    const phoneVerificationStatus = normalizePhoneStatus(
      (userRows[0] as any)?.phoneVerificationStatus
    );
    const identityVerificationStatus = normalizeIdentityStatus(verification?.status);
    const officialEventEligible =
      phoneVerificationStatus === PhoneVerificationStatus.VERIFIED &&
      identityVerificationStatus === IdentityVerificationStatus.VERIFIED;

    const activeRoles = Array.from(
      new Set([
        ...((roleGrantRows as any[]).map((g) => String(g.role || "").toUpperCase()).filter(Boolean)),
        ...((userRows[0] as any)?.role ? [String((userRows[0] as any).role).toUpperCase()] : []),
      ])
    );
    const hasActiveRefereeCert = formattedCertifications.some(
      (c) =>
        String(c.status || "").toUpperCase() === "ACTIVE" &&
        (!c.expiresAt || new Date(c.expiresAt) > new Date())
    );
    const isCertifiedReferee =
      hasActiveRefereeCert || activeRoles.includes(UserRole.REFEREE);
    const isRefereeOnlyOfficial =
      isCertifiedReferee &&
      String((userRows[0] as any)?.role || "").toUpperCase() === UserRole.REFEREE &&
      !activeRoles.includes(UserRole.ATHLETE) &&
      !officialEventEligible;

    return {
      ...safeProfile,
      profileQrCode: canonicalQr,
      userRole: (userRows[0] as any)?.role || "ATHLETE",
      verifiedRoles: activeRoles,
      isCertifiedReferee,
      isVerifiedAthlete: officialEventEligible,
      isRefereeOnlyOfficial,
      wins,
      losses,
      rightArmWins,
      rightArmLosses,
      leftArmWins,
      leftArmLosses,
      winRateRight,
      winRateLeft,
      winRate,
      titlesCount,
      rank: rightArmRank,
      rightArmRank,
      leftArmRank,
      club,
      verificationStatus: verification?.status || "UNVERIFIED",
      phoneVerificationStatus,
      identityVerificationStatus,
      officialEventEligible,
      maskedPhoneNumber: (isOwner || isPrivileged) ? maskPhoneE164((userRows[0] as any)?.phoneNumberE164) : null,
      maskedCnic: (isOwner || isPrivileged) ? formatMaskedCnicFromLast4((verification as any)?.cnicLast4) : null,
      resubmissionRequestedFields:
        (isOwner || isPrivileged) && Array.isArray((verification as any)?.resubmissionRequestedFields)
          ? (verification as any).resubmissionRequestedFields
          : [],
      rejectionReason: (isOwner || isPrivileged) ? (verification?.rejectionReason || null) : null,
      biometrics: biometrics || null,
      measurements: measurements || null,
      officialWeighIns: officialWeighInsList,
      latestOfficialWeighIn: officialWeighInsList[0] ?? null,
      socialLinks: socials || null,
      refereeCertifications: formattedCertifications,
    };
  }

  /**
   * Resolve an identifier that may be an auth userId or an athlete profileId to the canonical userId
   */
  static async resolveUserId(athleteIdOrUserId: string): Promise<string> {
    const [profile] = await db
      .select({ userId: athleteProfiles.userId })
      .from(athleteProfiles)
      .where(
        and(
          or(eq(athleteProfiles.id, athleteIdOrUserId), eq(athleteProfiles.userId, athleteIdOrUserId)),
          eq(athleteProfiles.isDeleted, false)
        )
      )
      .limit(1);
    return profile?.userId ?? athleteIdOrUserId;
  }

  /**
   * Update profile with historical audit trail and conflict resolution support
   */
  static async updateProfile(
    userId: string,
    targetUserId: string,
    input: UpdateProfileInput,
    role: string,
    ipAddress?: string,
    userAgent?: string
  ) {
    // :id may be an auth user id (legacy/self flows) or an athlete profile id
    // (search / leaderboard / social rows carry profile ids). Resolve to the
    // owner's auth user id first so owner edits via profileId succeed.
    const resolvedUserId = await this.resolveUserId(targetUserId);

    // 1. Ownership & Role check: Only profile owner or an Admin/Director can update it
    if (userId !== resolvedUserId && !["system_admin", "national_director", "provincial_director"].includes(role.toLowerCase())) {
      throw new ForbiddenError("You are not authorized to update this profile");
    }

    // 2. Retrieve existing profile
    const [existingProfile] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.userId, resolvedUserId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!existingProfile) {
      throw new NotFoundError("Athlete profile not found");
    }

    // For PROVINCIAL_DIRECTOR updating another user's profile, enforce provincial jurisdiction
    if (userId !== resolvedUserId && role.toLowerCase() === "provincial_director") {
      const [actor] = await db.select().from(users).where(eq(users.id, userId)).limit(1);
      const actorProvince = (actor as any)?.province || (actor as any)?.regionalCoverage;
      if (!actorProvince || existingProfile.province.trim().toUpperCase() !== actorProvince.trim().toUpperCase()) {
        throw new ForbiddenError("You can only update athlete profiles within your provincial jurisdiction.");
      }
    }

    // 3. Compile update data
    const updatePayload: any = {};
    if (input.displayName !== undefined) updatePayload.displayName = input.displayName;
    if (input.biography !== undefined) updatePayload.biography = input.biography;
    if (input.province !== undefined) updatePayload.province = input.province;
    if (input.city !== undefined) updatePayload.city = input.city;
    if (input.clubId !== undefined) updatePayload.clubId = input.clubId;
    if (input.handedness !== undefined) updatePayload.handedness = input.handedness;
    if (input.dominantArm !== undefined) updatePayload.dominantArm = input.dominantArm;
    if (input.dateOfBirth !== undefined) updatePayload.dateOfBirth = new Date(input.dateOfBirth);
    if (input.gender !== undefined) updatePayload.gender = input.gender;
    if (input.weightClass !== undefined) updatePayload.weightClass = input.weightClass;
    if (input.height !== undefined) updatePayload.height = input.height;
    if (input.weight !== undefined) updatePayload.weight = input.weight;
    if (input.reach !== undefined) updatePayload.reach = input.reach;
    if (input.profilePhoto !== undefined) {
      const trimmedPhoto = input.profilePhoto.trim();
      updatePayload.profilePhoto = trimmedPhoto.length > 0 ? trimmedPhoto : null;
    }
    if (input.profileVisibility !== undefined) updatePayload.profileVisibility = input.profileVisibility;
    if (input.isSearchable !== undefined) updatePayload.isSearchable = input.isSearchable;
    if (input.latitude !== undefined) updatePayload.latitude = input.latitude;
    if (input.longitude !== undefined) updatePayload.longitude = input.longitude;
    if (input.locationVisibility !== undefined) {
      updatePayload.locationVisibility = normalizeLocationVisibility(input.locationVisibility);
    }
    if (!existingProfile.locationFuzzSeed) {
      updatePayload.locationFuzzSeed = generateLocationFuzzSeed(resolvedUserId);
    }

    updatePayload.updatedAt = new Date();

    // 4. Update the database record
    const [updatedProfile] = await db
      .update(athleteProfiles)
      .set(updatePayload)
      .where(eq(athleteProfiles.userId, resolvedUserId))
      .returning();

    // Update measurements as well if profile physicals are modified
    if (input.height !== undefined || input.weight !== undefined || input.reach !== undefined) {
      const [existingMeasurement] = await db
        .select()
        .from(athleteMeasurements)
        .where(eq(athleteMeasurements.athleteId, resolvedUserId))
        .limit(1);

      if (existingMeasurement) {
        await db
          .update(athleteMeasurements)
          .set({
            height: input.height !== undefined ? input.height : existingMeasurement.height,
            weight: input.weight !== undefined ? input.weight : existingMeasurement.weight,
            reach: input.reach !== undefined ? input.reach : existingMeasurement.reach,
            updatedAt: new Date(),
          })
          .where(eq(athleteMeasurements.athleteId, resolvedUserId));
      }
    }

    // 5. Track History
    await db.insert(athleteProfileHistory).values({
      athleteId: resolvedUserId,
      changedBy: userId,
      oldData: existingProfile,
      newData: updatedProfile,
    });

    // 6. Audit Logging
    await db.insert(auditLogs).values({
      userId,
      action: "ATHLETE_PROFILE_UPDATE",
      details: { profileId: updatedProfile.id, updatedFields: Object.keys(updatePayload) },
      ipAddress,
      userAgent,
    });

    return sanitizeAthleteLocationForViewer(updatedProfile, userId);
  }

  /**
   * Update profile visibility and searchability preferences
   */
  static async updateVisibility(
    userId: string,
    input: { profileVisibility?: string; isSearchable?: boolean; locationVisibility?: string },
    ipAddress?: string,
    userAgent?: string
  ) {
    const [existingProfile] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.userId, userId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!existingProfile) {
      throw new NotFoundError("Athlete profile not found");
    }

    const updatePayload: any = {};
    if (input.profileVisibility !== undefined) {
      updatePayload.profileVisibility = input.profileVisibility;
    }
    if (input.isSearchable !== undefined) {
      updatePayload.isSearchable = input.isSearchable;
    }
    if (input.locationVisibility !== undefined) {
      updatePayload.locationVisibility = normalizeLocationVisibility(input.locationVisibility);
    }
    if (!existingProfile.locationFuzzSeed) {
      updatePayload.locationFuzzSeed = generateLocationFuzzSeed(userId);
    }

    updatePayload.updatedAt = new Date();

    const [updatedProfile] = await db
      .update(athleteProfiles)
      .set(updatePayload)
      .where(eq(athleteProfiles.userId, userId))
      .returning();

    // Track History
    await db.insert(athleteProfileHistory).values({
      athleteId: userId,
      changedBy: userId,
      oldData: existingProfile,
      newData: updatedProfile,
    });

    // Audit Logging
    await db.insert(auditLogs).values({
      userId,
      action: "ATHLETE_PROFILE_VISIBILITY_UPDATE",
      details: {
        profileId: existingProfile.id,
        profileVisibility: input.profileVisibility,
        isSearchable: input.isSearchable,
        locationVisibility: updatePayload.locationVisibility,
      },
      ipAddress,
      userAgent,
    });

    return sanitizeAthleteLocationForViewer(updatedProfile, userId);
  }

  /**
   * Advanced High-Performance search over athletes
   */
  static async searchAthletes(filters: {
    displayName?: string;
    province?: string;
    clubId?: string;
    weightClass?: string;
    gender?: string;
    verificationStatus?: string;
    limit?: number;
    offset?: number;
    viewerUserId?: string;
  }) {
    const limit = filters.limit || 50;
    const offset = filters.offset || 0;

    // Join with verification table to allow status filtering
    let queryConditions: SQL[] = [eq(athleteProfiles.isDeleted, false)];

    if (filters.viewerUserId) {
      queryConditions.push(
        or(
          eq(athleteProfiles.isSearchable, true),
          eq(athleteProfiles.userId, filters.viewerUserId)
        ) as SQL
      );
    } else {
      queryConditions.push(eq(athleteProfiles.isSearchable, true));
    }

    if (filters.viewerUserId) {
      const [viewerProfile] = await db
        .select({ id: athleteProfiles.id })
        .from(athleteProfiles)
        .where(eq(athleteProfiles.userId, filters.viewerUserId))
        .limit(1);

      if (viewerProfile) {
        const blockedRelations = await db
          .select({
            blockedId: blockedUsers.blockedId,
            blockerId: blockedUsers.blockerId
          })
          .from(blockedUsers)
          .where(
            or(
              eq(blockedUsers.blockerId, viewerProfile.id),
              eq(blockedUsers.blockedId, viewerProfile.id)
            )
          );

        const excludedIds = blockedRelations.map(r => 
          r.blockerId === viewerProfile.id ? r.blockedId : r.blockerId
        );

        if (excludedIds.length > 0) {
          queryConditions.push(notInArray(athleteProfiles.id, excludedIds));
        }
      }
    }

    if (filters.displayName) {
      queryConditions.push(ilike(athleteProfiles.displayName, `%${filters.displayName.trim()}%`));
    }
    if (filters.province) {
      queryConditions.push(eq(athleteProfiles.province, filters.province));
    }
    if (filters.clubId) {
      queryConditions.push(eq(athleteProfiles.clubId, filters.clubId));
    }
    if (filters.weightClass) {
      const targetWc = filters.weightClass.trim();
      const targetLower = targetWc.toLowerCase();
      // Match athletes stored directly under the class OR stored as OPEN whose
      // recorded body weight falls inside that bracket so new athletes appear cleanly.
      const weightRangeSql =
        targetLower === "65kg"
          ? sql`(${athleteProfiles.weight} IS NOT NULL AND ${athleteProfiles.weight} > 0 AND ${athleteProfiles.weight} <= 65)`
          : targetLower === "75kg"
            ? sql`(${athleteProfiles.weight} > 65 AND ${athleteProfiles.weight} <= 75)`
            : targetLower === "85kg"
              ? sql`(${athleteProfiles.weight} > 75 AND ${athleteProfiles.weight} <= 85)`
              : targetLower === "95kg"
                ? sql`(${athleteProfiles.weight} > 85 AND ${athleteProfiles.weight} <= 95)`
                : targetLower === "105kg"
                  ? sql`(${athleteProfiles.weight} > 95 AND ${athleteProfiles.weight} <= 105)`
                  : targetLower === "105kg+"
                    ? sql`(${athleteProfiles.weight} > 105)`
                    : null;
      if (weightRangeSql) {
        queryConditions.push(
          or(
            eq(athleteProfiles.weightClass, targetWc),
            and(eq(athleteProfiles.weightClass, "OPEN"), weightRangeSql)
          )!
        );
      } else {
        queryConditions.push(eq(athleteProfiles.weightClass, targetWc));
      }
    }
    if (filters.gender) {
      queryConditions.push(eq(athleteProfiles.gender, filters.gender));
    }
    if (filters.verificationStatus) {
      queryConditions.push(eq(athleteVerifications.status, filters.verificationStatus));
    }

    // Build the query
    const results = await db
      .select({
        id: athleteProfiles.id,
        userId: athleteProfiles.userId,
        displayName: athleteProfiles.displayName,
        province: athleteProfiles.province,
        city: athleteProfiles.city,
        clubId: athleteProfiles.clubId,
        handedness: athleteProfiles.handedness,
        dominantArm: athleteProfiles.dominantArm,
        gender: athleteProfiles.gender,
        weightClass: athleteProfiles.weightClass,
        profilePhoto: athleteProfiles.profilePhoto,
        leftArmElo: athleteProfiles.leftArmElo,
        rightArmElo: athleteProfiles.rightArmElo,
        latitude: athleteProfiles.latitude,
        longitude: athleteProfiles.longitude,
        locationVisibility: athleteProfiles.locationVisibility,
        locationFuzzSeed: athleteProfiles.locationFuzzSeed,
        verificationStatus: athleteVerifications.status,
        phoneVerificationStatus: users.phoneVerificationStatus,
        userRole: users.role,
        profileQrCode: sql<string>`COALESCE(${users.profileQrCode}, ${athleteProfiles.profileQrCode}, 'ARMSPHERE-ATHLETE-QR:' || ${athleteProfiles.userId}::text)`,
      })
      .from(athleteProfiles)
      .leftJoin(users, eq(athleteProfiles.userId, users.id))
      .leftJoin(
        athleteVerifications,
        eq(athleteProfiles.userId, athleteVerifications.athleteId)
      )
      .where(and(...queryConditions))
      .limit(limit)
      .offset(offset)
      .orderBy(desc(athleteProfiles.createdAt));

    const searchUserIds = Array.from(
      new Set(results.map((r) => r.userId).filter(Boolean))
    );
    const activeRefUserIds = new Set<string>();
    const rolesByUserId = new Map<string, Set<string>>();

    if (searchUserIds.length > 0) {
      const [certRows, grantRows] = await Promise.all([
        Promise.resolve(
          db
            .select({
              userId: refereeCertifications.userId,
              status: refereeCertifications.status,
              expiresAt: refereeCertifications.expiresAt,
            })
            .from(refereeCertifications)
            .where(inArray(refereeCertifications.userId, searchUserIds))
        ).catch(() => [] as any[]),
        Promise.resolve(
          db
            .select({
              userId: userRoleGrants.userId,
              role: userRoleGrants.role,
              status: userRoleGrants.status,
            })
            .from(userRoleGrants)
            .where(inArray(userRoleGrants.userId, searchUserIds))
        ).catch(() => [] as any[]),
      ]);

      const now = new Date();
      for (const c of certRows as any[]) {
        if (
          c?.userId &&
          String(c.status || "").toUpperCase() === "ACTIVE" &&
          (!c.expiresAt || new Date(c.expiresAt) > now)
        ) {
          activeRefUserIds.add(c.userId);
        }
      }
      for (const g of grantRows as any[]) {
        if (g?.userId && String(g.status || "").toUpperCase() === "ACTIVE" && g.role) {
          const set = rolesByUserId.get(g.userId) ?? new Set<string>();
          set.add(String(g.role).toUpperCase());
          rolesByUserId.set(g.userId, set);
        }
      }
    }

    return results.map((r) => {
      const uid = r.userId;
      const phoneVerified =
        normalizePhoneStatus((r as any).phoneVerificationStatus) === PhoneVerificationStatus.VERIFIED;
      const idVerified =
        normalizeIdentityStatus((r as any).verificationStatus) === IdentityVerificationStatus.VERIFIED;
      const officialEventEligible = phoneVerified && idVerified;
      const userRoles = rolesByUserId.get(uid) ?? new Set<string>();
      const baseRole = String((r as any).userRole || "ATHLETE").toUpperCase();
      const isCertifiedReferee =
        activeRefUserIds.has(uid) ||
        userRoles.has(UserRole.REFEREE) ||
        baseRole === UserRole.REFEREE;
      const isRefereeOnlyOfficial =
        isCertifiedReferee &&
        baseRole === UserRole.REFEREE &&
        !userRoles.has(UserRole.ATHLETE) &&
        !officialEventEligible;
      return sanitizeAthleteLocationForViewer(
        {
          ...r,
          phoneVerificationStatus: normalizePhoneStatus((r as any).phoneVerificationStatus),
          identityVerificationStatus: normalizeIdentityStatus((r as any).verificationStatus),
          officialEventEligible,
          isVerified: officialEventEligible,
          isCertifiedReferee,
          isRefereeOnlyOfficial,
        },
        filters.viewerUserId
      );
    });
  }

  /**
   * Submit documents for manual federation review
   */
  static async submitForVerification(userId: string, documentType: string, fileKey: string, bucketName: string, sha256Hash: string) {
    // Save document details
    const [doc] = await db
      .insert(athleteDocuments)
      .values({
        athleteId: userId,
        documentType,
        fileKey,
        bucketName,
        sha256Hash,
      })
      .returning();

    // Transition verification status to PENDING
    await this.ensureVerificationRecord(userId);
    await db
      .update(athleteVerifications)
      .set({
        status: "PENDING",
        rejectionReason: null,
        updatedAt: new Date(),
      })
      .where(eq(athleteVerifications.athleteId, userId));

    // Audit logs entry
    await db.insert(auditLogs).values({
      userId,
      action: "ATHLETE_VERIFICATION_SUBMIT",
      details: { documentId: doc.id, documentType, fileKey },
    });

    return { success: true, status: "PENDING", documentId: doc.id };
  }

  /**
   * Federation manual review of athlete verification documents
   */
  static async reviewVerification(
    reviewerId: string,
    athleteId: string,
    status: "VERIFIED" | "REJECTED" | "SUSPENDED",
    rejectionReason?: string,
    ipAddress?: string,
    userAgent?: string
  ) {
    // 1. Verify reviewer exists
    const [reviewer] = await db.select().from(users).where(eq(users.id, reviewerId)).limit(1);
    if (!reviewer) {
      throw new NotFoundError("Reviewer user not found");
    }

    // 2. Resolve athlete profile by either userId or profileId
    let [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.userId, athleteId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!profile) {
      [profile] = await db
        .select()
        .from(athleteProfiles)
        .where(and(eq(athleteProfiles.id, athleteId), eq(athleteProfiles.isDeleted, false)))
        .limit(1);
    }

    if (!profile) {
      throw new NotFoundError("Athlete profile not found");
    }

    // 3. For PROVINCIAL_DIRECTOR, enforce provincial jurisdiction
    if (reviewer.role === UserRole.PROVINCIAL_DIRECTOR) {
      const reviewerProvince = (reviewer as any).province || (reviewer as any).regionalCoverage;
      if (!reviewerProvince || profile.province.trim().toUpperCase() !== reviewerProvince.trim().toUpperCase()) {
        throw new ForbiddenError("You can only review profiles within your provincial jurisdiction.");
      }
    }

    const targetUserId = profile.userId;

    // 4. Ensure verification record exists
    await this.ensureVerificationRecord(targetUserId);

    // 5. Update status
    const [updatedVerification] = await db
      .update(athleteVerifications)
      .set({
        status,
        reviewerId,
        rejectionReason: status === "REJECTED" ? rejectionReason || "Incomplete documentation" : null,
        updatedAt: new Date(),
      })
      .where(eq(athleteVerifications.athleteId, targetUserId))
      .returning();

    // 6. Audit trail
    await db.insert(auditLogs).values({
      userId: reviewerId,
      action: `ATHLETE_VERIFICATION_${status}`,
      details: { athleteId: targetUserId, profileId: profile.id, reviewerId, rejectionReason },
      ipAddress,
      userAgent,
    });

    return updatedVerification;
  }

  /**
   * Self-reported physical biometrics update with canonical cm bounds,
   * null-value preservation, idempotency deduplication, optimistic version conflict
   * protection, and full per-field measurement history & audit logging.
   *
   * Ordinary athletes can NEVER grant themselves OFFICIALLY_VERIFIED status.
   */
  static async updateBiometrics(
    userId: string,
    rawInput: Record<string, unknown>,
    options?: {
      idempotencyKey?: string;
      expectedVersion?: number;
      clientUpdatedAt?: string;
      ipAddress?: string;
      userAgent?: string;
    }
  ) {
    // Hard security boundary: athletes cannot set official verification fields via self-edit
    if (
      rawInput.verificationStatus !== undefined ||
      rawInput.verifiedBy !== undefined ||
      rawInput.verifiedAt !== undefined ||
      rawInput.measurementSource !== undefined ||
      rawInput.isOfficiallyVerified !== undefined ||
      rawInput.isWeighInVerified !== undefined
    ) {
      throw new ForbiddenError(
        "Athletes cannot set official measurement verification status. Only an authorized ArmSphere official may verify physical measurements.",
        { code: "OFFICIAL_VERIFICATION_FORBIDDEN" }
      );
    }

    // Reject legacy unsupported weight field on physical-biometrics endpoint
    if (rawInput.weight !== undefined || rawInput.weightKg !== undefined) {
      throw new BadRequestError(
        "Body weight is not stored on the physical-biometrics endpoint. Use profile updates for self-reported weight or official event weigh-ins.",
        { code: "UNSUPPORTED_BIOMETRICS_FIELD" }
      );
    }

    const sanitized = validateCanonicalBiometricPayload(rawInput);
    const idempotencyKey =
      (options?.idempotencyKey || (typeof rawInput.idempotencyKey === "string" ? rawInput.idempotencyKey : undefined))?.trim() ||
      undefined;
    const expectedVersion =
      typeof options?.expectedVersion === "number"
        ? options.expectedVersion
        : typeof rawInput.expectedVersion === "number"
          ? rawInput.expectedVersion
          : undefined;
    const clientUpdatedAtRaw =
      options?.clientUpdatedAt ||
      (typeof rawInput.clientUpdatedAt === "string" ? rawInput.clientUpdatedAt : undefined);

    const [existing] = await db
      .select()
      .from(athleteBiometrics)
      .where(eq(athleteBiometrics.athleteId, userId))
      .limit(1);

    // 1. Idempotency check (prevents duplicate offline sync writes and duplicate history rows)
    if (idempotencyKey && existing && (existing as any).lastIdempotencyKey === idempotencyKey) {
      return {
        ...existing,
        canonicalUnit: (existing as any).canonicalUnit || "cm",
        verificationStatus:
          (existing as any).verificationStatus || BiometricsVerificationStatus.SELF_REPORTED,
        measurementSource:
          (existing as any).measurementSource || BiometricsSource.SELF_REPORTED,
        version: Number((existing as any).version ?? 1),
        deduplicated: true,
        idempotentReplay: true,
      };
    }
    if (idempotencyKey) {
      const priorIdem = await db
        .select()
        .from(athleteBiometricHistory)
        .where(
          and(
            eq(athleteBiometricHistory.athleteId, userId),
            eq(athleteBiometricHistory.idempotencyKey, idempotencyKey)
          )
        )
        .limit(1);
      if (priorIdem.length > 0 && existing) {
        return {
          ...existing,
          canonicalUnit: (existing as any).canonicalUnit || "cm",
          verificationStatus:
            (existing as any).verificationStatus || BiometricsVerificationStatus.SELF_REPORTED,
          measurementSource:
            (existing as any).measurementSource || BiometricsSource.SELF_REPORTED,
          version: Number((existing as any).version ?? 1),
          deduplicated: true,
          idempotentReplay: true,
        };
      }
    }

    // 2. Optimistic concurrency conflict check (prevents stale offline sync from overwriting newer server data)
    if (existing) {
      const currentVersion = Number((existing as any).version ?? 1);
      if (expectedVersion !== undefined && expectedVersion !== currentVersion) {
        throw new ConflictError(
          "Your physical measurements were updated elsewhere since your offline edit. Review the latest server values before saving.",
          {
            code: "BIOMETRICS_VERSION_CONFLICT",
            details: {
              serverBiometrics: {
                ...existing,
                version: currentVersion,
                canonicalUnit: (existing as any).canonicalUnit || "cm",
                verificationStatus:
                  (existing as any).verificationStatus || BiometricsVerificationStatus.SELF_REPORTED,
              },
              serverVersion: currentVersion,
              expectedVersion,
              serverUpdatedAt: existing.updatedAt,
            },
          }
        );
      }

      if (expectedVersion === undefined && clientUpdatedAtRaw && existing.updatedAt) {
        const clientDt = new Date(clientUpdatedAtRaw);
        const serverDt = new Date(existing.updatedAt);
        if (!Number.isNaN(clientDt.getTime()) && serverDt.getTime() - clientDt.getTime() > 1000) {
          throw new ConflictError(
            "Your physical measurements were updated on the server after this offline edit was created.",
            {
              code: "BIOMETRICS_VERSION_CONFLICT",
              details: {
                serverBiometrics: {
                  ...existing,
                  version: currentVersion,
                  canonicalUnit: (existing as any).canonicalUnit || "cm",
                  verificationStatus:
                    (existing as any).verificationStatus || BiometricsVerificationStatus.SELF_REPORTED,
                },
                serverVersion: currentVersion,
                serverUpdatedAt: existing.updatedAt,
              },
            }
          );
        }
      }
    }

    const now = new Date();
    const changedFields: Array<{
      fieldName: PhysicalBiometricField;
      previousValue: number | null;
      newValue: number | null;
    }> = [];

    for (const field of PHYSICAL_BIOMETRIC_FIELDS) {
      if (!Object.prototype.hasOwnProperty.call(sanitized, field)) continue;
      const prevVal =
        existing && typeof (existing as any)[field] === "number"
          ? roundTo2((existing as any)[field])
          : null;
      const nextVal = sanitized[field] ?? null;
      if (prevVal !== nextVal) {
        changedFields.push({
          fieldName: field,
          previousValue: prevVal,
          newValue: nextVal,
        });
      }
    }

    let saved: any;
    if (!existing) {
      const [inserted] = await db
        .insert(athleteBiometrics)
        .values({
          athleteId: userId,
          forearmCircumference: sanitized.forearmCircumference ?? null,
          bicepCircumference: sanitized.bicepCircumference ?? null,
          handLength: sanitized.handLength ?? null,
          handWidth: sanitized.handWidth ?? null,
          palmLength: sanitized.palmLength ?? null,
          armSpan: sanitized.armSpan ?? null,
          canonicalUnit: "cm",
          verificationStatus: BiometricsVerificationStatus.SELF_REPORTED,
          measurementSource: BiometricsSource.SELF_REPORTED,
          verifiedBy: null,
          verifiedAt: null,
          verifiedEventId: null,
          version: 1,
          lastIdempotencyKey: idempotencyKey ?? null,
          createdAt: now,
          updatedAt: now,
        })
        .returning();
      saved = inserted;
    } else {
      const nextVersion = Number((existing as any).version ?? 1) + (changedFields.length > 0 ? 1 : 0);
      const updateValues: Record<string, any> = {
        ...sanitized,
        canonicalUnit: "cm",
        lastIdempotencyKey: idempotencyKey ?? (existing as any).lastIdempotencyKey ?? null,
        version: nextVersion,
        updatedAt: now,
      };
      // Any self-reported modification resets trust status to SELF_REPORTED
      if (changedFields.length > 0) {
        updateValues.verificationStatus = BiometricsVerificationStatus.SELF_REPORTED;
        updateValues.measurementSource = BiometricsSource.SELF_REPORTED;
        updateValues.verifiedBy = null;
        updateValues.verifiedAt = null;
        updateValues.verifiedEventId = null;
      }
      const [updated] = await db
        .update(athleteBiometrics)
        .set(updateValues)
        .where(eq(athleteBiometrics.athleteId, userId))
        .returning();
      saved = updated;
    }

    // 3. Record per-field measurement history & audit log
    if (changedFields.length > 0) {
      for (const ch of changedFields) {
        await db.insert(athleteBiometricHistory).values({
          athleteId: userId,
          fieldName: ch.fieldName,
          previousValue: ch.previousValue,
          newValue: ch.newValue,
          canonicalUnit: "cm",
          source: BiometricsSource.SELF_REPORTED,
          verificationStatus: BiometricsVerificationStatus.SELF_REPORTED,
          updatedBy: userId,
          verifiedByOfficialId: null,
          eventId: null,
          idempotencyKey: idempotencyKey ?? null,
          createdAt: now,
        });
      }

      await db.insert(auditLogs).values({
        userId,
        action: "ATHLETE_BIOMETRICS_UPDATED",
        details: {
          athleteId: userId,
          source: BiometricsSource.SELF_REPORTED,
          verificationStatus: BiometricsVerificationStatus.SELF_REPORTED,
          canonicalUnit: "cm",
          version: Number((saved as any)?.version ?? 1),
          changes: changedFields,
        },
        ipAddress: options?.ipAddress,
        userAgent: options?.userAgent,
      });

      try {
        await auditLedgerService.logEvent({
          actorId: userId,
          entityType: "ATHLETE_BIOMETRICS",
          entityId: userId,
          action: "ATHLETE_BIOMETRICS_UPDATED",
          payload: {
            source: BiometricsSource.SELF_REPORTED,
            verificationStatus: BiometricsVerificationStatus.SELF_REPORTED,
            changedFields: changedFields.map((c) => c.fieldName),
            version: Number((saved as any)?.version ?? 1),
          },
        });
      } catch (err) {
        logger.warn({ err }, "Immutable audit ledger write skipped for biometrics update");
      }
    }

    return {
      ...saved,
      canonicalUnit: (saved as any)?.canonicalUnit || "cm",
      verificationStatus:
        (saved as any)?.verificationStatus || BiometricsVerificationStatus.SELF_REPORTED,
      measurementSource:
        (saved as any)?.measurementSource || BiometricsSource.SELF_REPORTED,
      version: Number((saved as any)?.version ?? 1),
      changedFields: changedFields.map((c) => c.fieldName),
    };
  }

  /**
   * Authorized ArmSphere official verification of physical anthropometric measurements.
   * Distinct from event weigh-in (which verifies body weight for a specific event only).
   */
  static async verifyBiometricsByOfficial(
    officialUserId: string,
    officialRole: string,
    targetAthleteIdOrUserId: string,
    rawInput: Record<string, unknown> & { eventId?: string | null },
    options?: { ipAddress?: string; userAgent?: string }
  ) {
    const normalizedRole = (officialRole || "").trim().toUpperCase();
    if (!OFFICIAL_BIOMETRICS_ROLES.has(normalizedRole)) {
      throw new ForbiddenError(
        "Only authorized ArmSphere referees, tournament operators, or federation administrators may officially verify physical measurements.",
        { code: "OFFICIAL_VERIFICATION_FORBIDDEN" }
      );
    }

    const targetUserId = await this.resolveUserId(targetAthleteIdOrUserId);
    if (targetUserId === officialUserId && normalizedRole !== UserRole.SYSTEM_ADMIN) {
      throw new ForbiddenError(
        "Officials cannot self-verify their own physical measurements.",
        { code: "SELF_VERIFICATION_FORBIDDEN" }
      );
    }

    const [targetProfile] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.userId, targetUserId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);
    if (!targetProfile) {
      throw new NotFoundError("Athlete profile not found.");
    }

    const sanitized = validateCanonicalBiometricPayload(rawInput);
    const [existing] = await db
      .select()
      .from(athleteBiometrics)
      .where(eq(athleteBiometrics.athleteId, targetUserId))
      .limit(1);

    // Ensure at least one of the 6 measurements has a non-null verified value
    const mergedValues: Record<PhysicalBiometricField, number | null> = {
      forearmCircumference: Object.prototype.hasOwnProperty.call(sanitized, "forearmCircumference")
        ? sanitized.forearmCircumference ?? null
        : existing?.forearmCircumference ?? null,
      bicepCircumference: Object.prototype.hasOwnProperty.call(sanitized, "bicepCircumference")
        ? sanitized.bicepCircumference ?? null
        : existing?.bicepCircumference ?? null,
      handLength: Object.prototype.hasOwnProperty.call(sanitized, "handLength")
        ? sanitized.handLength ?? null
        : existing?.handLength ?? null,
      handWidth: Object.prototype.hasOwnProperty.call(sanitized, "handWidth")
        ? sanitized.handWidth ?? null
        : existing?.handWidth ?? null,
      palmLength: Object.prototype.hasOwnProperty.call(sanitized, "palmLength")
        ? sanitized.palmLength ?? null
        : existing?.palmLength ?? null,
      armSpan: Object.prototype.hasOwnProperty.call(sanitized, "armSpan")
        ? sanitized.armSpan ?? null
        : existing?.armSpan ?? null,
    };

    const verifiedFields = PHYSICAL_BIOMETRIC_FIELDS.filter((f) => mergedValues[f] !== null);
    if (verifiedFields.length === 0) {
      throw new BadRequestError(
        "At least one physical measurement must be provided to complete official verification.",
        { code: "NO_MEASUREMENTS_TO_VERIFY" }
      );
    }

    const now = new Date();
    const eventId =
      typeof rawInput.eventId === "string" && rawInput.eventId.trim().length > 0
        ? rawInput.eventId.trim()
        : null;

    let saved: any;
    if (!existing) {
      const [inserted] = await db
        .insert(athleteBiometrics)
        .values({
          athleteId: targetUserId,
          ...mergedValues,
          canonicalUnit: "cm",
          verificationStatus: BiometricsVerificationStatus.OFFICIALLY_VERIFIED,
          measurementSource: BiometricsSource.OFFICIAL_MEASUREMENT,
          verifiedBy: officialUserId,
          verifiedAt: now,
          verifiedEventId: eventId,
          version: 1,
          createdAt: now,
          updatedAt: now,
        })
        .returning();
      saved = inserted;
    } else {
      const nextVersion = Number((existing as any).version ?? 1) + 1;
      const [updated] = await db
        .update(athleteBiometrics)
        .set({
          ...mergedValues,
          canonicalUnit: "cm",
          verificationStatus: BiometricsVerificationStatus.OFFICIALLY_VERIFIED,
          measurementSource: BiometricsSource.OFFICIAL_MEASUREMENT,
          verifiedBy: officialUserId,
          verifiedAt: now,
          verifiedEventId: eventId,
          version: nextVersion,
          updatedAt: now,
        })
        .where(eq(athleteBiometrics.athleteId, targetUserId))
        .returning();
      saved = updated;
    }

    // Record history entry for every verified field (including confirming previously self-reported values)
    const historyEntries: Array<{
      fieldName: PhysicalBiometricField;
      previousValue: number | null;
      newValue: number | null;
    }> = [];
    for (const field of PHYSICAL_BIOMETRIC_FIELDS) {
      const prevVal =
        existing && typeof (existing as any)[field] === "number"
          ? roundTo2((existing as any)[field])
          : null;
      const nextVal = mergedValues[field];
      const explicitlyProvided = Object.prototype.hasOwnProperty.call(sanitized, field);
      if (explicitlyProvided || prevVal !== nextVal || nextVal !== null) {
        historyEntries.push({ fieldName: field, previousValue: prevVal, newValue: nextVal });
        await db.insert(athleteBiometricHistory).values({
          athleteId: targetUserId,
          fieldName: field,
          previousValue: prevVal,
          newValue: nextVal,
          canonicalUnit: "cm",
          source: BiometricsSource.OFFICIAL_MEASUREMENT,
          verificationStatus: BiometricsVerificationStatus.OFFICIALLY_VERIFIED,
          updatedBy: officialUserId,
          verifiedByOfficialId: officialUserId,
          eventId,
          createdAt: now,
        });
      }
    }

    await db.insert(auditLogs).values({
      userId: officialUserId,
      action: "ATHLETE_BIOMETRICS_OFFICIALLY_VERIFIED",
      details: {
        athleteId: targetUserId,
        officialId: officialUserId,
        officialRole: normalizedRole,
        eventId,
        source: BiometricsSource.OFFICIAL_MEASUREMENT,
        verificationStatus: BiometricsVerificationStatus.OFFICIALLY_VERIFIED,
        verifiedFields: historyEntries,
      },
      ipAddress: options?.ipAddress,
      userAgent: options?.userAgent,
    });

    try {
      await auditLedgerService.logEvent({
        actorId: officialUserId,
        entityType: "ATHLETE_BIOMETRICS",
        entityId: targetUserId,
        action: "ATHLETE_BIOMETRICS_OFFICIALLY_VERIFIED",
        payload: {
          officialId: officialUserId,
          officialRole: normalizedRole,
          eventId,
          verifiedFields: verifiedFields,
          version: Number((saved as any)?.version ?? 1),
        },
      });
    } catch (err) {
      logger.warn({ err }, "Immutable audit ledger write skipped for official biometrics verification");
    }

    const [officialRow] = await db
      .select({ fullName: users.fullName })
      .from(users)
      .where(eq(users.id, officialUserId))
      .limit(1);

    return {
      ...saved,
      canonicalUnit: "cm",
      verificationStatus: BiometricsVerificationStatus.OFFICIALLY_VERIFIED,
      measurementSource: BiometricsSource.OFFICIAL_MEASUREMENT,
      verifiedBy: officialUserId,
      verifiedByOfficialName: officialRow?.fullName ?? null,
      verifiedAt: now,
      verifiedEventId: eventId,
      version: Number((saved as any)?.version ?? 1),
    };
  }

  /**
   * Retrieve physical measurement history for an athlete, respecting profile visibility.
   */
  static async getBiometricsHistory(
    targetAthleteIdOrUserId: string,
    viewerUserId: string,
    viewerRole?: string
  ) {
    const resolvedUserId = await this.resolveUserId(targetAthleteIdOrUserId);
    // Enforce visibility (throws 403 if GYM_ONLY and viewer is not in same club, 404 if not found)
    await this.getProfileByUserId(resolvedUserId, viewerUserId, viewerRole);

    const rows = await db
      .select()
      .from(athleteBiometricHistory)
      .where(eq(athleteBiometricHistory.athleteId, resolvedUserId));

    const actorIds = Array.from(
      new Set(
        rows
          .flatMap((r: any) => [r.updatedBy, r.verifiedByOfficialId])
          .filter((id): id is string => typeof id === "string" && id.length > 0)
      )
    );
    const actorUsers =
      actorIds.length > 0
        ? await db
            .select({ id: users.id, fullName: users.fullName })
            .from(users)
            .where(inArray(users.id, actorIds))
        : [];
    const nameById = new Map<string, string>(
      (actorUsers as any[]).map((u) => [u.id, u.fullName])
    );

    return (rows as any[])
      .sort((a, b) => new Date(b.createdAt || 0).getTime() - new Date(a.createdAt || 0).getTime())
      .map((r) => ({
        id: r.id,
        athleteId: r.athleteId,
        fieldName: r.fieldName,
        previousValue: r.previousValue ?? null,
        newValue: r.newValue ?? null,
        canonicalUnit: r.canonicalUnit || "cm",
        source: r.source || BiometricsSource.SELF_REPORTED,
        verificationStatus:
          r.verificationStatus || BiometricsVerificationStatus.SELF_REPORTED,
        updatedBy: r.updatedBy,
        updatedByName: nameById.get(r.updatedBy) ?? "Athlete",
        verifiedByOfficialId: r.verifiedByOfficialId ?? null,
        verifiedByOfficialName: r.verifiedByOfficialId
          ? nameById.get(r.verifiedByOfficialId) ?? "Authorized Official"
          : null,
        eventId: r.eventId ?? null,
        createdAt: r.createdAt,
      }));
  }

  /**
   * Create an athlete club
   */
  static async createClub(
    name: string,
    city: string,
    province: string,
    latitude?: number,
    longitude?: number
  ) {
    const [club] = await db
      .insert(athleteClubs)
      .values({
        name,
        city,
        province,
        latitude: latitude ?? null,
        longitude: longitude ?? null,
      })
      .returning();

    return club;
  }

  /**
   * Get all active clubs
   */
  static async getClubs() {
    return db
      .select()
      .from(athleteClubs)
      .where(eq(athleteClubs.isDeleted, false));
  }

  /**
   * Compare two athletes head-to-head with Tale of the Tape and win expectancy
   */
  static async compareAthletes(
    athlete1Id: string,
    athlete2Id: string,
    viewerUserId?: string,
    viewerRole?: string
  ) {
    if (!athlete1Id || !athlete2Id) {
      throw new BadRequestError("Both athlete1Id and athlete2Id are required for comparison");
    }

    const [athlete1, athlete2] = await Promise.all([
      AthleteService.getProfileByUserId(athlete1Id, viewerUserId, viewerRole),
      AthleteService.getProfileByUserId(athlete2Id, viewerUserId, viewerRole),
    ]);

    if (!athlete1 || !athlete2) {
      throw new NotFoundError("One or both athletes could not be found");
    }

    const a1Ids = Array.from(new Set([athlete1.id, athlete1.userId].filter(Boolean)));
    const a2Ids = Array.from(new Set([athlete2.id, athlete2.userId].filter(Boolean)));

    // Query both H2H sources concurrently
    const [tourneyH2H, sanctionedH2H] = await Promise.all([
      Promise.resolve(
        db
          .select()
          .from(tournamentMatches)
          .where(
            and(
              sql`(${tournamentMatches.athleteAId} = ${athlete1.id} AND ${tournamentMatches.athleteBId} = ${athlete2.id}) OR (${tournamentMatches.athleteAId} = ${athlete2.id} AND ${tournamentMatches.athleteBId} = ${athlete1.id})`,
              inArray(tournamentMatches.status, ["COMPLETED", "VERIFIED"])
            )
          )
      ).catch(() => [] as any[]),
      Promise.resolve(
        db
          .select()
          .from(matches)
          .where(
            and(
              or(
                and(inArray(matches.challengerId, a1Ids), inArray(matches.opponentId, a2Ids)),
                and(inArray(matches.challengerId, a2Ids), inArray(matches.opponentId, a1Ids))
              ),
              inArray(matches.status, ["VERIFIED", "COMPLETED"])
            )
          )
      ).catch(() => [] as any[]),
    ]);

    const h2hBracketIds = Array.from(
      new Set((tourneyH2H as any[]).map((tm) => tm?.bracketId).filter(Boolean))
    ) as string[];
    const h2hBracketRows =
      h2hBracketIds.length > 0
        ? await Promise.resolve(
            db
              .select({ id: brackets.id, arm: brackets.arm })
              .from(brackets)
              .where(inArray(brackets.id, h2hBracketIds))
          ).catch(() => [] as any[])
        : [];
    const h2hBracketArmById = new Map<string, string>(
      h2hBracketRows
        .filter((b: any) => b?.id && b?.arm)
        .map((b: any) => [b.id, String(b.arm).toUpperCase()])
    );

    const {
      combinedMatches: combinedH2H,
      athlete1Wins,
      athlete2Wins,
      rightArmAthlete1Wins,
      rightArmAthlete2Wins,
      leftArmAthlete1Wins,
      leftArmAthlete2Wins,
    } = buildDeduplicatedHeadToHead({
      athlete1Ids: a1Ids,
      athlete2Ids: a2Ids,
      sanctionedMatches: sanctionedH2H,
      tournamentMatches: tourneyH2H,
      bracketArmById: h2hBracketArmById,
    });

    // Reuse already-computed per-arm and overall win/loss rates from getProfileByUserId
    const extractArmWinRates = (profile: any) => {
      const rightWins = Number(profile.rightArmWins ?? 0);
      const rightLosses = Number(profile.rightArmLosses ?? 0);
      const leftWins = Number(profile.leftArmWins ?? 0);
      const leftLosses = Number(profile.leftArmLosses ?? 0);
      const rightTotal = rightWins + rightLosses;
      const leftTotal = leftWins + leftLosses;
      const totalWins = rightWins + leftWins || Number(profile.wins ?? 0);
      const totalLosses = rightLosses + leftLosses || Number(profile.losses ?? 0);
      const totalAll = totalWins + totalLosses;
      const winRate =
        totalAll > 0 ? Math.round((totalWins / totalAll) * 1000) / 10 : 0;
      const winRateRight =
        rightTotal > 0 ? Math.round((rightWins / rightTotal) * 1000) / 10 : 0;
      const winRateLeft =
        leftTotal > 0 ? Math.round((leftWins / leftTotal) * 1000) / 10 : 0;
      return {
        winRateRight,
        winRateLeft,
        winRate,
        rightWins,
        rightLosses,
        leftWins,
        leftLosses,
        totalWins,
        totalLosses,
      };
    };

    const a1Rates = extractArmWinRates(athlete1);
    const a2Rates = extractArmWinRates(athlete2);

    const a1RightElo = (athlete1 as any).rightArmElo ?? (athlete1 as any).eloRating ?? 1000;
    const a1LeftElo = (athlete1 as any).leftArmElo ?? (athlete1 as any).eloRating ?? 1000;
    const a2RightElo = (athlete2 as any).rightArmElo ?? (athlete2 as any).eloRating ?? 1000;
    const a2LeftElo = (athlete2 as any).leftArmElo ?? (athlete2 as any).eloRating ?? 1000;

    const exponent = (a2RightElo - a1RightElo) / 400;
    const athlete1Prob = 1 / (1 + Math.pow(10, exponent));
    const athlete2Prob = 1 - athlete1Prob;

    return {
      athlete1: {
        id: athlete1.id,
        userId: athlete1.userId,
        displayName: athlete1.displayName,
        avatarUrl: athlete1.profilePhoto,
        province: athlete1.province,
        clubName: athlete1.club?.name || "Independent",
        weightKg: athlete1.weight,
        heightCm: athlete1.height,
        reachCm: athlete1.reach,
        dominantArm: athlete1.dominantArm,
        eloRating: a1RightElo,
        rightArmElo: a1RightElo,
        leftArmElo: a1LeftElo,
        winRateRight: a1Rates.winRateRight,
        winRateLeft: a1Rates.winRateLeft,
        winRate: a1Rates.winRate,
        wins: a1Rates.totalWins,
        losses: a1Rates.totalLosses,
        rightArmWins: a1Rates.rightWins,
        rightArmLosses: a1Rates.rightLosses,
        leftArmWins: a1Rates.leftWins,
        leftArmLosses: a1Rates.leftLosses,
        weightClass: athlete1.weightClass,
        measurements: athlete1.measurements,
        biometrics: athlete1.biometrics,
        latestOfficialWeighIn: (athlete1 as any).latestOfficialWeighIn ?? null,
      },
      athlete2: {
        id: athlete2.id,
        userId: athlete2.userId,
        displayName: athlete2.displayName,
        avatarUrl: athlete2.profilePhoto,
        province: athlete2.province,
        clubName: athlete2.club?.name || "Independent",
        weightKg: athlete2.weight,
        heightCm: athlete2.height,
        reachCm: athlete2.reach,
        dominantArm: athlete2.dominantArm,
        eloRating: a2RightElo,
        rightArmElo: a2RightElo,
        leftArmElo: a2LeftElo,
        winRateRight: a2Rates.winRateRight,
        winRateLeft: a2Rates.winRateLeft,
        winRate: a2Rates.winRate,
        wins: a2Rates.totalWins,
        losses: a2Rates.totalLosses,
        rightArmWins: a2Rates.rightWins,
        rightArmLosses: a2Rates.rightLosses,
        leftArmWins: a2Rates.leftWins,
        leftArmLosses: a2Rates.leftLosses,
        weightClass: athlete2.weightClass,
        measurements: athlete2.measurements,
        biometrics: athlete2.biometrics,
        latestOfficialWeighIn: (athlete2 as any).latestOfficialWeighIn ?? null,
      },
      headToHead: {
        totalEncounters: combinedH2H.length,
        athlete1Wins,
        athlete2Wins,
        rightArmAthlete1Wins,
        rightArmAthlete2Wins,
        leftArmAthlete1Wins,
        leftArmAthlete2Wins,
        matches: combinedH2H,
      },
      winProbability: {
        athlete1: Math.round(athlete1Prob * 100),
        athlete2: Math.round(athlete2Prob * 100),
      },
    };
  }
}
