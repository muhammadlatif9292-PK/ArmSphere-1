import { eq, and, desc, asc, sql, inArray } from "drizzle-orm";
import { db } from "../config/db.js";
import {
  athleteProfiles,
  rankingSnapshots,
  athleteVerifications,
  users,
  refereeCertifications,
  userRoleGrants,
} from "@armsphere/db-schema";
import { BadRequestError, logger } from "@armsphere/core";
import {
  filterAndPaginateLeaderboard,
  matchesDivisionFilter,
  matchesWeightClassFilter,
  parseLeaderboardCursor,
  type LeaderboardDivisionFilter,
  type LeaderboardRankingScope,
} from "../utils/leaderboardUtils.js";

export interface LeaderboardFilter {
  arm: "LEFT" | "RIGHT";
  rankingScope?: LeaderboardRankingScope;
  division?: LeaderboardDivisionFilter;
  weightClass?: string;
  country?: string;
  province?: string;
  clubId?: string;
  search?: string;
  limit?: number;
  cursor?: string; // encoded as "elo_athleteId"
}

export interface LeaderboardResult {
  rankingScope?: LeaderboardRankingScope;
  items: Array<{
    rank: number;
    athleteId: string;
    displayName: string;
    eloRating: number;
    officialEloRating?: number;
    overallEloRating?: number;
    leftArmElo?: number;
    rightArmElo?: number;
    overallLeftArmElo?: number;
    overallRightArmElo?: number;
    rankingScope?: LeaderboardRankingScope;
    profilePhoto?: string | null;
    avatarUrl?: string | null;
    weight?: number | null;
    clubId: string | null;
    province: string | null;
    country: string | null;
    division: string;
    weightClass: string;
    isVerified?: boolean;
    officialEventEligible?: boolean;
    isCertifiedReferee?: boolean;
    isRefereeOnlyOfficial?: boolean;
  }>;
  nextCursor?: string;
  totalCount?: number;
}

const leaderboardCache = new Map<string, { value: string; expiresAt: number }>();

export class RankingsService {
  static clearCache(): void {
    leaderboardCache.clear();
  }

  /**
   * Retrieves high-performance cached leaderboard listings with accurate
   * division/weight-class/country filtering and cursor-safe true ranks.
   */
  static async getLeaderboard(filter: LeaderboardFilter): Promise<LeaderboardResult> {
    const {
      arm,
      rankingScope: rawScope = "official",
      division,
      weightClass,
      country,
      province,
      clubId,
      search,
      limit = 20,
      cursor,
    } = filter;

    const rankingScope: LeaderboardRankingScope =
      String(rawScope).toLowerCase() === "all" ? "all" : "official";
    const normalizedDivision = division ? division.toUpperCase() as LeaderboardDivisionFilter : undefined;
    const parsedCursor = cursor ? parseLeaderboardCursor(cursor) : null;
    if (cursor && !parsedCursor) {
      throw new BadRequestError("Invalid pagination cursor format. Expected '<elo>_<athleteId>'.");
    }

    const cacheKey = `leaderboard:${rankingScope}:${arm}:${normalizedDivision || "ALL"}:${weightClass || "ALL"}:${country || "ALL"}:${province || "ALL"}:${clubId || "ALL"}:${search || "ALL"}:${limit}:${cursor || "NONE"}`;

    const cached = leaderboardCache.get(cacheKey);
    if (cached && Date.now() < cached.expiresAt) {
      logger.debug({ cacheKey }, "Leaderboard cache hit");
      return JSON.parse(cached.value);
    }

    // Build DB-level conditions (narrowed in SQL first, then filtered canonically before cursor slicing)
    const conditions = [];
    const eloField =
      rankingScope === "all"
        ? (arm === "LEFT" ? athleteProfiles.overallLeftArmElo : athleteProfiles.overallRightArmElo)
        : (arm === "LEFT" ? athleteProfiles.leftArmElo : athleteProfiles.rightArmElo);

    conditions.push(eq(athleteProfiles.isDeleted, false));

    if (province) {
      conditions.push(eq(athleteProfiles.province, province));
    }
    if (clubId) {
      conditions.push(eq(athleteProfiles.clubId, clubId));
    }
    if (search) {
      conditions.push(sql`LOWER(${athleteProfiles.displayName}) LIKE ${`%${search.toLowerCase()}%`}`);
    }

    const records = await db
      .select({
        id: athleteProfiles.id,
        userId: athleteProfiles.userId,
        displayName: athleteProfiles.displayName,
        leftArmElo: athleteProfiles.leftArmElo,
        rightArmElo: athleteProfiles.rightArmElo,
        overallLeftArmElo: athleteProfiles.overallLeftArmElo,
        overallRightArmElo: athleteProfiles.overallRightArmElo,
        clubId: athleteProfiles.clubId,
        province: athleteProfiles.province,
        weightClass: athleteProfiles.weightClass,
        weight: athleteProfiles.weight,
        gender: athleteProfiles.gender,
        dateOfBirth: athleteProfiles.dateOfBirth,
        isSearchable: athleteProfiles.isSearchable,
        isDeleted: athleteProfiles.isDeleted,
        profilePhoto: athleteProfiles.profilePhoto,
      })
      .from(athleteProfiles)
      .where(and(...conditions))
      .orderBy(desc(eloField), asc(athleteProfiles.id));

    const paginated = filterAndPaginateLeaderboard(records as any[], {
      arm,
      rankingScope,
      division: normalizedDivision,
      weightClass,
      country,
      province,
      clubId,
      search,
      limit,
      cursor: parsedCursor,
    });

    const pageUserIds = Array.from(
      new Set(paginated.items.map((rec: any) => rec.userId).filter(Boolean))
    ) as string[];
    const userInfoById = new Map<string, { role?: string | null; phoneStatus?: string | null }>();
    const identityByUserId = new Map<string, string>();
    const activeRefByUserId = new Set<string>();
    const grantsByUserId = new Map<string, Set<string>>();

    if (pageUserIds.length > 0) {
      try {
        const [uRows, vRows, cRows, gRows] = await Promise.all([
          Promise.resolve(
            db
              .select({
                id: users.id,
                role: users.role,
                phoneVerificationStatus: users.phoneVerificationStatus,
              })
              .from(users)
              .where(inArray(users.id, pageUserIds))
          ).catch(() => [] as any[]),
          Promise.resolve(
            db
              .select({
                athleteId: athleteVerifications.athleteId,
                status: athleteVerifications.status,
              })
              .from(athleteVerifications)
              .where(inArray(athleteVerifications.athleteId, pageUserIds))
          ).catch(() => [] as any[]),
          Promise.resolve(
            db
              .select({
                userId: refereeCertifications.userId,
                status: refereeCertifications.status,
                expiresAt: refereeCertifications.expiresAt,
              })
              .from(refereeCertifications)
              .where(inArray(refereeCertifications.userId, pageUserIds))
          ).catch(() => [] as any[]),
          Promise.resolve(
            db
              .select({
                userId: userRoleGrants.userId,
                role: userRoleGrants.role,
                status: userRoleGrants.status,
              })
              .from(userRoleGrants)
              .where(inArray(userRoleGrants.userId, pageUserIds))
          ).catch(() => [] as any[]),
        ]);

        for (const u of uRows as any[]) {
          if (u?.id) {
            userInfoById.set(u.id, {
              role: u.role,
              phoneStatus: u.phoneVerificationStatus,
            });
          }
        }
        for (const v of vRows as any[]) {
          if (v?.athleteId && v?.status) {
            identityByUserId.set(v.athleteId, String(v.status).toUpperCase());
          }
        }
        const now = new Date();
        for (const c of cRows as any[]) {
          if (
            c?.userId &&
            String(c.status || "").toUpperCase() === "ACTIVE" &&
            (!c.expiresAt || new Date(c.expiresAt) > now)
          ) {
            activeRefByUserId.add(c.userId);
          }
        }
        for (const g of gRows as any[]) {
          if (g?.userId && String(g.status || "").toUpperCase() === "ACTIVE" && g.role) {
            const set = grantsByUserId.get(g.userId) ?? new Set<string>();
            set.add(String(g.role).toUpperCase());
            grantsByUserId.set(g.userId, set);
          }
        }
      } catch (_) {}
    }

    const items = paginated.items.map((rec: any) => {
      const uid = rec.userId as string | undefined;
      const uInfo = uid ? userInfoById.get(uid) : undefined;
      const phoneOk = String(uInfo?.phoneStatus || "").toUpperCase() === "VERIFIED";
      const idOk = (uid ? identityByUserId.get(uid) : undefined) === "VERIFIED";
      const officialEventEligible = phoneOk && idOk;
      const roleSet = (uid ? grantsByUserId.get(uid) : undefined) ?? new Set<string>();
      const baseRole = String(uInfo?.role || "ATHLETE").toUpperCase();
      const isCertifiedReferee =
        (uid ? activeRefByUserId.has(uid) : false) ||
        roleSet.has("REFEREE") ||
        baseRole === "REFEREE";
      const isRefereeOnlyOfficial =
        isCertifiedReferee &&
        baseRole === "REFEREE" &&
        !roleSet.has("ATHLETE") &&
        !officialEventEligible;

      return {
        rank: rec.rank,
        athleteId: rec.id,
        displayName: rec.displayName,
        eloRating: rec.eloRating,
        officialEloRating: rec.officialEloRating,
        overallEloRating: rec.overallEloRating,
        leftArmElo: rec.leftArmElo,
        rightArmElo: rec.rightArmElo,
        overallLeftArmElo:
          typeof rec.overallLeftArmElo === "number" &&
          !(rec.overallLeftArmElo === 1000 && rec.leftArmElo !== 1000)
            ? rec.overallLeftArmElo
            : rec.leftArmElo,
        overallRightArmElo:
          typeof rec.overallRightArmElo === "number" &&
          !(rec.overallRightArmElo === 1000 && rec.rightArmElo !== 1000)
            ? rec.overallRightArmElo
            : rec.rightArmElo,
        rankingScope,
        ...(rec.profilePhoto ? { profilePhoto: rec.profilePhoto, avatarUrl: rec.profilePhoto } : {}),
        ...(typeof rec.weight === "number" ? { weight: rec.weight } : {}),
        clubId: rec.clubId ?? null,
        province: rec.province ?? null,
        country: rec.resolvedCountry,
        division: rec.resolvedDivision,
        weightClass: rec.resolvedWeightClass,
        isVerified: officialEventEligible,
        officialEventEligible,
        isCertifiedReferee,
        isRefereeOnlyOfficial,
      };
    });

    const result: LeaderboardResult = {
      rankingScope,
      items,
      nextCursor: paginated.nextCursor,
      totalCount: paginated.totalCount,
    };

    // Store in cache for 5 minutes
    leaderboardCache.set(cacheKey, {
      value: JSON.stringify(result),
      expiresAt: Date.now() + 300 * 1000,
    });

    return result;
  }

  /**
   * Generates a ranking snapshot for historical tracking and movement analysis
   */
  static async generateRankingSnapshot(
    snapshotType: "DAILY" | "WEEKLY" | "SEASONAL",
    arm: "LEFT" | "RIGHT",
    division: "JUNIOR" | "SENIOR" | "FEMALE",
    weightClass = "OPEN"
  ) {
    logger.info({ snapshotType, arm, division, weightClass }, "Commencing ranking snapshot execution");

    const snapshotDate = new Date();
    const eloField = arm === "LEFT" ? athleteProfiles.leftArmElo : athleteProfiles.rightArmElo;

    // Fetch all active profiles and filter by requested division & weightClass
    const allProfiles = await db
      .select({
        id: athleteProfiles.id,
        leftArmElo: athleteProfiles.leftArmElo,
        rightArmElo: athleteProfiles.rightArmElo,
        gender: athleteProfiles.gender,
        dateOfBirth: athleteProfiles.dateOfBirth,
        weightClass: athleteProfiles.weightClass,
        weight: athleteProfiles.weight,
        isSearchable: athleteProfiles.isSearchable,
      })
      .from(athleteProfiles)
      .where(eq(athleteProfiles.isDeleted, false))
      .orderBy(desc(eloField), asc(athleteProfiles.id));

    const profiles = allProfiles.filter(
      (p: any) =>
        p.isSearchable !== false &&
        matchesDivisionFilter(p, division, snapshotDate) &&
        matchesWeightClassFilter(p, weightClass)
    );

    // Fetch previous snapshots to calculate movement
    const [previousSnapshot] = await db
      .select()
      .from(rankingSnapshots)
      .where(
        and(
          eq(rankingSnapshots.snapshotType, snapshotType),
          eq(rankingSnapshots.arm, arm),
          eq(rankingSnapshots.division, division),
          eq(rankingSnapshots.weightClass, weightClass)
        )
      )
      .orderBy(desc(rankingSnapshots.snapshotDate))
      .limit(1);

    const previousRanksMap = new Map<string, number>();
    if (previousSnapshot) {
      // Find all snapshots of this snapshotDate
      const prevEntries = await db
        .select()
        .from(rankingSnapshots)
        .where(eq(rankingSnapshots.snapshotDate, previousSnapshot.snapshotDate));
      prevEntries.forEach((entry) => {
        previousRanksMap.set(entry.athleteId, entry.rank);
      });
    }

    const snapshotRecords: any[] = [];

    for (let i = 0; i < profiles.length; i++) {
      const p = profiles[i];
      const eloRating = arm === "LEFT" ? p.leftArmElo : p.rightArmElo;
      const rank = i + 1;
      const prevRank = previousRanksMap.get(p.id);

      let rankMovement: "UP" | "DOWN" | "NEW" | "UNCHANGED" = "UNCHANGED";
      if (prevRank === undefined) {
        rankMovement = "NEW";
      } else if (rank < prevRank) {
        rankMovement = "UP";
      } else if (rank > prevRank) {
        rankMovement = "DOWN";
      }

      const record = {
        athleteId: p.id,
        snapshotType,
        arm,
        division,
        weightClass,
        eloRating,
        rank,
        previousRank: prevRank || null,
        rankMovement,
        snapshotDate,
      };

      snapshotRecords.push(record);
    }

    // Batch insert inside a transaction
    if (snapshotRecords.length > 0) {
      await db.transaction(async (tx) => {
        for (const record of snapshotRecords) {
          await tx.insert(rankingSnapshots).values(record);
        }
      });
    }

    logger.info({ snapshotType, arm, recordsCount: snapshotRecords.length }, "Completed ranking snapshot successfully");

    return { success: true, count: snapshotRecords.length };
  }
}
