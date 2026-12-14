import { eq, and, desc, or, ilike, inArray } from "drizzle-orm";
import { db } from "../config/db.js";
import { 
  users,
  athleteProfiles, 
  athleteClubs, 
  follows, 
  teams, 
  teamMembers,
  blockedUsers,
  sparringInvites
} from "@armsphere/db-schema";
import { 
  NotFoundError, 
  BadRequestError, 
  ConflictError,
  ForbiddenError
} from "@armsphere/core";
import { UserRole } from "@armsphere/types";
import { UserRoleService } from "./userRole.js";
import { rootDbError } from '../utils/dbErrors.js';

export interface CreateTeamPayload {
  name: string;
  description?: string;
  city?: string | null;
  region?: string | null;
  foundedAt?: string;
  clubId?: string | null;
}

export interface UpdateTeamPayload {
  name?: string;
  description?: string | null;
  city?: string | null;
  region?: string | null;
  foundedAt?: string | null;
  clubId?: string | null;
}

export type UpdateTeamInput = UpdateTeamPayload;

function normalizeOptionalText(value?: string | null): string | null {
  if (value == null) return null;
  const trimmed = value.trim();
  if (!trimmed || trimmed.toLowerCase() === "null" || trimmed.toLowerCase() === "unknown") {
    return null;
  }
  return trimmed;
}

function parseWeightKg(weightClass?: string | null, profileWeight?: number | null): number | null {
  if (typeof profileWeight === "number" && Number.isFinite(profileWeight) && profileWeight > 0) {
    return Math.round(profileWeight * 10) / 10;
  }
  if (!weightClass) return null;
  const match = weightClass.match(/(\d+(?:\.\d+)?)/);
  if (!match) return null;
  const parsed = Number(match[1]);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : null;
}

export class SocialService {
  /**
   * Follow an athlete
   */
  static async followAthlete(followerId: string, followingId: string) {
    if (followerId === followingId) {
      throw new BadRequestError("You cannot follow yourself");
    }

    // Verify follower profile exists and is active
    const [follower] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.id, followerId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!follower) {
      throw new NotFoundError("Follower athlete profile not found");
    }

    // Verify following profile exists and is active
    const [following] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.id, followingId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!following) {
      throw new NotFoundError("Target athlete profile not found");
    }

    // Check if follow record already exists
    const [existing] = await db
      .select()
      .from(follows)
      .where(and(eq(follows.followerId, followerId), eq(follows.followingId, followingId)))
      .limit(1);

    if (existing) {
      throw new ConflictError("You are already following this athlete");
    }

    // Create follow relationship
    try {
      const [followRecord] = await db
        .insert(follows)
        .values({
          followerId,
          followingId,
        })
        .returning();

      return followRecord;
    } catch (err: any) {
      const dbErr = rootDbError(err);
      if (
        dbErr &&
        (dbErr.code === "23505" ||
          (dbErr.message &&
            (dbErr.message.toLowerCase().includes("unique") ||
              dbErr.message.toLowerCase().includes("duplicate"))))
      ) {
        throw new ConflictError("You are already following this athlete");
      }
      throw err;
    }
  }

  /**
   * Unfollow an athlete
   */
  static async unfollowAthlete(followerId: string, followingId: string) {
    const deleted = await db
      .delete(follows)
      .where(and(eq(follows.followerId, followerId), eq(follows.followingId, followingId)))
      .returning();

    if (deleted.length === 0) {
      throw new NotFoundError("Follow relationship not found");
    }

    return deleted[0];
  }

  /**
   * Get followers of an athlete (paginated)
   */
  static async getFollowers(athleteId: string, limit = 50, offset = 0) {
    // Verify target athlete exists
    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.id, athleteId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!profile) {
      throw new NotFoundError("Athlete profile not found");
    }

    const results = await db
      .select({
        id: athleteProfiles.id,
        userId: athleteProfiles.userId,
        displayName: athleteProfiles.displayName,
        province: athleteProfiles.province,
        city: athleteProfiles.city,
        profilePhoto: athleteProfiles.profilePhoto,
        gender: athleteProfiles.gender,
        weightClass: athleteProfiles.weightClass,
        followedAt: follows.createdAt,
      })
      .from(follows)
      .innerJoin(
        athleteProfiles,
        eq(follows.followerId, athleteProfiles.id)
      )
      .where(and(eq(follows.followingId, athleteId), eq(athleteProfiles.isDeleted, false)))
      .limit(limit)
      .offset(offset)
      .orderBy(desc(follows.createdAt));

    return results;
  }

  /**
   * Get athletes followed by an athlete (paginated)
   */
  static async getFollowing(athleteId: string, limit = 50, offset = 0) {
    // Verify target athlete exists
    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.id, athleteId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!profile) {
      throw new NotFoundError("Athlete profile not found");
    }

    const results = await db
      .select({
        id: athleteProfiles.id,
        userId: athleteProfiles.userId,
        displayName: athleteProfiles.displayName,
        province: athleteProfiles.province,
        city: athleteProfiles.city,
        profilePhoto: athleteProfiles.profilePhoto,
        gender: athleteProfiles.gender,
        weightClass: athleteProfiles.weightClass,
        followedAt: follows.createdAt,
      })
      .from(follows)
      .innerJoin(
        athleteProfiles,
        eq(follows.followingId, athleteProfiles.id)
      )
      .where(and(eq(follows.followerId, athleteId), eq(athleteProfiles.isDeleted, false)))
      .limit(limit)
      .offset(offset)
      .orderBy(desc(follows.createdAt));

    return results;
  }

  /**
   * Create a team
   */
  static async createTeam(payload: CreateTeamPayload, creatorAthleteId: string) {
    // Verify clubId if provided
    if (payload.clubId) {
      const [club] = await db
        .select()
        .from(athleteClubs)
        .where(and(eq(athleteClubs.id, payload.clubId), eq(athleteClubs.isDeleted, false)))
        .limit(1);

      if (!club) {
        throw new NotFoundError("Club not found");
      }
    }

    const [team] = await db
      .insert(teams)
      .values({
        name: payload.name.trim(),
        description: normalizeOptionalText(payload.description),
        city: normalizeOptionalText(payload.city),
        region: normalizeOptionalText(payload.region),
        foundedAt: payload.foundedAt ? new Date(payload.foundedAt) : null,
        clubId: payload.clubId || null,
      })
      .returning();

    // Automatically insert the creator as CAPTAIN
    await db
      .insert(teamMembers)
      .values({
        teamId: team.id,
        athleteId: creatorAthleteId,
        role: "CAPTAIN",
      });

    return team;
  }

  /**
   * Verify that the calling user is authorized to manage a team (Admin, National Director, or Team Captain)
   */
  static async verifyTeamLeadership(
    teamId: string,
    callingUser: { id: string; role: string; athleteId?: string }
  ): Promise<{ isAdmin: boolean; athleteId?: string }> {
    const [dbUser] = await db
      .select({ isActive: users.isActive, role: users.role })
      .from(users)
      .where(eq(users.id, callingUser.id))
      .limit(1);

    if (dbUser && dbUser.isActive === false) {
      throw new ForbiddenError("User account is suspended or inactive");
    }

    const hasAdminRole =
      callingUser.role === UserRole.SYSTEM_ADMIN ||
      callingUser.role === UserRole.NATIONAL_DIRECTOR ||
      dbUser?.role === UserRole.SYSTEM_ADMIN ||
      dbUser?.role === UserRole.NATIONAL_DIRECTOR ||
      (await UserRoleService.hasActiveRole(callingUser.id, [
        UserRole.SYSTEM_ADMIN,
        UserRole.NATIONAL_DIRECTOR,
      ]));

    if (hasAdminRole) {
      return { isAdmin: true, athleteId: callingUser.athleteId };
    }

    if (!callingUser.athleteId) {
      throw new ForbiddenError("Access denied. An active athlete profile is required to manage team members.");
    }

    const [captainMembership] = await db
      .select()
      .from(teamMembers)
      .where(
        and(
          eq(teamMembers.teamId, teamId),
          eq(teamMembers.athleteId, callingUser.athleteId),
          eq(teamMembers.role, "CAPTAIN")
        )
      )
      .limit(1);

    if (!captainMembership) {
      throw new ForbiddenError("Access denied. You must be a team captain or administrator to manage this team.");
    }

    return { isAdmin: false, athleteId: callingUser.athleteId };
  }

  /**
   * Add a member to a team
   */
  static async addTeamMember(
    teamId: string, 
    athleteId: string, 
    role: string,
    callingUser: { id: string; role: string; athleteId?: string }
  ) {
    await SocialService.verifyTeamLeadership(teamId, callingUser);

    // Validate role
    if (role !== "MEMBER" && role !== "CAPTAIN") {
      throw new BadRequestError("Invalid team member role. Accepted values are MEMBER or CAPTAIN.");
    }

    // Verify team exists
    const [team] = await db
      .select()
      .from(teams)
      .where(eq(teams.id, teamId))
      .limit(1);

    if (!team) {
      throw new NotFoundError("Team not found");
    }

    // Verify athlete profile exists and is active
    const [athlete] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.id, athleteId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!athlete) {
      throw new NotFoundError("Athlete profile not found");
    }

    // Check if already a member
    const [existingMember] = await db
      .select()
      .from(teamMembers)
      .where(and(eq(teamMembers.teamId, teamId), eq(teamMembers.athleteId, athleteId)))
      .limit(1);

    if (existingMember) {
      throw new ConflictError("Athlete is already a member of this team");
    }

    try {
      const [membership] = await db
        .insert(teamMembers)
        .values({
          teamId,
          athleteId,
          role,
        })
        .returning();

      return membership;
    } catch (err: any) {
      const dbErr = rootDbError(err);
      if (
        dbErr &&
        (dbErr.code === "23505" ||
          (dbErr.message &&
            (dbErr.message.toLowerCase().includes("unique") ||
              dbErr.message.toLowerCase().includes("duplicate"))))
      ) {
        throw new ConflictError("Athlete is already a member of this team");
      }
      throw err;
    }
  }

  /**
   * Remove a member from a team
   */
  static async removeTeamMember(
    teamId: string, 
    athleteId: string,
    callingUser: { id: string; role: string; athleteId?: string }
  ) {
    const { isAdmin } = await SocialService.verifyTeamLeadership(teamId, callingUser);

    // Prevent non-admin captains from removing the sole captain of a team
    if (!isAdmin) {
      const captains = await db
        .select({ athleteId: teamMembers.athleteId })
        .from(teamMembers)
        .where(and(eq(teamMembers.teamId, teamId), eq(teamMembers.role, "CAPTAIN")));

      if (captains.length === 1 && captains[0].athleteId === athleteId) {
        throw new BadRequestError("Cannot remove the sole captain of a team. Promote another captain first or delete the team.");
      }
    }

    const deleted = await db
      .delete(teamMembers)
      .where(and(eq(teamMembers.teamId, teamId), eq(teamMembers.athleteId, athleteId)))
      .returning();

    if (deleted.length === 0) {
      throw new NotFoundError("Team membership record not found");
    }

    return deleted[0];
  }

  /**
   * Update a team member's role (MEMBER <-> CAPTAIN)
   */
  static async updateTeamMemberRole(
    teamId: string,
    athleteId: string,
    role: "MEMBER" | "CAPTAIN",
    callingUser: { id: string; role: string; athleteId?: string }
  ) {
    await SocialService.verifyTeamLeadership(teamId, callingUser);

    if (role !== "MEMBER" && role !== "CAPTAIN") {
      throw new BadRequestError("Invalid team member role. Accepted values are MEMBER or CAPTAIN.");
    }

    const [membership] = await db
      .select()
      .from(teamMembers)
      .where(and(eq(teamMembers.teamId, teamId), eq(teamMembers.athleteId, athleteId)))
      .limit(1);

    if (!membership) {
      throw new NotFoundError("Team membership record not found");
    }

    if (membership.role === "CAPTAIN" && role === "MEMBER") {
      const captains = await db
        .select({ athleteId: teamMembers.athleteId })
        .from(teamMembers)
        .where(and(eq(teamMembers.teamId, teamId), eq(teamMembers.role, "CAPTAIN")));

      if (captains.length <= 1) {
        throw new BadRequestError("Cannot demote the sole captain of a team. Promote another captain first.");
      }
    }

    const [updated] = await db
      .update(teamMembers)
      .set({ role })
      .where(and(eq(teamMembers.teamId, teamId), eq(teamMembers.athleteId, athleteId)))
      .returning();

    return updated;
  }

  /**
   * Update team metadata (name, description, foundedAt, clubId)
   */
  static async updateTeam(
    teamId: string,
    input: UpdateTeamInput,
    callingUser: { id: string; role: string; athleteId?: string }
  ) {
    await SocialService.verifyTeamLeadership(teamId, callingUser);

    const [existingTeam] = await db
      .select()
      .from(teams)
      .where(eq(teams.id, teamId))
      .limit(1);

    if (!existingTeam) {
      throw new NotFoundError("Team not found");
    }

    if (input.clubId) {
      const [club] = await db
        .select({ id: athleteClubs.id })
        .from(athleteClubs)
        .where(eq(athleteClubs.id, input.clubId))
        .limit(1);
      if (!club) {
        throw new NotFoundError("Club not found");
      }
    }

    const updateValues: Record<string, any> = {};
    if (input.name !== undefined) {
      if (input.name.trim().length < 2) {
        throw new BadRequestError("Team name must be at least 2 characters");
      }
      updateValues.name = input.name.trim();
    }
    if (input.description !== undefined) {
      updateValues.description = normalizeOptionalText(input.description);
    }
    if (input.city !== undefined) {
      updateValues.city = normalizeOptionalText(input.city);
    }
    if (input.region !== undefined) {
      updateValues.region = normalizeOptionalText(input.region);
    }
    if (input.foundedAt !== undefined) {
      updateValues.foundedAt = input.foundedAt ? new Date(input.foundedAt) : null;
    }
    if (input.clubId !== undefined) {
      updateValues.clubId = input.clubId;
    }

    if (Object.keys(updateValues).length === 0) {
      return existingTeam;
    }

    const [updated] = await db
      .update(teams)
      .set(updateValues)
      .where(eq(teams.id, teamId))
      .returning();

    return updated;
  }

  /**
   * Delete a team (Captain or Admin)
   */
  static async deleteTeam(
    teamId: string,
    callingUser: { id: string; role: string; athleteId?: string }
  ) {
    await SocialService.verifyTeamLeadership(teamId, callingUser);

    const [existingTeam] = await db
      .select()
      .from(teams)
      .where(eq(teams.id, teamId))
      .limit(1);

    if (!existingTeam) {
      throw new NotFoundError("Team not found");
    }

    await db.delete(teamMembers).where(eq(teamMembers.teamId, teamId));
    const [deleted] = await db.delete(teams).where(eq(teams.id, teamId)).returning();
    return deleted;
  }

  /**
   * Leave a team as the authenticated athlete
   */
  static async leaveTeam(teamId: string, athleteId: string) {
    const [membership] = await db
      .select()
      .from(teamMembers)
      .where(and(eq(teamMembers.teamId, teamId), eq(teamMembers.athleteId, athleteId)))
      .limit(1);

    if (!membership) {
      throw new NotFoundError("You are not a member of this team");
    }

    if (membership.role === "CAPTAIN") {
      const captains = await db
        .select({ athleteId: teamMembers.athleteId })
        .from(teamMembers)
        .where(and(eq(teamMembers.teamId, teamId), eq(teamMembers.role, "CAPTAIN")));

      if (captains.length <= 1) {
        throw new BadRequestError(
          "Promote another teammate to Captain before leaving, or disband the team."
        );
      }
    }

    const [deleted] = await db
      .delete(teamMembers)
      .where(and(eq(teamMembers.teamId, teamId), eq(teamMembers.athleteId, athleteId)))
      .returning();

    return deleted;
  }

  /**
   * Hydrate member counts, captain counts, and viewer membership flags for a list of teams
   */
  private static async hydrateTeamDirectoryRows(
    rows: Array<{
      id: string;
      name: string;
      description: string | null;
      city?: string | null;
      region?: string | null;
      foundedAt: Date | null;
      clubId: string | null;
      wins?: number | null;
      losses?: number | null;
      draws?: number | null;
      clubWarWins?: number | null;
      clubWarLosses?: number | null;
      clubWarDraws?: number | null;
      createdAt: Date;
      clubName?: string | null;
      clubProvince?: string | null;
      clubCity?: string | null;
      role?: string | null;
      joinedAt?: Date | null;
    }>,
    viewerAthleteId?: string
  ) {
    if (rows.length === 0) return [];

    const teamIds = rows.map((r) => r.id);
    const membershipRows = await db
      .select({
        teamId: teamMembers.teamId,
        athleteId: teamMembers.athleteId,
        role: teamMembers.role,
      })
      .from(teamMembers)
      .innerJoin(athleteProfiles, eq(teamMembers.athleteId, athleteProfiles.id))
      .where(and(inArray(teamMembers.teamId, teamIds), eq(athleteProfiles.isDeleted, false)));

    const statsByTeam = new Map<
      string,
      { memberCount: number; captainCount: number; isMember: boolean; isCaptain: boolean }
    >();

    for (const m of membershipRows) {
      const current = statsByTeam.get(m.teamId) ?? {
        memberCount: 0,
        captainCount: 0,
        isMember: false,
        isCaptain: false,
      };
      current.memberCount += 1;
      if (m.role === "CAPTAIN") {
        current.captainCount += 1;
      }
      if (viewerAthleteId && m.athleteId === viewerAthleteId) {
        current.isMember = true;
        if (m.role === "CAPTAIN") {
          current.isCaptain = true;
        }
      }
      statsByTeam.set(m.teamId, current);
    }

    return rows.map((row) => {
      const stats = statsByTeam.get(row.id) ?? {
        memberCount: 0,
        captainCount: 0,
        isMember: false,
        isCaptain: false,
      };
      const resolvedCity = normalizeOptionalText(row.city) ?? normalizeOptionalText(row.clubCity);
      const resolvedRegion =
        normalizeOptionalText(row.region) ?? normalizeOptionalText(row.clubProvince);
      const affiliatedClub = normalizeOptionalText(row.clubName);
      const isMember = row.role ? true : stats.isMember;
      const isCaptain = row.role ? row.role === "CAPTAIN" : stats.isCaptain;

      return {
        id: row.id,
        name: row.name,
        description: normalizeOptionalText(row.description),
        city: resolvedCity,
        region: resolvedRegion,
        foundedAt: row.foundedAt,
        clubId: row.clubId,
        clubName: affiliatedClub,
        clubCity: normalizeOptionalText(row.clubCity),
        clubProvince: normalizeOptionalText(row.clubProvince),
        affiliatedClub,
        isIndependent: !row.clubId,
        avatarUrl: null,
        memberCount: stats.memberCount,
        captainCount: stats.captainCount,
        wins: Number(row.wins ?? row.clubWarWins ?? 0),
        losses: Number(row.losses ?? row.clubWarLosses ?? 0),
        draws: Number(row.draws ?? row.clubWarDraws ?? 0),
        clubWarWins: Number(row.clubWarWins ?? row.wins ?? 0),
        clubWarLosses: Number(row.clubWarLosses ?? row.losses ?? 0),
        clubWarDraws: Number(row.clubWarDraws ?? row.draws ?? 0),
        isMember,
        isCaptain,
        ...(row.role ? { role: row.role } : {}),
        ...(row.joinedAt ? { joinedAt: row.joinedAt } : {}),
        createdAt: row.createdAt,
      };
    });
  }

  /**
   * List all teams with optional search query and club filter (for directory & sparring invites)
   */
  static async listTeams(filters?: {
    q?: string;
    search?: string;
    clubId?: string;
    limit?: number;
    offset?: number;
    viewerAthleteId?: string;
  }) {
    const limit = Math.min(Math.max(filters?.limit ?? 50, 1), 100);
    const offset = Math.max(filters?.offset ?? 0, 0);
    const queryTerm = (filters?.q ?? filters?.search ?? "").trim();

    const conditions = [];
    if (queryTerm.length > 0) {
      const pattern = `%${queryTerm}%`;
      conditions.push(
        or(
          ilike(teams.name, pattern),
          ilike(teams.city, pattern),
          ilike(teams.region, pattern),
          ilike(teams.description, pattern),
          ilike(athleteClubs.name, pattern),
          ilike(athleteClubs.city, pattern),
          ilike(athleteClubs.province, pattern)
        )
      );
    }
    if (filters?.clubId) {
      conditions.push(eq(teams.clubId, filters.clubId));
    }

    const rows = await db
      .select({
        id: teams.id,
        name: teams.name,
        description: teams.description,
        city: teams.city,
        region: teams.region,
        foundedAt: teams.foundedAt,
        clubId: teams.clubId,
        wins: teams.wins,
        losses: teams.losses,
        draws: teams.draws,
        clubWarWins: teams.clubWarWins,
        clubWarLosses: teams.clubWarLosses,
        clubWarDraws: teams.clubWarDraws,
        createdAt: teams.createdAt,
        clubName: athleteClubs.name,
        clubProvince: athleteClubs.province,
        clubCity: athleteClubs.city,
      })
      .from(teams)
      .leftJoin(athleteClubs, eq(teams.clubId, athleteClubs.id))
      .where(conditions.length > 0 ? and(...conditions) : undefined)
      .orderBy(desc(teams.createdAt))
      .limit(limit)
      .offset(offset);

    return SocialService.hydrateTeamDirectoryRows(rows, filters?.viewerAthleteId);
  }

  /**
   * Discover teams across ArmSphere for Explore Teams and Club Wars scouting
   */
  static async exploreTeams(filters?: {
    q?: string;
    search?: string;
    clubId?: string;
    limit?: number;
    offset?: number;
    viewerAthleteId?: string;
  }) {
    return SocialService.listTeams(filters);
  }

  /**
   * Retrieve team details with club details and hydrated athlete roster (weight + real ELO)
   */
  static async getTeam(teamId: string, viewerAthleteId?: string) {
    // Verify and select team
    const [team] = await db
      .select()
      .from(teams)
      .where(eq(teams.id, teamId))
      .limit(1);

    if (!team) {
      throw new NotFoundError("Team not found");
    }

    // Fetch club details if clubId is set
    let club = null;
    if (team.clubId) {
      const [clubRecord] = await db
        .select()
        .from(athleteClubs)
        .where(eq(athleteClubs.id, team.clubId))
        .limit(1);
      club = clubRecord || null;
    }

    // Fetch members with real athlete profile weight & ELO details
    const rawMembers = await db
      .select({
        athleteId: athleteProfiles.id,
        userId: athleteProfiles.userId,
        displayName: athleteProfiles.displayName,
        userFullName: users.fullName,
        province: athleteProfiles.province,
        city: athleteProfiles.city,
        profilePhoto: athleteProfiles.profilePhoto,
        weightClass: athleteProfiles.weightClass,
        weight: athleteProfiles.weight,
        leftArmElo: athleteProfiles.leftArmElo,
        rightArmElo: athleteProfiles.rightArmElo,
        role: teamMembers.role,
        joinedAt: teamMembers.joinedAt,
      })
      .from(teamMembers)
      .innerJoin(
        athleteProfiles,
        eq(teamMembers.athleteId, athleteProfiles.id)
      )
      .leftJoin(users, eq(athleteProfiles.userId, users.id))
      .where(and(eq(teamMembers.teamId, teamId), eq(athleteProfiles.isDeleted, false)));

    const members = rawMembers
      .map((m) => {
        const displayName =
          normalizeOptionalText(m.displayName) ??
          normalizeOptionalText(m.userFullName) ??
          "Athlete";
        const eloRight = typeof m.rightArmElo === "number" ? m.rightArmElo : null;
        const eloLeft = typeof m.leftArmElo === "number" ? m.leftArmElo : null;
        const weightClass = normalizeOptionalText(m.weightClass);
        const weightKg = parseWeightKg(weightClass, m.weight);

        return {
          athleteId: m.athleteId,
          userId: m.userId,
          displayName,
          fullName: displayName,
          province: normalizeOptionalText(m.province),
          city: normalizeOptionalText(m.city),
          profilePhoto: m.profilePhoto || null,
          avatarUrl: m.profilePhoto || null,
          weightClass,
          weightKg,
          leftArmElo: eloLeft,
          rightArmElo: eloRight,
          eloLeft,
          eloRight,
          role: m.role,
          joinedAt: m.joinedAt,
        };
      })
      .sort((a, b) => {
        if (a.role === "CAPTAIN" && b.role !== "CAPTAIN") return -1;
        if (a.role !== "CAPTAIN" && b.role === "CAPTAIN") return 1;
        return a.displayName.localeCompare(b.displayName);
      });

    const captainCount = members.filter((m) => m.role === "CAPTAIN").length;
    const viewerMembership = viewerAthleteId
      ? members.find((m) => m.athleteId === viewerAthleteId)
      : undefined;

    const resolvedCity = normalizeOptionalText(team.city) ?? normalizeOptionalText(club?.city);
    const resolvedRegion =
      normalizeOptionalText(team.region) ?? normalizeOptionalText(club?.province);
    const affiliatedClub = normalizeOptionalText(club?.name);

    return {
      ...team,
      description: normalizeOptionalText(team.description),
      city: resolvedCity,
      region: resolvedRegion,
      club,
      clubName: affiliatedClub,
      affiliatedClub,
      isIndependent: !team.clubId,
      avatarUrl: null,
      memberCount: members.length,
      captainCount,
      wins: Number(team.wins ?? team.clubWarWins ?? 0),
      losses: Number(team.losses ?? team.clubWarLosses ?? 0),
      draws: Number(team.draws ?? team.clubWarDraws ?? 0),
      clubWarWins: Number(team.clubWarWins ?? team.wins ?? 0),
      clubWarLosses: Number(team.clubWarLosses ?? team.losses ?? 0),
      clubWarDraws: Number(team.clubWarDraws ?? team.draws ?? 0),
      isMember: Boolean(viewerMembership),
      isCaptain: viewerMembership?.role === "CAPTAIN",
      members,
    };
  }

  /**
   * Retrieve all teams the calling user belongs to via their membership
   */
  static async getMyTeams(athleteId: string) {
    const memberships = await db
      .select({
        id: teams.id,
        name: teams.name,
        description: teams.description,
        city: teams.city,
        region: teams.region,
        foundedAt: teams.foundedAt,
        clubId: teams.clubId,
        wins: teams.wins,
        losses: teams.losses,
        draws: teams.draws,
        clubWarWins: teams.clubWarWins,
        clubWarLosses: teams.clubWarLosses,
        clubWarDraws: teams.clubWarDraws,
        createdAt: teams.createdAt,
        role: teamMembers.role,
        joinedAt: teamMembers.joinedAt,
        clubName: athleteClubs.name,
        clubProvince: athleteClubs.province,
        clubCity: athleteClubs.city,
      })
      .from(teamMembers)
      .innerJoin(teams, eq(teamMembers.teamId, teams.id))
      .leftJoin(athleteClubs, eq(teams.clubId, athleteClubs.id))
      .where(eq(teamMembers.athleteId, athleteId))
      .orderBy(desc(teamMembers.joinedAt));

    return SocialService.hydrateTeamDirectoryRows(memberships, athleteId);
  }

  /**
   * Check if a follower is following a target athlete
   */
  static async isFollowing(followerId: string, followingId: string): Promise<boolean> {
    const [record] = await db
      .select({ id: follows.id })
      .from(follows)
      .where(and(eq(follows.followerId, followerId), eq(follows.followingId, followingId)))
      .limit(1);

    return !!record;
  }

  /**
   * Block an athlete
   */
  static async blockAthlete(blockerId: string, blockedId: string) {
    if (blockerId === blockedId) {
      throw new BadRequestError("You cannot block yourself");
    }

    // Verify blocker profile exists and is active
    const [blocker] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.id, blockerId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!blocker) {
      throw new NotFoundError("Blocker profile not found");
    }

    // Verify blocked profile exists and is active
    const [blocked] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.id, blockedId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!blocked) {
      throw new NotFoundError("Target profile to block not found");
    }

    // Check if block record already exists
    const [existing] = await db
      .select()
      .from(blockedUsers)
      .where(and(eq(blockedUsers.blockerId, blockerId), eq(blockedUsers.blockedId, blockedId)))
      .limit(1);

    if (existing) {
      throw new ConflictError("You have already blocked this user");
    }

    // Unfollow automatically in both directions
    await db
      .delete(follows)
      .where(
        and(
          eq(follows.followerId, blockerId),
          eq(follows.followingId, blockedId)
        )
      );
    await db
      .delete(follows)
      .where(
        and(
          eq(follows.followerId, blockedId),
          eq(follows.followingId, blockerId)
        )
      );

    // Create block relationship
    try {
      const [blockRecord] = await db
        .insert(blockedUsers)
        .values({
          blockerId,
          blockedId,
        })
        .returning();

      return blockRecord;
    } catch (err: any) {
      const dbErr = rootDbError(err);
      if (
        dbErr &&
        (dbErr.code === "23505" ||
          (dbErr.message &&
            (dbErr.message.toLowerCase().includes("unique") ||
              dbErr.message.toLowerCase().includes("duplicate"))))
      ) {
        throw new ConflictError("You have already blocked this user");
      }
      throw err;
    }
  }

  /**
   * Unblock an athlete
   */
  static async unblockAthlete(blockerId: string, blockedId: string) {
    const deleted = await db
      .delete(blockedUsers)
      .where(and(eq(blockedUsers.blockerId, blockerId), eq(blockedUsers.blockedId, blockedId)))
      .returning();

    if (deleted.length === 0) {
      throw new NotFoundError("Block relationship not found");
    }

    return deleted[0];
  }

  /**
   * Get blocked users of an athlete
   */
  static async getBlockedUsers(blockerId: string, limit = 50, offset = 0) {
    const results = await db
      .select({
        id: athleteProfiles.id,
        userId: athleteProfiles.userId,
        displayName: athleteProfiles.displayName,
        province: athleteProfiles.province,
        city: athleteProfiles.city,
        profilePhoto: athleteProfiles.profilePhoto,
        gender: athleteProfiles.gender,
        weightClass: athleteProfiles.weightClass,
        blockedAt: blockedUsers.createdAt,
      })
      .from(blockedUsers)
      .innerJoin(
        athleteProfiles,
        eq(blockedUsers.blockedId, athleteProfiles.id)
      )
      .where(and(eq(blockedUsers.blockerId, blockerId), eq(athleteProfiles.isDeleted, false)))
      .limit(limit)
      .offset(offset)
      .orderBy(desc(blockedUsers.createdAt));

    return results;
  }

  /**
   * Check if there is an active block between two users in either direction
   */
  static async hasActiveBlock(userAId: string, userBId: string): Promise<boolean> {
    const [record] = await db
      .select({ id: blockedUsers.id })
      .from(blockedUsers)
      .where(
        and(
          eq(blockedUsers.blockerId, userAId),
          eq(blockedUsers.blockedId, userBId)
        )
      )
      .limit(1);

    if (record) return true;

    const [record2] = await db
      .select({ id: blockedUsers.id })
      .from(blockedUsers)
      .where(
        and(
          eq(blockedUsers.blockerId, userBId),
          eq(blockedUsers.blockedId, userAId)
        )
      )
      .limit(1);

    return !!record2;
  }
}
