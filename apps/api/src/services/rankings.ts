import { eq, and, desc, asc, sql } from "drizzle-orm";
import { db } from "../config/db.js";
import { athleteProfiles, rankingSnapshots } from "@armsphere/db-schema";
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

    const items = paginated.items.map((rec) => ({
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
    }));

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
