/**
 * CI-01D: Pure Leaderboard Filtering, Country Resolution, Division Classification & Cursor-Safe Pagination
 *
 * Fixes:
 * - Removes hardcoded `country: "Canada"` and resolves real country from explicit record country or province.
 * - Filters accurately by `weightClass`, `division`, `country`, and `isSearchable !== false` BEFORE
 *   cursor slicing & pagination so filtered pages never silently drop valid rows or lose `nextCursor`.
 * - Preserves true filtered rank across cursor pages (`rank` continues from the cursor position instead of resetting to 1).
 * - Rejects malformed pagination cursors deterministically.
 */

export type LeaderboardArm = "LEFT" | "RIGHT";
export type LeaderboardDivisionFilter = "ALL" | "JUNIOR" | "SENIOR" | "FEMALE";
export type LeaderboardRankingScope = "official" | "all";
export type DerivedDivision = "JUNIOR" | "SENIOR" | "FEMALE";

const PAKISTAN_PROVINCES = new Set([
  "punjab",
  "sindh",
  "khyber pakhtunkhwa",
  "kpk",
  "kp",
  "balochistan",
  "gilgit-baltistan",
  "gilgit baltistan",
  "gb",
  "azad kashmir",
  "azad jammu and kashmir",
  "ajk",
  "islamabad",
  "islamabad capital territory",
  "ict",
  "fata",
]);

const CANADA_PROVINCES = new Set([
  "on",
  "ontario",
  "bc",
  "british columbia",
  "qc",
  "quebec",
  "ab",
  "alberta",
  "mb",
  "manitoba",
  "sk",
  "saskatchewan",
  "ns",
  "nova scotia",
  "nb",
  "new brunswick",
  "nl",
  "newfoundland and labrador",
  "pe",
  "pei",
  "prince edward island",
  "nt",
  "nu",
  "yt",
]);

const US_STATES = new Set([
  "ca",
  "california",
  "ny",
  "new york",
  "tx",
  "texas",
  "fl",
  "florida",
  "il",
  "illinois",
  "wa",
  "washington",
]);

export function resolveAthleteCountry(record: {
  country?: string | null;
  province?: string | null;
}): string {
  const explicit = typeof record.country === "string" ? record.country.trim() : "";
  if (explicit.length > 0) {
    return explicit;
  }

  const prov = typeof record.province === "string" ? record.province.trim().toLowerCase() : "";
  if (prov.length > 0) {
    if (PAKISTAN_PROVINCES.has(prov)) return "Pakistan";
    if (CANADA_PROVINCES.has(prov)) return "Canada";
    if (US_STATES.has(prov)) return "United States";
  }

  // ArmSphere national federation default when province is unspecified
  return "Pakistan";
}

export function bucketWeightClassFromKg(kg: number): string {
  if (kg <= 65) return "65kg";
  if (kg <= 75) return "75kg";
  if (kg <= 85) return "85kg";
  if (kg <= 95) return "95kg";
  if (kg <= 105) return "105kg";
  return "105kg+";
}

export function normalizeWeightClassToken(wc: string): string {
  return wc.trim().toLowerCase().replace(/\s+/g, "").replace(/^-/, "");
}

export function resolveAthleteWeightClass(
  rec: { weightClass?: string | null; weight?: number | null },
  fallbackWeightClass?: string
): string {
  const rawWc = typeof rec.weightClass === "string" ? rec.weightClass.trim() : "";
  if (rawWc && rawWc.toUpperCase() !== "OPEN") {
    return rawWc;
  }
  if (typeof rec.weight === "number" && Number.isFinite(rec.weight) && rec.weight > 0) {
    return bucketWeightClassFromKg(rec.weight);
  }
  return fallbackWeightClass || rawWc || "OPEN";
}

export function matchesWeightClassFilter(
  rec: { weightClass?: string | null; weight?: number | null },
  targetFilter: string
): boolean {
  const normTarget = normalizeWeightClassToken(targetFilter);
  if (!normTarget || normTarget === "all" || normTarget === "open") return true;

  const resolved = resolveAthleteWeightClass(rec);
  const normResolved = normalizeWeightClassToken(resolved);
  if (normResolved === normTarget) return true;

  if (
    normResolved.includes("105+") ||
    normResolved.includes("+105") ||
    normResolved.includes(">105") ||
    normResolved.includes("105kg+")
  ) {
    return normTarget === "105kg+" || normTarget === "105+" || normTarget === "+105kg";
  }

  const numMatch = normResolved.match(/(\d+(?:\.\d+)?)/);
  if (numMatch) {
    const val = parseFloat(numMatch[1]);
    if (Number.isFinite(val) && val > 0) {
      const bucket = normalizeWeightClassToken(bucketWeightClassFromKg(val));
      if (bucket === normTarget) return true;
    }
  }
  return false;
}

export function deriveAthleteDivision(
  rec: { gender?: string | null; dateOfBirth?: Date | string | null; division?: string | null },
  now: Date = new Date()
): DerivedDivision {
  const explicitDiv = typeof rec.division === "string" ? rec.division.trim().toUpperCase() : "";
  if (explicitDiv === "FEMALE" || explicitDiv === "JUNIOR" || explicitDiv === "SENIOR") {
    return explicitDiv;
  }

  const genderNorm = typeof rec.gender === "string" ? rec.gender.trim().toUpperCase() : "";
  if (
    genderNorm === "FEMALE" ||
    genderNorm === "F" ||
    genderNorm === "WOMAN" ||
    genderNorm === "WOMEN"
  ) {
    return "FEMALE";
  }

  if (rec.dateOfBirth) {
    const dob = rec.dateOfBirth instanceof Date ? rec.dateOfBirth : new Date(rec.dateOfBirth);
    if (!Number.isNaN(dob.getTime())) {
      let age = now.getUTCFullYear() - dob.getUTCFullYear();
      const monthDiff = now.getUTCMonth() - dob.getUTCMonth();
      if (monthDiff < 0 || (monthDiff === 0 && now.getUTCDate() < dob.getUTCDate())) {
        age--;
      }
      if (age < 21) {
        return "JUNIOR";
      }
    }
  }

  return "SENIOR";
}

export function matchesDivisionFilter(
  rec: { gender?: string | null; dateOfBirth?: Date | string | null; division?: string | null },
  divisionFilter?: LeaderboardDivisionFilter,
  now: Date = new Date()
): boolean {
  if (!divisionFilter || divisionFilter === "ALL") return true;
  const derived = deriveAthleteDivision(rec, now);
  if (divisionFilter === "FEMALE") return derived === "FEMALE";
  if (divisionFilter === "JUNIOR") {
    // Only match JUNIOR when explicit division is JUNIOR or DOB confirms age < 21
    if (typeof rec.division === "string" && rec.division.trim().toUpperCase() === "JUNIOR") {
      return true;
    }
    if (!rec.dateOfBirth) return false;
    return derived === "JUNIOR";
  }
  return derived === "SENIOR";
}

export interface ParsedLeaderboardCursor {
  elo: number;
  athleteId: string;
}

export function parseLeaderboardCursor(cursor: string): ParsedLeaderboardCursor | null {
  const trimmed = cursor.trim();
  const sepIdx = trimmed.indexOf("_");
  if (sepIdx <= 0 || sepIdx === trimmed.length - 1) return null;

  const eloPart = trimmed.slice(0, sepIdx);
  const athleteIdPart = trimmed.slice(sepIdx + 1).trim();
  if (!/^-?\d+$/.test(eloPart) || athleteIdPart.length === 0) return null;

  const elo = Number.parseInt(eloPart, 10);
  if (!Number.isFinite(elo)) return null;

  return { elo, athleteId: athleteIdPart };
}

export interface LeaderboardPaginationResult<T> {
  items: Array<T & { rank: number }>;
  nextCursor?: string;
  totalCount: number;
}

/**
 * Deterministically sorts, filters, cursor-paginates, and assigns true filtered rank
 * across pages without resetting rank to 1 on page 2+.
 */
export function filterAndPaginateLeaderboard<
  T extends {
    id: string;
    displayName: string;
    leftArmElo: number;
    rightArmElo: number;
    overallLeftArmElo?: number | null;
    overallRightArmElo?: number | null;
    clubId?: string | null;
    province?: string | null;
    country?: string | null;
    weightClass?: string | null;
    weight?: number | null;
    gender?: string | null;
    dateOfBirth?: Date | string | null;
    division?: string | null;
    profilePhoto?: string | null;
    isSearchable?: boolean | null;
    isDeleted?: boolean | null;
  }
>(
  records: T[],
  options: {
    arm: LeaderboardArm;
    rankingScope?: LeaderboardRankingScope;
    division?: LeaderboardDivisionFilter;
    weightClass?: string;
    country?: string;
    province?: string;
    clubId?: string;
    search?: string;
    limit: number;
    cursor?: ParsedLeaderboardCursor | null;
    now?: Date;
  }
): LeaderboardPaginationResult<
  T & {
    eloRating: number;
    officialEloRating: number;
    overallEloRating: number;
    resolvedCountry: string;
    resolvedDivision: DerivedDivision;
    resolvedWeightClass: string;
  }
> {
  const {
    arm,
    rankingScope = "official",
    division,
    weightClass,
    country,
    province,
    clubId,
    search,
    limit,
    cursor,
    now = new Date(),
  } = options;

  const countryNorm = country?.trim().toLowerCase() || "";
  const provinceNorm = province?.trim().toLowerCase() || "";
  const searchNorm = search?.trim().toLowerCase() || "";
  const wcFilterActive =
    Boolean(weightClass) &&
    weightClass!.trim().toUpperCase() !== "ALL" &&
    weightClass!.trim().toUpperCase() !== "OPEN";

  // 1. Canonical filtering (all dimensions applied BEFORE slicing & pagination)
  const matching = records
    .filter((rec) => {
      if (rec.isDeleted === true) return false;
      if (rec.isSearchable === false) return false;

      if (provinceNorm) {
        const recProv = (rec.province ?? "").trim().toLowerCase();
        if (recProv !== provinceNorm) return false;
      }

      if (clubId && rec.clubId !== clubId) {
        return false;
      }

      if (searchNorm) {
        const name = (rec.displayName ?? "").toLowerCase();
        if (!name.includes(searchNorm)) return false;
      }

      if (countryNorm) {
        const resolved = resolveAthleteCountry(rec).toLowerCase();
        if (resolved !== countryNorm) return false;
      }

      if (!matchesDivisionFilter(rec, division, now)) {
        return false;
      }

      if (wcFilterActive && !matchesWeightClassFilter(rec, weightClass!)) {
        return false;
      }

      return true;
    })
    .map((rec) => {
      const officialEloRating = arm === "LEFT" ? rec.leftArmElo : rec.rightArmElo;
      const rawOverall = arm === "LEFT" ? rec.overallLeftArmElo : rec.overallRightArmElo;
      const overallEloRating =
        typeof rawOverall === "number" &&
        Number.isFinite(rawOverall) &&
        !(rawOverall === 1000 && officialEloRating !== 1000)
          ? rawOverall
          : officialEloRating;
      const eloRating = rankingScope === "all" ? overallEloRating : officialEloRating;
      return {
        ...rec,
        eloRating,
        officialEloRating,
        overallEloRating,
        resolvedCountry: resolveAthleteCountry(rec),
        resolvedDivision: deriveAthleteDivision(rec, now),
        resolvedWeightClass: resolveAthleteWeightClass(rec, wcFilterActive ? weightClass : undefined),
      };
    })
    // Deterministic canonical order: ELO descending, athlete ID ascending
    .sort((a, b) => {
      if (b.eloRating !== a.eloRating) return b.eloRating - a.eloRating;
      return a.id.localeCompare(b.id);
    });

  const totalCount = matching.length;

  // 2. Apply keyset cursor while preserving true global filtered rank
  let startIndex = 0;
  if (cursor) {
    startIndex = matching.findIndex(
      (rec) =>
        rec.eloRating < cursor.elo ||
        (rec.eloRating === cursor.elo && rec.id > cursor.athleteId)
    );
    if (startIndex === -1) {
      return { items: [], nextCursor: undefined, totalCount };
    }
  }

  const pageSlice = matching.slice(startIndex, startIndex + limit);
  const hasNext = startIndex + limit < matching.length;

  const items = pageSlice.map((rec, idx) => ({
    ...rec,
    rank: startIndex + idx + 1,
  }));

  const nextCursor =
    hasNext && items.length > 0
      ? `${items[items.length - 1].eloRating}_${items[items.length - 1].id}`
      : undefined;

  return {
    items,
    nextCursor,
    totalCount,
  };
}
