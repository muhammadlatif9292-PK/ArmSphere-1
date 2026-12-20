import { db } from "../config/db.js";
import {
  teams,
  teamMembers,
  teamChallenges,
  teamChallengeBouts,
  athleteProfiles,
  athleteClubs,
  users,
  refereeCertifications,
  organizations,
  notifications,
} from "@armsphere/db-schema";
import { eq, and, or, desc, asc, inArray } from "drizzle-orm";
import {
  BadRequestError,
  ForbiddenError,
  NotFoundError,
  ConflictError,
  logger,
} from "@armsphere/core";
import { MessagingService } from "./messaging.js";

export type ClubWarMode = "FRIENDLY" | "OFFICIAL_RATED";
export type ClubWarStatus =
  | "PENDING_MIRROR"
  | "COUNTER_PROPOSED"
  | "LINEUP_LOCKED"
  | "SCHEDULE_PROPOSED"
  | "SCHEDULED"
  | "IN_PROGRESS"
  | "SCORECARD_PENDING"
  | "COMPLETED"
  | "DECLINED"
  | "CANCELLED";

export type RefereeInviteStatus = "NONE" | "INVITED" | "ACCEPTED" | "DECLINED";
export type BoutReadiness = "PENDING" | "READY" | "UNAVAILABLE";
export type BoutStatus = "NOMINATED" | "MATCHED" | "READY" | "COMPLETED" | "DROPPED";

export interface CreateTeamChallengeInput {
  challengerTeamId: string;
  opponentTeamId: string;
  mode?: ClubWarMode;
  bouts: Array<{
    boutOrder?: number;
    arm: "RIGHT" | "LEFT" | "right" | "left";
    challengerAthleteId: string;
    weightCategory?: string | null;
  }>;
  refereeUserId?: string | null;
  proposedScheduledAt?: string | Date | null;
  proposedVenue?: string | null;
  proposedCity?: string | null;
  notes?: string | null;
}

export interface MirrorMatchAssignmentInput {
  assignments: Array<{
    boutId: string;
    opponentAthleteId: string;
  }>;
  acceptProposedSchedule?: boolean;
}

export interface CounterEditChallengeInput {
  dropBoutIds?: string[];
  updates?: Array<{
    boutId: string;
    arm?: "RIGHT" | "LEFT" | "right" | "left";
    weightCategory?: string;
    challengerAthleteId?: string;
    opponentAthleteId?: string | null;
  }>;
  addBouts?: Array<{
    arm: "RIGHT" | "LEFT" | "right" | "left";
    weightCategory?: string;
    challengerAthleteId: string;
    opponentAthleteId?: string | null;
  }>;
  notes?: string | null;
}

export interface ApproveCounterInput {
  assignments?: Array<{
    boutId: string;
    challengerAthleteId?: string;
    opponentAthleteId?: string;
  }>;
}

export interface FriendlyScorecardInput {
  results: Array<{
    boutId: string;
    winnerSide?: "CHALLENGER" | "OPPONENT" | "challenger" | "opponent";
    winnerAthleteId?: string;
    scoreChallenger?: number;
    scoreOpponent?: number;
  }>;
}

export class TeamChallengeService {
  /**
   * Resolve an incoming identifier (which may be either an athlete_profiles.id or users.id)
   * to the canonical athlete_profiles record.
   */
  static async resolveAthleteProfile(idOrUserId: string) {
    const allProfiles = await db.select().from(athleteProfiles);
    const profile = allProfiles.find(
      (p: any) =>
        !p.isDeleted && (p.id === idOrUserId || p.userId === idOrUserId)
    );
    return profile || null;
  }

  /**
   * Resolve an incoming identifier (which may be either users.id or athlete_profiles.id)
   * to the canonical users.id.
   */
  static async resolveUserId(idOrAthleteId: string): Promise<string | null> {
    const [u] = await db
      .select()
      .from(users)
      .where(eq(users.id, idOrAthleteId))
      .limit(1);
    if (u) return u.id;

    const profile = await TeamChallengeService.resolveAthleteProfile(idOrAthleteId);
    return profile?.userId || null;
  }

  /**
   * Fetch all active members and captains of a team with both athleteId and userId.
   */
  static async getTeamRosterMembership(teamId: string) {
    const rawMembers = await db
      .select()
      .from(teamMembers)
      .where(eq(teamMembers.teamId, teamId));
    const allProfiles = await db.select().from(athleteProfiles);

    const members = rawMembers
      .map((m: any) => {
        const profile = allProfiles.find(
          (p: any) =>
            !p.isDeleted && (p.id === m.athleteId || p.userId === m.athleteId)
        );
        if (!profile) return null;
        return {
          membershipId: m.id,
          teamId: m.teamId,
          athleteId: profile.id,
          userId: profile.userId,
          displayName: profile.displayName,
          role: String(m.role || "MEMBER").toUpperCase(),
        };
      })
      .filter(Boolean) as Array<{
      membershipId: string;
      teamId: string;
      athleteId: string;
      userId: string;
      displayName: string;
      role: string;
    }>;

    const captains = members.filter((m) => m.role === "CAPTAIN");
    return {
      members,
      captains,
      memberAthleteIds: members.map((m) => m.athleteId),
      memberUserIds: members.map((m) => m.userId),
      captainAthleteIds: captains.map((c) => c.athleteId),
      captainUserIds: captains.map((c) => c.userId),
    };
  }

  /**
   * Check whether a given userId (or athleteId) is an active CAPTAIN of teamId.
   */
  static async isUserTeamCaptain(userId: string, teamId: string): Promise<boolean> {
    const roster = await TeamChallengeService.getTeamRosterMembership(teamId);
    return (
      roster.captainUserIds.includes(userId) ||
      roster.captainAthleteIds.includes(userId)
    );
  }

  /**
   * Check whether a given userId or athleteId is an active member (or captain) of teamId.
   */
  static async isMemberOfTeam(idOrUserId: string, teamId: string): Promise<boolean> {
    const roster = await TeamChallengeService.getTeamRosterMembership(teamId);
    return (
      roster.memberAthleteIds.includes(idOrUserId) ||
      roster.memberUserIds.includes(idOrUserId)
    );
  }

  /**
   * Assert that callerUserId is an active CAPTAIN of teamId (throws 403 Forbidden otherwise).
   */
  static async assertTeamCaptain(callerUserId: string, teamId: string, actionLabel = "perform this Club War captain action") {
    const isCaptain = await TeamChallengeService.isUserTeamCaptain(callerUserId, teamId);
    if (!isCaptain) {
      throw new ForbiddenError(`Only an active Team Captain may ${actionLabel}.`);
    }
  }

  /**
   * Assert that callerUserId is an active CAPTAIN of either challengerTeamId or opponentTeamId.
   * Returns which side(s) the caller captains and their resolved captainTeamId.
   */
  static async assertEitherTeamCaptain(
    callerUserId: string,
    challengerTeamId: string,
    opponentTeamId: string,
    preferredSide?: "CHALLENGER" | "OPPONENT"
  ): Promise<{
    isChallengerCaptain: boolean;
    isOpponentCaptain: boolean;
    callerTeamId: string;
    callerSide: "CHALLENGER" | "OPPONENT";
    opposingTeamId: string;
  }> {
    const [isChallengerCaptain, isOpponentCaptain] = await Promise.all([
      TeamChallengeService.isUserTeamCaptain(callerUserId, challengerTeamId),
      TeamChallengeService.isUserTeamCaptain(callerUserId, opponentTeamId),
    ]);

    if (!isChallengerCaptain && !isOpponentCaptain) {
      throw new ForbiddenError(
        "Only an active Captain of the Challenger or Opponent team is authorized for this Club War action."
      );
    }

    if (preferredSide === "OPPONENT" && isOpponentCaptain) {
      return {
        isChallengerCaptain,
        isOpponentCaptain,
        callerTeamId: opponentTeamId,
        callerSide: "OPPONENT",
        opposingTeamId: challengerTeamId,
      };
    }

    if (preferredSide === "CHALLENGER" && isChallengerCaptain) {
      return {
        isChallengerCaptain,
        isOpponentCaptain,
        callerTeamId: challengerTeamId,
        callerSide: "CHALLENGER",
        opposingTeamId: opponentTeamId,
      };
    }

    const callerSide = isChallengerCaptain ? "CHALLENGER" : "OPPONENT";
    const callerTeamId = isChallengerCaptain ? challengerTeamId : opponentTeamId;
    const opposingTeamId = isChallengerCaptain ? opponentTeamId : challengerTeamId;

    return {
      isChallengerCaptain,
      isOpponentCaptain,
      callerTeamId,
      callerSide,
      opposingTeamId,
    };
  }

  /**
   * Helper to send in-app notifications to multiple user IDs (deduplicated).
   */
  static async notifyUsers(
    userIds: string[],
    payload: {
      title: string;
      content: string;
      category?: string;
      priority?: string;
      metadata?: Record<string, any>;
    },
    excludeUserId?: string
  ) {
    const uniqueUserIds = Array.from(
      new Set(userIds.filter((uid) => Boolean(uid) && uid !== excludeUserId))
    );
    if (uniqueUserIds.length === 0) return;

    for (const uid of uniqueUserIds) {
      try {
        await db.insert(notifications).values({
          userId: uid,
          title: payload.title,
          content: payload.content,
          priority: payload.priority || "HIGH",
          category: payload.category || "TEAM_CHALLENGE",
          status: "UNREAD",
          metadata: payload.metadata || {},
          deliveryReceipts: { in_app: "DELIVERED" },
          retryCount: 0,
          maxRetries: 3,
        });
      } catch (err) {
        logger.warn({ err, userId: uid }, "Non-fatal warning inserting Club War notification");
      }
    }
  }

  /**
   * Verify that a referee holds an ACTIVE, unexpired certification issued by a real organization,
   * and enforce the Self-Officiation Guard against challengerTeamId and opponentTeamId.
   */
  static async validateCertifiedRefereeForChallenge(
    rawRefereeId: string,
    challengerTeamId: string,
    opponentTeamId: string
  ): Promise<{
    userId: string;
    certificationId: string;
    certificationLevel: string;
    issuingOrganizationId: string | null;
    issuingOrganizationName: string;
  }> {
    const refereeUserId = await TeamChallengeService.resolveUserId(rawRefereeId);
    if (!refereeUserId) {
      throw new NotFoundError("Referee user account not found.");
    }

    // 1. Self-Officiation Guard: Referee cannot be an active member or captain of EITHER competing team
    const [inChallengerTeam, inOpponentTeam] = await Promise.all([
      TeamChallengeService.isMemberOfTeam(refereeUserId, challengerTeamId),
      TeamChallengeService.isMemberOfTeam(refereeUserId, opponentTeamId),
    ]);

    if (inChallengerTeam || inOpponentTeam) {
      throw new ForbiddenError(
        "Self-officiation is prohibited: a member or captain of either competing team cannot officiate an Official Rated Club War."
      );
    }

    // 2. Real Organization Certification check (Run 1 invariant)
    const certs = await db
      .select()
      .from(refereeCertifications)
      .where(eq(refereeCertifications.userId, refereeUserId));
    const allOrgs = await db.select().from(organizations);

    const nowMs = Date.now();
    const activeValidCerts = certs
      .filter((c: any) => {
        if (String(c.status || "").toUpperCase() !== "ACTIVE") return false;
        if (c.expiresAt && new Date(c.expiresAt).getTime() <= nowMs) return false;
        return true;
      })
      .map((c: any) => {
        const org = c.issuingOrganizationId
          ? allOrgs.find((o: any) => o.id === c.issuingOrganizationId)
          : null;
        const orgName = String(
          org?.name || c.issuingBody || ""
        ).trim();
        return {
          ...c,
          resolvedOrgName: orgName,
        };
      })
      .filter((c: any) => {
        const nameLower = c.resolvedOrgName.toLowerCase();
        return (
          nameLower.length > 0 &&
          nameLower !== "self" &&
          nameLower !== "none" &&
          nameLower !== "unverified"
        );
      });

    if (activeValidCerts.length === 0) {
      throw new BadRequestError(
        "The selected referee does not hold an active, unexpired certification issued by an official organization."
      );
    }

    const bestCert = activeValidCerts[0];
    return {
      userId: refereeUserId,
      certificationId: bestCert.id,
      certificationLevel: bestCert.certificationLevel,
      issuingOrganizationId: bestCert.issuingOrganizationId || null,
      issuingOrganizationName: bestCert.resolvedOrgName,
    };
  }

  /**
   * Search and list certified referees eligible for Official Rated Club Wars.
   * Excludes any referee who is a member/captain of excluded teams or the specified challenge's teams.
   */
  static async listCertifiedReferees(options?: {
    q?: string;
    challengeId?: string;
    excludeTeamIds?: string[];
  }) {
    const excludeTeamSet = new Set<string>(options?.excludeTeamIds || []);

    if (options?.challengeId) {
      const [challenge] = await db
        .select()
        .from(teamChallenges)
        .where(eq(teamChallenges.id, options.challengeId))
        .limit(1);
      if (challenge) {
        excludeTeamSet.add(challenge.challengerTeamId);
        excludeTeamSet.add(challenge.opponentTeamId);
      }
    }

    const excludedUserIds = new Set<string>();
    for (const teamId of excludeTeamSet) {
      const roster = await TeamChallengeService.getTeamRosterMembership(teamId);
      for (const uid of roster.memberUserIds) {
        excludedUserIds.add(uid);
      }
    }

    const [allCerts, allOrgs, allUsers, allProfiles] = await Promise.all([
      db.select().from(refereeCertifications),
      db.select().from(organizations),
      db.select().from(users),
      db.select().from(athleteProfiles),
    ]);

    const nowMs = Date.now();
    const queryLower = (options?.q || "").trim().toLowerCase();

    const refMap = new Map<string, any>();

    for (const cert of allCerts) {
      if (String(cert.status || "").toUpperCase() !== "ACTIVE") continue;
      if (cert.expiresAt && new Date(cert.expiresAt).getTime() <= nowMs) continue;
      if (excludedUserIds.has(cert.userId)) continue;

      const org = cert.issuingOrganizationId
        ? allOrgs.find((o: any) => o.id === cert.issuingOrganizationId)
        : null;
      const issuingOrganizationName = String(
        org?.name || cert.issuingBody || ""
      ).trim();

      const orgLower = issuingOrganizationName.toLowerCase();
      if (
        !issuingOrganizationName ||
        orgLower === "self" ||
        orgLower === "none" ||
        orgLower === "unverified"
      ) {
        continue;
      }

      const user = allUsers.find((u: any) => u.id === cert.userId);
      if (!user) continue;
      const profile = allProfiles.find(
        (p: any) => !p.isDeleted && p.userId === cert.userId
      );

      const displayName =
        profile?.displayName || user.fullName || user.username || "Certified Referee";
      const city = profile?.city || org?.city || null;
      const province =
        profile?.province || (user as any).province || org?.province || null;

      if (queryLower.length > 0) {
        const haystack = [
          displayName,
          user.fullName,
          user.username,
          issuingOrganizationName,
          cert.certificationLevel,
          city,
          province,
        ]
          .filter(Boolean)
          .join(" ")
          .toLowerCase();
        if (!haystack.includes(queryLower)) continue;
      }

      if (!refMap.has(cert.userId)) {
        refMap.set(cert.userId, {
          userId: user.id,
          athleteId: profile?.id || null,
          displayName,
          fullName: user.fullName || displayName,
          username: user.username,
          avatarUrl: profile?.profilePhoto || null,
          city,
          province,
          certificationId: cert.id,
          certificationLevel: cert.certificationLevel,
          issuingOrganizationId: cert.issuingOrganizationId || null,
          issuingOrganizationName,
          issuedAt: cert.issuedAt,
          expiresAt: cert.expiresAt || null,
        });
      }
    }

    return Array.from(refMap.values());
  }

  /**
   * Build the full hydrated Fight Card DTO for a single Club War challenge.
   */
  static async hydrateChallenge(challengeRecord: any, viewerUserId?: string) {
    const [
      allTeams,
      allClubs,
      allBouts,
      allProfiles,
      allUsers,
      allCerts,
      allOrgs,
      challengerRoster,
      opponentRoster,
    ] = await Promise.all([
      db.select().from(teams),
      db.select().from(athleteClubs),
      db
        .select()
        .from(teamChallengeBouts)
        .where(eq(teamChallengeBouts.challengeId, challengeRecord.id))
        .orderBy(asc(teamChallengeBouts.boutOrder)),
      db.select().from(athleteProfiles),
      db.select().from(users),
      db.select().from(refereeCertifications),
      db.select().from(organizations),
      TeamChallengeService.getTeamRosterMembership(challengeRecord.challengerTeamId),
      TeamChallengeService.getTeamRosterMembership(challengeRecord.opponentTeamId),
    ]);

    const challengerTeamRaw = allTeams.find(
      (t: any) => t.id === challengeRecord.challengerTeamId
    );
    const opponentTeamRaw = allTeams.find(
      (t: any) => t.id === challengeRecord.opponentTeamId
    );

    const buildTeamSummary = (teamRaw: any, roster: any) => {
      if (!teamRaw) return null;
      const club = teamRaw.clubId
        ? allClubs.find((c: any) => c.id === teamRaw.clubId)
        : null;
      return {
        id: teamRaw.id,
        name: teamRaw.name,
        description: teamRaw.description || null,
        city: teamRaw.city || club?.city || null,
        region: teamRaw.region || club?.province || null,
        clubId: teamRaw.clubId || null,
        clubName: club?.name || null,
        wins: Number(teamRaw.wins ?? teamRaw.clubWarWins ?? 0),
        losses: Number(teamRaw.losses ?? teamRaw.clubWarLosses ?? 0),
        draws: Number(teamRaw.draws ?? teamRaw.clubWarDraws ?? 0),
        clubWarWins: Number(teamRaw.clubWarWins ?? teamRaw.wins ?? 0),
        clubWarLosses: Number(teamRaw.clubWarLosses ?? teamRaw.losses ?? 0),
        clubWarDraws: Number(teamRaw.clubWarDraws ?? teamRaw.draws ?? 0),
        memberCount: roster.members.length,
        captainCount: roster.captains.length,
        captainUserIds: roster.captainUserIds,
        captainAthleteIds: roster.captainAthleteIds,
      };
    };

    const challengerTeam = buildTeamSummary(challengerTeamRaw, challengerRoster);
    const opponentTeam = buildTeamSummary(opponentTeamRaw, opponentRoster);

    const isChallengerCaptain = Boolean(
      viewerUserId &&
        (challengerRoster.captainUserIds.includes(viewerUserId) ||
          challengerRoster.captainAthleteIds.includes(viewerUserId))
    );
    const isOpponentCaptain = Boolean(
      viewerUserId &&
        (opponentRoster.captainUserIds.includes(viewerUserId) ||
          opponentRoster.captainAthleteIds.includes(viewerUserId))
    );
    const isAssignedReferee = Boolean(
      viewerUserId && challengeRecord.refereeUserId === viewerUserId
    );
    const canViewOfficialQr =
      isAssignedReferee || isChallengerCaptain || isOpponentCaptain;

    // Referee Hydration
    let refereeDto: any = null;
    if (challengeRecord.refereeUserId) {
      const refUser = allUsers.find(
        (u: any) => u.id === challengeRecord.refereeUserId
      );
      const refProfile = allProfiles.find(
        (p: any) => !p.isDeleted && p.userId === challengeRecord.refereeUserId
      );
      const refCerts = allCerts.filter(
        (c: any) =>
          c.userId === challengeRecord.refereeUserId &&
          String(c.status || "").toUpperCase() === "ACTIVE"
      );
      const bestCert = refCerts[0] || null;
      const org = bestCert?.issuingOrganizationId
        ? allOrgs.find((o: any) => o.id === bestCert.issuingOrganizationId)
        : null;
      const issuerType = bestCert?.issuerType
        ? String(bestCert.issuerType).toUpperCase()
        : bestCert?.issuingOrganizationId
        ? "ORGANIZATION"
        : bestCert?.issuingTeamId
        ? "TEAM"
        : "ARMSPHERE";
      const issuingOrganizationName =
        org?.name ||
        bestCert?.issuingBody ||
        (issuerType === "ARMSPHERE" ? "ArmSphere" : "Certified Issuer");
      const issuerAbbreviation = org?.abbreviation || null;
      const badgeLabel =
        issuerType === "ARMSPHERE"
          ? "Certified by ArmSphere"
          : `Certified by ${issuerAbbreviation || issuingOrganizationName}`;

      refereeDto = {
        userId: challengeRecord.refereeUserId,
        athleteId: refProfile?.id || null,
        displayName:
          refProfile?.displayName ||
          refUser?.fullName ||
          refUser?.username ||
          "Certified Referee",
        fullName: refUser?.fullName || refProfile?.displayName || "Certified Referee",
        username: refUser?.username || null,
        avatarUrl: refProfile?.profilePhoto || null,
        certificationLevel: bestCert?.certificationLevel || "Certified Referee",
        issuerType,
        issuingOrganizationId: bestCert?.issuingOrganizationId || null,
        issuingOrganizationName,
        issuerDisplayName: issuingOrganizationName,
        issuerAbbreviation,
        badgeLabel,
        status: challengeRecord.refereeStatus || "NONE",
      };
    }

    const myNominatedBoutIds: string[] = [];

    const hydrateBoutAthlete = (
      athleteProfileId: string | null | undefined,
      arm: string,
      readiness: string,
      qrVerified: boolean
    ) => {
      if (!athleteProfileId) return null;
      const profile = allProfiles.find(
        (p: any) => p.id === athleteProfileId || p.userId === athleteProfileId
      );
      if (!profile) return null;
      const user = allUsers.find((u: any) => u.id === profile.userId);

      const armUpper = String(arm || "RIGHT").toUpperCase();
      const eloRight = Number(profile.rightArmElo ?? 1000);
      const eloLeft = Number(profile.leftArmElo ?? 1000);
      const activeArmElo = armUpper === "LEFT" ? eloLeft : eloRight;
      const weightVal =
        profile.weight !== null && profile.weight !== undefined
          ? Number(profile.weight)
          : null;

      const isSelf = Boolean(
        viewerUserId &&
          (profile.userId === viewerUserId || profile.id === viewerUserId)
      );
      const canonicalQr =
        (user as any)?.profileQrCode ||
        (profile as any)?.profileQrCode ||
        `ARMSPHERE-ATHLETE-QR:${profile.userId}`;

      return {
        id: profile.id,
        athleteId: profile.id,
        userId: profile.userId,
        displayName: profile.displayName || user?.fullName || "Athlete",
        avatarUrl: profile.profilePhoto || null,
        weightKg: weightVal !== null && !Number.isNaN(weightVal) ? weightVal : null,
        weightClass: profile.weightClass || null,
        eloRight,
        eloLeft,
        activeArmElo,
        readiness: readiness || "PENDING",
        qrVerified: Boolean(qrVerified),
        ...(canViewOfficialQr || isSelf ? { profileQrCode: canonicalQr } : {}),
      };
    };

    const hydratedBouts = allBouts.map((bout: any) => {
      const challengerAthlete = hydrateBoutAthlete(
        bout.challengerAthleteId,
        bout.arm,
        bout.challengerReadiness,
        bout.challengerQrVerified
      );
      const opponentAthlete = hydrateBoutAthlete(
        bout.opponentAthleteId,
        bout.arm,
        bout.opponentReadiness,
        bout.opponentQrVerified
      );

      if (
        viewerUserId &&
        (challengerAthlete?.userId === viewerUserId ||
          challengerAthlete?.athleteId === viewerUserId ||
          opponentAthlete?.userId === viewerUserId ||
          opponentAthlete?.athleteId === viewerUserId)
      ) {
        myNominatedBoutIds.push(bout.id);
      }

      return {
        id: bout.id,
        challengeId: bout.challengeId,
        boutOrder: bout.boutOrder,
        arm: bout.arm,
        weightCategory: bout.weightCategory || "Open",
        challengerAthleteId: bout.challengerAthleteId,
        opponentAthleteId: bout.opponentAthleteId || null,
        challengerReadiness: bout.challengerReadiness || "PENDING",
        opponentReadiness: bout.opponentReadiness || "PENDING",
        challengerQrVerified: Boolean(bout.challengerQrVerified),
        opponentQrVerified: Boolean(bout.opponentQrVerified),
        status: bout.status || "NOMINATED",
        winnerSide: bout.winnerSide || null,
        winnerAthleteId: bout.winnerAthleteId || null,
        scoreChallenger:
          bout.scoreChallenger !== null && bout.scoreChallenger !== undefined
            ? Number(bout.scoreChallenger)
            : null,
        scoreOpponent:
          bout.scoreOpponent !== null && bout.scoreOpponent !== undefined
            ? Number(bout.scoreOpponent)
            : null,
        matchId: bout.matchId || null,
        challengerAthlete,
        opponentAthlete,
        createdAt: bout.createdAt,
        updatedAt: bout.updatedAt,
      };
    });

    const activeBouts = hydratedBouts.filter((b) => b.status !== "DROPPED");
    const completedBoutsCount = activeBouts.filter(
      (b) => b.status === "COMPLETED"
    ).length;

    const myTeamSide = isChallengerCaptain
      ? "CHALLENGER"
      : isOpponentCaptain
      ? "OPPONENT"
      : challengerRoster.memberUserIds.includes(viewerUserId || "")
      ? "CHALLENGER"
      : opponentRoster.memberUserIds.includes(viewerUserId || "")
      ? "OPPONENT"
      : null;

    return {
      ...challengeRecord,
      challengerTeam,
      opponentTeam,
      referee: refereeDto,
      bouts: hydratedBouts,
      activeBoutCount: activeBouts.length,
      completedBoutCount: completedBoutsCount,
      myRole: {
        isChallengerCaptain,
        isOpponentCaptain,
        isCaptain: isChallengerCaptain || isOpponentCaptain,
        myTeamSide,
        myCaptainTeamId: isChallengerCaptain
          ? challengeRecord.challengerTeamId
          : isOpponentCaptain
          ? challengeRecord.opponentTeamId
          : null,
        isAssignedReferee,
        myNominatedBoutIds,
      },
    };
  }

  /**
   * 1. Create a Club War Challenge & Nominate Unlimited Bouts
   */
  static async createChallenge(callerUserId: string, input: CreateTeamChallengeInput) {
    if (input.challengerTeamId === input.opponentTeamId) {
      throw new BadRequestError("A team cannot dispatch a Club War challenge against itself.");
    }

    const [challengerTeam] = await db
      .select()
      .from(teams)
      .where(eq(teams.id, input.challengerTeamId))
      .limit(1);
    const [opponentTeam] = await db
      .select()
      .from(teams)
      .where(eq(teams.id, input.opponentTeamId))
      .limit(1);

    if (!challengerTeam) {
      throw new NotFoundError("Challenger team not found.");
    }
    if (!opponentTeam) {
      throw new NotFoundError("Opponent team not found.");
    }

    await TeamChallengeService.assertTeamCaptain(
      callerUserId,
      input.challengerTeamId,
      "create a Club War challenge for this team"
    );

    if (!Array.isArray(input.bouts) || input.bouts.length < 1) {
      throw new BadRequestError("At least 1 nominated bout is required to create a Club War.");
    }

    const mode: ClubWarMode =
      String(input.mode || "FRIENDLY").toUpperCase() === "OFFICIAL_RATED"
        ? "OFFICIAL_RATED"
        : "FRIENDLY";

    // Validate every nominated challenger puller is an active member of challengerTeamId
    const challengerRoster = await TeamChallengeService.getTeamRosterMembership(
      input.challengerTeamId
    );
    const resolvedBouts: Array<{
      boutOrder: number;
      arm: "RIGHT" | "LEFT";
      weightCategory: string;
      challengerAthleteId: string;
      challengerUserId: string;
    }> = [];

    for (let i = 0; i < input.bouts.length; i++) {
      const rawBout = input.bouts[i];
      const profile = await TeamChallengeService.resolveAthleteProfile(
        rawBout.challengerAthleteId
      );
      if (!profile || !challengerRoster.memberAthleteIds.includes(profile.id)) {
        throw new BadRequestError(
          `Nominated athlete on Bout #${i + 1} is not an active member of ${challengerTeam.name}.`
        );
      }

      const armUpper =
        String(rawBout.arm || "RIGHT").toUpperCase() === "LEFT" ? "LEFT" : "RIGHT";
      const weightCategory =
        (rawBout.weightCategory && String(rawBout.weightCategory).trim()) ||
        profile.weightClass ||
        "Open";

      resolvedBouts.push({
        boutOrder: rawBout.boutOrder ?? i + 1,
        arm: armUpper,
        weightCategory,
        challengerAthleteId: profile.id,
        challengerUserId: profile.userId,
      });
    }

    // If OFFICIAL_RATED and refereeUserId is provided at creation, validate certification & self-officiation guard
    let resolvedRefereeUserId: string | null = null;
    let refereeStatus: RefereeInviteStatus = "NONE";
    if (mode === "OFFICIAL_RATED" && input.refereeUserId) {
      const certInfo = await TeamChallengeService.validateCertifiedRefereeForChallenge(
        input.refereeUserId,
        input.challengerTeamId,
        input.opponentTeamId
      );
      resolvedRefereeUserId = certInfo.userId;
      refereeStatus = "INVITED";
    }

    const proposedScheduledAt = input.proposedScheduledAt
      ? new Date(input.proposedScheduledAt)
      : null;
    const hasInitialSchedule = Boolean(
      proposedScheduledAt || input.proposedVenue || input.proposedCity
    );

    const [createdChallenge] = await db
      .insert(teamChallenges)
      .values({
        challengerTeamId: input.challengerTeamId,
        opponentTeamId: input.opponentTeamId,
        mode,
        status: "PENDING_MIRROR",
        createdByUserId: callerUserId,
        refereeUserId: resolvedRefereeUserId,
        refereeStatus,
        proposedScheduledAt,
        proposedVenue: input.proposedVenue?.trim() || null,
        proposedCity: input.proposedCity?.trim() || null,
        scheduleProposedByTeamId: hasInitialSchedule ? input.challengerTeamId : null,
        scheduleConfirmedByChallenger: hasInitialSchedule,
        scheduleConfirmedByOpponent: false,
        challengerScore: 0,
        opponentScore: 0,
        notes: input.notes?.trim() || null,
      })
      .returning();

    for (const bout of resolvedBouts) {
      await db.insert(teamChallengeBouts).values({
        challengeId: createdChallenge.id,
        boutOrder: bout.boutOrder,
        arm: bout.arm,
        weightCategory: bout.weightCategory,
        challengerAthleteId: bout.challengerAthleteId,
        challengerReadiness: "PENDING",
        opponentReadiness: "PENDING",
        status: "NOMINATED",
      });
    }

    // Notify all opponent team captains
    const opponentRoster = await TeamChallengeService.getTeamRosterMembership(
      input.opponentTeamId
    );
    await TeamChallengeService.notifyUsers(
      opponentRoster.captainUserIds,
      {
        title: "Incoming Club War Challenge",
        content: `${challengerTeam.name} has dispatched a ${
          mode === "OFFICIAL_RATED" ? "Rated Official" : "Friendly"
        } Club War (${resolvedBouts.length} bouts) to ${opponentTeam.name}. Mirror-match your pullers to lock the fight card.`,
        category: "TEAM_CHALLENGE",
        metadata: {
          challengeId: createdChallenge.id,
          challengerTeamId: challengerTeam.id,
          challengerTeamName: challengerTeam.name,
          opponentTeamId: opponentTeam.id,
          opponentTeamName: opponentTeam.name,
          mode,
          boutCount: resolvedBouts.length,
        },
      },
      callerUserId
    );

    // Notify nominated challenger teammates
    await TeamChallengeService.notifyUsers(
      resolvedBouts.map((b) => b.challengerUserId),
      {
        title: "Nominated for Club War",
        content: `Your captain nominated you on the ${challengerTeam.name} vs ${opponentTeam.name} Club War fight card. Confirm your bout readiness.`,
        category: "TEAM_CHALLENGE",
        metadata: {
          challengeId: createdChallenge.id,
          teamId: challengerTeam.id,
        },
      },
      callerUserId
    );

    // Notify invited referee if supplied at creation
    if (resolvedRefereeUserId) {
      await TeamChallengeService.notifyUsers(
        [resolvedRefereeUserId],
        {
          title: "Official Club War Referee Invite",
          content: `You have been invited to officiate the Official Rated Club War between ${challengerTeam.name} and ${opponentTeam.name} (${resolvedBouts.length} bouts).`,
          category: "REFEREE_ASSIGNMENT",
          metadata: {
            challengeId: createdChallenge.id,
            challengerTeamName: challengerTeam.name,
            opponentTeamName: opponentTeam.name,
            mode,
          },
        },
        callerUserId
      );
    }

    return await TeamChallengeService.hydrateChallenge(createdChallenge, callerUserId);
  }

  /**
   * 2. Fetch Single Hydrated Challenge
   */
  static async getChallengeById(challengeId: string, viewerUserId?: string) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    return await TeamChallengeService.hydrateChallenge(challenge, viewerUserId);
  }

  /**
   * 2b. List Challenges for a Team (or across caller's teams)
   */
  static async listTeamChallenges(
    teamId: string,
    viewerUserId?: string,
    statusFilter?: string
  ) {
    const allChallenges = await db
      .select()
      .from(teamChallenges)
      .where(
        or(
          eq(teamChallenges.challengerTeamId, teamId),
          eq(teamChallenges.opponentTeamId, teamId)
        )
      )
      .orderBy(desc(teamChallenges.createdAt));

    const filtered = statusFilter
      ? allChallenges.filter(
          (c: any) =>
            String(c.status || "").toUpperCase() === statusFilter.toUpperCase()
        )
      : allChallenges;

    return await Promise.all(
      filtered.map((c: any) =>
        TeamChallengeService.hydrateChallenge(c, viewerUserId)
      )
    );
  }

  /**
   * List all challenges relevant to the authenticated user (their teams + referee invites)
   */
  static async listMyChallenges(viewerUserId: string, filters?: { teamId?: string; status?: string }) {
    if (filters?.teamId) {
      return await TeamChallengeService.listTeamChallenges(
        filters.teamId,
        viewerUserId,
        filters.status
      );
    }

    const profile = await TeamChallengeService.resolveAthleteProfile(viewerUserId);
    const myTeamIds = new Set<string>();
    if (profile) {
      const memberships = await db
        .select()
        .from(teamMembers)
        .where(eq(teamMembers.athleteId, profile.id));
      for (const m of memberships) {
        myTeamIds.add(m.teamId);
      }
    }

    const allChallenges = await db
      .select()
      .from(teamChallenges)
      .orderBy(desc(teamChallenges.createdAt));

    const relevant = allChallenges.filter((c: any) => {
      if (filters?.status && String(c.status).toUpperCase() !== filters.status.toUpperCase()) {
        return false;
      }
      return (
        myTeamIds.has(c.challengerTeamId) ||
        myTeamIds.has(c.opponentTeamId) ||
        c.refereeUserId === viewerUserId ||
        c.createdByUserId === viewerUserId
      );
    });

    return await Promise.all(
      relevant.map((c: any) =>
        TeamChallengeService.hydrateChallenge(c, viewerUserId)
      )
    );
  }

  /**
   * 3. Opponent Captain Mirror Matching (POST /api/team-challenges/:id/mirror-match)
   */
  static async mirrorMatchLineup(
    challengeId: string,
    callerUserId: string,
    input: MirrorMatchAssignmentInput
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    await TeamChallengeService.assertTeamCaptain(
      callerUserId,
      challenge.opponentTeamId,
      "mirror-match the opponent lineup"
    );

    if (
      !["PENDING_MIRROR", "COUNTER_PROPOSED", "LINEUP_LOCKED"].includes(
        challenge.status
      )
    ) {
      throw new ConflictError(
        `Cannot mirror-match lineup while challenge status is ${challenge.status}.`
      );
    }

    const existingBouts = await db
      .select()
      .from(teamChallengeBouts)
      .where(eq(teamChallengeBouts.challengeId, challengeId))
      .orderBy(asc(teamChallengeBouts.boutOrder));

    const activeBouts = existingBouts.filter((b: any) => b.status !== "DROPPED");
    if (activeBouts.length === 0) {
      throw new BadRequestError("No active bouts exist on this fight card.");
    }

    const opponentRoster = await TeamChallengeService.getTeamRosterMembership(
      challenge.opponentTeamId
    );
    const assignmentMap = new Map<string, string>();
    for (const item of input.assignments || []) {
      assignmentMap.set(item.boutId, item.opponentAthleteId);
    }

    const nominatedOpponentUserIds: string[] = [];
    const now = new Date();

    for (const bout of activeBouts) {
      const assignedRawId = assignmentMap.get(bout.id) ?? bout.opponentAthleteId;
      if (!assignedRawId) {
        throw new BadRequestError(
          `Opponent puller assignment is missing for Bout #${bout.boutOrder}. Use counter-edit if you wish to drop a slot.`
        );
      }

      const profile = await TeamChallengeService.resolveAthleteProfile(assignedRawId);
      if (!profile || !opponentRoster.memberAthleteIds.includes(profile.id)) {
        throw new BadRequestError(
          `Assigned opponent puller for Bout #${bout.boutOrder} is not an active member of the opponent team.`
        );
      }

      nominatedOpponentUserIds.push(profile.userId);

      await db
        .update(teamChallengeBouts)
        .set({
          opponentAthleteId: profile.id,
          opponentReadiness: "PENDING",
          status:
            bout.challengerReadiness === "READY" ? "MATCHED" : "MATCHED",
          updatedAt: now,
        })
        .where(eq(teamChallengeBouts.id, bout.id));
    }

    let nextStatus: ClubWarStatus = "LINEUP_LOCKED";
    let scheduleConfirmedByOpponent = challenge.scheduleConfirmedByOpponent;

    if (
      input.acceptProposedSchedule &&
      challenge.scheduleConfirmedByChallenger &&
      (challenge.proposedScheduledAt || challenge.proposedVenue)
    ) {
      scheduleConfirmedByOpponent = true;
      if (
        challenge.mode === "FRIENDLY" ||
        challenge.refereeStatus === "ACCEPTED"
      ) {
        nextStatus = "SCHEDULED";
      }
    }

    const [updatedChallenge] = await db
      .update(teamChallenges)
      .set({
        status: nextStatus,
        scheduleConfirmedByOpponent,
        updatedAt: now,
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    const challengerRoster = await TeamChallengeService.getTeamRosterMembership(
      challenge.challengerTeamId
    );

    await TeamChallengeService.notifyUsers(
      challengerRoster.captainUserIds,
      {
        title: "Club War Lineup Matched & Locked",
        content: `The opposing team captain has mirror-matched all ${activeBouts.length} bouts and locked the fight card.`,
        category: "TEAM_CHALLENGE",
        metadata: {
          challengeId,
          status: nextStatus,
        },
      },
      callerUserId
    );

    await TeamChallengeService.notifyUsers(
      nominatedOpponentUserIds,
      {
        title: "Nominated for Club War",
        content:
          "Your captain assigned you to a bout on an active Club War fight card. Review your matchup and mark yourself READY.",
        category: "TEAM_CHALLENGE",
        metadata: {
          challengeId,
          teamId: challenge.opponentTeamId,
        },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(
      updatedChallenge,
      callerUserId
    );
  }

  /**
   * 4a. Counter-Edit / Slot Adjustment (POST /api/team-challenges/:id/counter-edit)
   */
  static async counterEditLineup(
    challengeId: string,
    callerUserId: string,
    input: CounterEditChallengeInput
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    if (
      ["IN_PROGRESS", "SCORECARD_PENDING", "COMPLETED", "DECLINED", "CANCELLED"].includes(
        challenge.status
      )
    ) {
      throw new ConflictError(
        `Cannot counter-edit fight card once challenge is ${challenge.status}.`
      );
    }

    const captainAuth = await TeamChallengeService.assertEitherTeamCaptain(
      callerUserId,
      challenge.challengerTeamId,
      challenge.opponentTeamId
    );

    const [challengerRoster, opponentRoster, existingBouts] = await Promise.all([
      TeamChallengeService.getTeamRosterMembership(challenge.challengerTeamId),
      TeamChallengeService.getTeamRosterMembership(challenge.opponentTeamId),
      db
        .select()
        .from(teamChallengeBouts)
        .where(eq(teamChallengeBouts.challengeId, challengeId))
        .orderBy(asc(teamChallengeBouts.boutOrder)),
    ]);

    const dropSet = new Set<string>(input.dropBoutIds || []);
    const remainingExisting = existingBouts.filter(
      (b: any) => b.status !== "DROPPED" && !dropSet.has(b.id)
    );
    const addedCount = Array.isArray(input.addBouts) ? input.addBouts.length : 0;

    if (remainingExisting.length + addedCount < 1) {
      throw new BadRequestError(
        "At least 1 active bout must remain on the Club War fight card."
      );
    }

    const now = new Date();

    // Mark dropped bouts as DROPPED
    for (const boutId of dropSet) {
      const target = existingBouts.find((b: any) => b.id === boutId);
      if (target) {
        await db
          .update(teamChallengeBouts)
          .set({ status: "DROPPED", updatedAt: now })
          .where(eq(teamChallengeBouts.id, boutId));
      }
    }

    // Apply updates to existing bouts
    for (const upd of input.updates || []) {
      const target = existingBouts.find((b: any) => b.id === upd.boutId);
      if (!target) {
        throw new NotFoundError(`Bout ${upd.boutId} not found on this challenge.`);
      }

      const patch: Record<string, any> = { updatedAt: now };

      if (upd.arm) {
        patch.arm =
          String(upd.arm).toUpperCase() === "LEFT" ? "LEFT" : "RIGHT";
      }
      if (upd.weightCategory !== undefined) {
        patch.weightCategory = String(upd.weightCategory).trim() || "Open";
      }
      if (upd.challengerAthleteId) {
        const profile = await TeamChallengeService.resolveAthleteProfile(
          upd.challengerAthleteId
        );
        if (!profile || !challengerRoster.memberAthleteIds.includes(profile.id)) {
          throw new BadRequestError(
            "Updated challenger puller is not an active member of the challenger team."
          );
        }
        patch.challengerAthleteId = profile.id;
        patch.challengerReadiness = "PENDING";
      }
      if (upd.opponentAthleteId !== undefined) {
        if (upd.opponentAthleteId === null) {
          patch.opponentAthleteId = null;
          patch.opponentReadiness = "PENDING";
          patch.status = "NOMINATED";
        } else {
          const profile = await TeamChallengeService.resolveAthleteProfile(
            upd.opponentAthleteId
          );
          if (!profile || !opponentRoster.memberAthleteIds.includes(profile.id)) {
            throw new BadRequestError(
              "Updated opponent puller is not an active member of the opponent team."
            );
          }
          patch.opponentAthleteId = profile.id;
          patch.opponentReadiness = "PENDING";
          patch.status = "MATCHED";
        }
      }

      await db
        .update(teamChallengeBouts)
        .set(patch)
        .where(eq(teamChallengeBouts.id, target.id));
    }

    // Add any newly proposed bouts
    let maxOrder = existingBouts.reduce(
      (max: number, b: any) => Math.max(max, Number(b.boutOrder || 0)),
      0
    );

    for (const addBout of input.addBouts || []) {
      maxOrder += 1;
      const cProfile = await TeamChallengeService.resolveAthleteProfile(
        addBout.challengerAthleteId
      );
      if (!cProfile || !challengerRoster.memberAthleteIds.includes(cProfile.id)) {
        throw new BadRequestError(
          "Challenger puller on newly added bout must be an active member of the challenger team."
        );
      }

      let oProfileId: string | null = null;
      if (addBout.opponentAthleteId) {
        const oProfile = await TeamChallengeService.resolveAthleteProfile(
          addBout.opponentAthleteId
        );
        if (!oProfile || !opponentRoster.memberAthleteIds.includes(oProfile.id)) {
          throw new BadRequestError(
            "Opponent puller on newly added bout must be an active member of the opponent team."
          );
        }
        oProfileId = oProfile.id;
      }

      const armUpper =
        String(addBout.arm || "RIGHT").toUpperCase() === "LEFT" ? "LEFT" : "RIGHT";

      await db.insert(teamChallengeBouts).values({
        challengeId,
        boutOrder: maxOrder,
        arm: armUpper,
        weightCategory:
          (addBout.weightCategory && addBout.weightCategory.trim()) ||
          cProfile.weightClass ||
          "Open",
        challengerAthleteId: cProfile.id,
        opponentAthleteId: oProfileId,
        challengerReadiness: "PENDING",
        opponentReadiness: "PENDING",
        status: oProfileId ? "MATCHED" : "NOMINATED",
      });
    }

    // Re-number active boutOrder sequentially (1..N)
    const refreshedBouts = await db
      .select()
      .from(teamChallengeBouts)
      .where(eq(teamChallengeBouts.challengeId, challengeId))
      .orderBy(asc(teamChallengeBouts.boutOrder));

    let orderCounter = 1;
    for (const b of refreshedBouts) {
      if (b.status !== "DROPPED") {
        if (b.boutOrder !== orderCounter) {
          await db
            .update(teamChallengeBouts)
            .set({ boutOrder: orderCounter, updatedAt: now })
            .where(eq(teamChallengeBouts.id, b.id));
        }
        orderCounter += 1;
      }
    }

    const [updatedChallenge] = await db
      .update(teamChallenges)
      .set({
        status: "COUNTER_PROPOSED",
        counterProposedByTeamId: captainAuth.callerTeamId,
        notes: input.notes !== undefined ? input.notes : challenge.notes,
        updatedAt: now,
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    const opposingRoster =
      captainAuth.callerSide === "CHALLENGER" ? opponentRoster : challengerRoster;

    await TeamChallengeService.notifyUsers(
      opposingRoster.captainUserIds,
      {
        title: "Club War Counter-Lineup Proposed",
        content:
          "The opposing captain proposed a counter-edit to the Club War fight card. Review and approve to lock the lineup.",
        category: "TEAM_CHALLENGE",
        metadata: {
          challengeId,
          counterProposedByTeamId: captainAuth.callerTeamId,
        },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(
      updatedChallenge,
      callerUserId
    );
  }

  /**
   * 4b. Approve Counter-Proposal (POST /api/team-challenges/:id/approve-counter)
   */
  static async approveCounterProposal(
    challengeId: string,
    callerUserId: string,
    input?: ApproveCounterInput
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    if (challenge.status !== "COUNTER_PROPOSED") {
      throw new ConflictError(
        `Challenge is not awaiting counter-proposal approval (current status: ${challenge.status}).`
      );
    }

    // The approving captain must belong to the opposing team that did NOT propose the counter
    const expectedApprovingTeamId =
      challenge.counterProposedByTeamId === challenge.challengerTeamId
        ? challenge.opponentTeamId
        : challenge.challengerTeamId;

    await TeamChallengeService.assertTeamCaptain(
      callerUserId,
      expectedApprovingTeamId,
      "approve the opposing team's counter-proposal"
    );

    const [challengerRoster, opponentRoster, bouts] = await Promise.all([
      TeamChallengeService.getTeamRosterMembership(challenge.challengerTeamId),
      TeamChallengeService.getTeamRosterMembership(challenge.opponentTeamId),
      db
        .select()
        .from(teamChallengeBouts)
        .where(eq(teamChallengeBouts.challengeId, challengeId))
        .orderBy(asc(teamChallengeBouts.boutOrder)),
    ]);

    const now = new Date();

    // Apply any final slot assignments passed during approval
    if (input?.assignments && input.assignments.length > 0) {
      for (const assign of input.assignments) {
        const patch: Record<string, any> = { updatedAt: now };
        if (assign.challengerAthleteId) {
          const cProf = await TeamChallengeService.resolveAthleteProfile(
            assign.challengerAthleteId
          );
          if (!cProf || !challengerRoster.memberAthleteIds.includes(cProf.id)) {
            throw new BadRequestError(
              "Assigned challenger puller is not an active member of the challenger team."
            );
          }
          patch.challengerAthleteId = cProf.id;
        }
        if (assign.opponentAthleteId) {
          const oProf = await TeamChallengeService.resolveAthleteProfile(
            assign.opponentAthleteId
          );
          if (!oProf || !opponentRoster.memberAthleteIds.includes(oProf.id)) {
            throw new BadRequestError(
              "Assigned opponent puller is not an active member of the opponent team."
            );
          }
          patch.opponentAthleteId = oProf.id;
        }
        await db
          .update(teamChallengeBouts)
          .set(patch)
          .where(eq(teamChallengeBouts.id, assign.boutId));
      }
    }

    const refreshedBouts = await db
      .select()
      .from(teamChallengeBouts)
      .where(eq(teamChallengeBouts.challengeId, challengeId))
      .orderBy(asc(teamChallengeBouts.boutOrder));

    const activeBouts = refreshedBouts.filter((b: any) => b.status !== "DROPPED");
    if (activeBouts.length < 1) {
      throw new BadRequestError("At least 1 active bout is required to lock the lineup.");
    }

    for (const bout of activeBouts) {
      if (!bout.challengerAthleteId || !bout.opponentAthleteId) {
        throw new BadRequestError(
          `Bout #${bout.boutOrder} is still missing an assigned puller. Assign all active slots before locking.`
        );
      }
      await db
        .update(teamChallengeBouts)
        .set({ status: "MATCHED", updatedAt: now })
        .where(eq(teamChallengeBouts.id, bout.id));
    }

    const [updatedChallenge] = await db
      .update(teamChallenges)
      .set({
        status: "LINEUP_LOCKED",
        updatedAt: now,
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    const proposingRoster =
      expectedApprovingTeamId === challenge.challengerTeamId
        ? opponentRoster
        : challengerRoster;

    await TeamChallengeService.notifyUsers(
      proposingRoster.captainUserIds,
      {
        title: "Counter-Lineup Approved & Locked",
        content:
          "Your Club War counter-lineup was approved by the opposing captain. The fight card is now locked.",
        category: "TEAM_CHALLENGE",
        metadata: { challengeId, status: "LINEUP_LOCKED" },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(
      updatedChallenge,
      callerUserId
    );
  }

  /**
   * 5. Athlete Per-Bout Readiness Toggle (PATCH /api/team-challenges/:id/bouts/:boutId/readiness)
   */
  static async updateBoutReadiness(
    challengeId: string,
    boutId: string,
    callerUserId: string,
    readinessInput: "READY" | "UNAVAILABLE"
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    const [bout] = await db
      .select()
      .from(teamChallengeBouts)
      .where(
        and(
          eq(teamChallengeBouts.id, boutId),
          eq(teamChallengeBouts.challengeId, challengeId)
        )
      )
      .limit(1);

    if (!bout) {
      throw new NotFoundError("Club War bout not found.");
    }

    const callerProfile = await TeamChallengeService.resolveAthleteProfile(callerUserId);
    if (!callerProfile) {
      throw new ForbiddenError("An active athlete profile is required to update bout readiness.");
    }

    const isChallengerPuller = bout.challengerAthleteId === callerProfile.id;
    const isOpponentPuller = bout.opponentAthleteId === callerProfile.id;

    if (!isChallengerPuller && !isOpponentPuller) {
      throw new ForbiddenError(
        "Only the nominated athlete assigned to this bout can toggle their readiness."
      );
    }

    const readiness: BoutReadiness =
      String(readinessInput).toUpperCase() === "UNAVAILABLE"
        ? "UNAVAILABLE"
        : "READY";

    const nextChallengerReadiness = isChallengerPuller
      ? readiness
      : bout.challengerReadiness;
    const nextOpponentReadiness = isOpponentPuller
      ? readiness
      : bout.opponentReadiness;

    let nextBoutStatus = bout.status;
    if (
      bout.status !== "COMPLETED" &&
      bout.status !== "DROPPED" &&
      bout.challengerAthleteId &&
      bout.opponentAthleteId
    ) {
      if (
        nextChallengerReadiness === "READY" &&
        nextOpponentReadiness === "READY"
      ) {
        nextBoutStatus = "READY";
      } else {
        nextBoutStatus = "MATCHED";
      }
    }

    const now = new Date();
    await db
      .update(teamChallengeBouts)
      .set({
        challengerReadiness: nextChallengerReadiness,
        opponentReadiness: nextOpponentReadiness,
        status: nextBoutStatus,
        updatedAt: now,
      })
      .where(eq(teamChallengeBouts.id, boutId));

    // If athlete marks UNAVAILABLE, notify their team's captains so they can swap in a replacement
    if (readiness === "UNAVAILABLE") {
      const teamId = isChallengerPuller
        ? challenge.challengerTeamId
        : challenge.opponentTeamId;
      const roster = await TeamChallengeService.getTeamRosterMembership(teamId);
      await TeamChallengeService.notifyUsers(
        roster.captainUserIds,
        {
          title: "Puller Unavailable for Club War Bout",
          content: `${callerProfile.displayName} marked themselves UNAVAILABLE for Bout #${bout.boutOrder}. Open the fight card to swap in a replacement puller.`,
          category: "TEAM_CHALLENGE",
          metadata: {
            challengeId,
            boutId,
            boutOrder: bout.boutOrder,
            athleteId: callerProfile.id,
          },
        },
        callerUserId
      );
    }

    return await TeamChallengeService.hydrateChallenge(challenge, callerUserId);
  }

  /**
   * 6a. Invite Certified Referee (POST /api/team-challenges/:id/referee/invite)
   */
  static async inviteReferee(
    challengeId: string,
    callerUserId: string,
    rawRefereeId: string
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    await TeamChallengeService.assertEitherTeamCaptain(
      callerUserId,
      challenge.challengerTeamId,
      challenge.opponentTeamId
    );

    if (challenge.mode !== "OFFICIAL_RATED") {
      throw new BadRequestError(
        "Certified referee assignment is only applicable to OFFICIAL_RATED Club Wars."
      );
    }

    if (["COMPLETED", "DECLINED", "CANCELLED"].includes(challenge.status)) {
      throw new ConflictError(
        `Cannot invite a referee when challenge status is ${challenge.status}.`
      );
    }

    const certInfo = await TeamChallengeService.validateCertifiedRefereeForChallenge(
      rawRefereeId,
      challenge.challengerTeamId,
      challenge.opponentTeamId
    );

    const [updatedChallenge] = await db
      .update(teamChallenges)
      .set({
        refereeUserId: certInfo.userId,
        refereeStatus: "INVITED",
        updatedAt: new Date(),
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    await TeamChallengeService.notifyUsers(
      [certInfo.userId],
      {
        title: "Official Club War Referee Invite",
        content: `You have been invited to officiate an Official Rated Club War (${certInfo.issuingOrganizationName}). Review and accept in your Referee Assignments.`,
        category: "REFEREE_ASSIGNMENT",
        metadata: {
          challengeId,
          issuingOrganizationName: certInfo.issuingOrganizationName,
        },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(
      updatedChallenge,
      callerUserId
    );
  }

  /**
   * 6b. Referee Response: Accept or Decline (POST /api/team-challenges/:id/referee/respond)
   */
  static async respondToRefereeInvite(
    challengeId: string,
    callerUserId: string,
    actionInput: "ACCEPT" | "DECLINE" | "ACCEPTED" | "DECLINED"
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    if (challenge.refereeUserId !== callerUserId) {
      throw new ForbiddenError(
        "Only the invited referee may accept or decline this Club War officiating assignment."
      );
    }

    const isAccept =
      String(actionInput).toUpperCase() === "ACCEPT" ||
      String(actionInput).toUpperCase() === "ACCEPTED";

    if (isAccept) {
      // Re-verify active certification and self-officiation guard at acceptance time
      await TeamChallengeService.validateCertifiedRefereeForChallenge(
        callerUserId,
        challenge.challengerTeamId,
        challenge.opponentTeamId
      );
    }

    const nextRefereeStatus: RefereeInviteStatus = isAccept
      ? "ACCEPTED"
      : "DECLINED";

    // If both captains have already confirmed the schedule and the referee now accepts, transition to SCHEDULED
    let nextChallengeStatus = challenge.status;
    if (
      isAccept &&
      challenge.scheduleConfirmedByChallenger &&
      challenge.scheduleConfirmedByOpponent &&
      ["LINEUP_LOCKED", "SCHEDULE_PROPOSED"].includes(challenge.status)
    ) {
      nextChallengeStatus = "SCHEDULED";
    }

    const [updatedChallenge] = await db
      .update(teamChallenges)
      .set({
        refereeStatus: nextRefereeStatus,
        status: nextChallengeStatus,
        updatedAt: new Date(),
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    const [challengerRoster, opponentRoster] = await Promise.all([
      TeamChallengeService.getTeamRosterMembership(challenge.challengerTeamId),
      TeamChallengeService.getTeamRosterMembership(challenge.opponentTeamId),
    ]);

    await TeamChallengeService.notifyUsers(
      [...challengerRoster.captainUserIds, ...opponentRoster.captainUserIds],
      {
        title: isAccept
          ? "Referee Accepted Club War Assignment"
          : "Referee Declined Club War Assignment",
        content: isAccept
          ? "The certified referee accepted your Official Rated Club War assignment."
          : "The invited referee declined the assignment. Invite another certified referee from the fight card.",
        category: "TEAM_CHALLENGE",
        metadata: {
          challengeId,
          refereeUserId: callerUserId,
          refereeStatus: nextRefereeStatus,
        },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(
      updatedChallenge,
      callerUserId
    );
  }

  /**
   * 7a. Propose Schedule (POST /api/team-challenges/:id/schedule/propose)
   */
  static async proposeSchedule(
    challengeId: string,
    callerUserId: string,
    input: {
      scheduledAt?: string | Date;
      proposedScheduledAt?: string | Date;
      venue?: string;
      proposedVenue?: string;
      city?: string | null;
      proposedCity?: string | null;
    }
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    const captainAuth = await TeamChallengeService.assertEitherTeamCaptain(
      callerUserId,
      challenge.challengerTeamId,
      challenge.opponentTeamId
    );

    const rawDate = input.scheduledAt ?? input.proposedScheduledAt;
    const rawVenue = input.venue ?? input.proposedVenue;
    const rawCity = input.city ?? input.proposedCity;

    if (!rawDate || !rawVenue || String(rawVenue).trim().length === 0) {
      throw new BadRequestError(
        "Both a scheduled date/time and venue location are required to propose a Club War schedule."
      );
    }

    const parsedDate = new Date(rawDate);
    if (Number.isNaN(parsedDate.getTime())) {
      throw new BadRequestError("Invalid scheduledAt ISO date/time.");
    }

    const isChallengerProposing = captainAuth.callerSide === "CHALLENGER";
    const nextStatus = ["LINEUP_LOCKED", "SCHEDULE_PROPOSED", "SCHEDULED"].includes(
      challenge.status
    )
      ? "SCHEDULE_PROPOSED"
      : challenge.status;

    const [updatedChallenge] = await db
      .update(teamChallenges)
      .set({
        proposedScheduledAt: parsedDate,
        proposedVenue: String(rawVenue).trim(),
        proposedCity: rawCity ? String(rawCity).trim() : challenge.proposedCity,
        scheduleProposedByTeamId: captainAuth.callerTeamId,
        scheduleConfirmedByChallenger: isChallengerProposing,
        scheduleConfirmedByOpponent: !isChallengerProposing,
        status: nextStatus,
        updatedAt: new Date(),
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    const opposingRoster = await TeamChallengeService.getTeamRosterMembership(
      captainAuth.opposingTeamId
    );

    await TeamChallengeService.notifyUsers(
      opposingRoster.captainUserIds,
      {
        title: "Club War Schedule Proposed",
        content: `A venue and time (${String(rawVenue).trim()}) has been proposed for your Club War. Confirm the schedule to lock the event.`,
        category: "TEAM_CHALLENGE",
        metadata: {
          challengeId,
          proposedScheduledAt: parsedDate.toISOString(),
          proposedVenue: String(rawVenue).trim(),
        },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(
      updatedChallenge,
      callerUserId
    );
  }

  /**
   * 7b. Confirm Schedule (POST /api/team-challenges/:id/schedule/confirm)
   */
  static async confirmSchedule(challengeId: string, callerUserId: string) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    if (!challenge.proposedScheduledAt || !challenge.proposedVenue) {
      throw new BadRequestError(
        "No schedule has been proposed yet. Propose a date, time, and venue first."
      );
    }

    const preferredSide =
      challenge.scheduleProposedByTeamId === challenge.challengerTeamId
        ? "OPPONENT"
        : "CHALLENGER";

    const captainAuth = await TeamChallengeService.assertEitherTeamCaptain(
      callerUserId,
      challenge.challengerTeamId,
      challenge.opponentTeamId,
      preferredSide
    );

    if (
      challenge.scheduleProposedByTeamId &&
      captainAuth.callerTeamId === challenge.scheduleProposedByTeamId &&
      !(
        captainAuth.isChallengerCaptain &&
        captainAuth.isOpponentCaptain
      )
    ) {
      throw new BadRequestError(
        "The opposing team's captain must confirm the proposed schedule."
      );
    }

    const nextConfirmedByChallenger =
      challenge.scheduleConfirmedByChallenger ||
      captainAuth.callerSide === "CHALLENGER";
    const nextConfirmedByOpponent =
      challenge.scheduleConfirmedByOpponent ||
      captainAuth.callerSide === "OPPONENT";

    const bothConfirmed = nextConfirmedByChallenger && nextConfirmedByOpponent;
    const nextStatus = bothConfirmed ? "SCHEDULED" : challenge.status;

    const [updatedChallenge] = await db
      .update(teamChallenges)
      .set({
        scheduleConfirmedByChallenger: nextConfirmedByChallenger,
        scheduleConfirmedByOpponent: nextConfirmedByOpponent,
        status: nextStatus,
        updatedAt: new Date(),
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    if (bothConfirmed) {
      const [challengerRoster, opponentRoster] = await Promise.all([
        TeamChallengeService.getTeamRosterMembership(challenge.challengerTeamId),
        TeamChallengeService.getTeamRosterMembership(challenge.opponentTeamId),
      ]);
      const allRecipients = [
        ...challengerRoster.memberUserIds,
        ...opponentRoster.memberUserIds,
        ...(challenge.refereeUserId ? [challenge.refereeUserId] : []),
      ];

      await TeamChallengeService.notifyUsers(
        allRecipients,
        {
          title: "Club War Officially Scheduled",
          content: `Both captains confirmed the Club War schedule at ${challenge.proposedVenue}.`,
          category: "TEAM_CHALLENGE",
          metadata: {
            challengeId,
            status: "SCHEDULED",
            proposedScheduledAt: challenge.proposedScheduledAt,
            proposedVenue: challenge.proposedVenue,
          },
        },
        callerUserId
      );
    }

    return await TeamChallengeService.hydrateChallenge(
      updatedChallenge,
      callerUserId
    );
  }

  /**
   * 8. Canonical Captain-to-Captain Chat (POST /api/team-challenges/:id/captain-chat)
   */
  static async openCaptainChat(
    challengeId: string,
    callerUserId: string,
    targetCaptainUserId?: string
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    const captainAuth = await TeamChallengeService.assertEitherTeamCaptain(
      callerUserId,
      challenge.challengerTeamId,
      challenge.opponentTeamId
    );

    const opposingRoster = await TeamChallengeService.getTeamRosterMembership(
      captainAuth.opposingTeamId
    );
    if (opposingRoster.captainUserIds.length === 0) {
      throw new BadRequestError("The opposing team does not have an active captain.");
    }

    let recipientUserId = opposingRoster.captainUserIds[0];
    if (
      targetCaptainUserId &&
      opposingRoster.captainUserIds.includes(targetCaptainUserId)
    ) {
      recipientUserId = targetCaptainUserId;
    }

    // If caller happens to be captain of both teams in a test scenario, pick another captain if available
    if (recipientUserId === callerUserId) {
      const alternate = opposingRoster.captainUserIds.find(
        (uid) => uid !== callerUserId
      );
      if (alternate) {
        recipientUserId = alternate;
      }
    }

    const { conversation, isNew } = await MessagingService.getOrCreateConversation(
      callerUserId,
      recipientUserId,
      "DIRECT"
    );

    const [opposingTeam] = await db
      .select()
      .from(teams)
      .where(eq(teams.id, captainAuth.opposingTeamId))
      .limit(1);

    return {
      conversationId: conversation.id,
      conversation,
      isNew,
      opposingTeamId: captainAuth.opposingTeamId,
      opposingTeamName: opposingTeam?.name || "Opposing Team",
      opposingCaptainUserId: recipientUserId,
    };
  }

  /**
   * 9a. Friendly Mode 2-Captain Scorecard Submission (POST /api/team-challenges/:id/friendly-scorecard)
   */
  static async submitFriendlyScorecard(
    challengeId: string,
    callerUserId: string,
    input: FriendlyScorecardInput
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    if (challenge.mode !== "FRIENDLY") {
      throw new BadRequestError(
        "Friendly captain scorecards are only available for FRIENDLY mode Club Wars. Official Rated Club Wars must be scored by the assigned certified referee."
      );
    }

    if (["COMPLETED", "DECLINED", "CANCELLED"].includes(challenge.status)) {
      throw new ConflictError(
        `Cannot submit a friendly scorecard when challenge status is ${challenge.status}.`
      );
    }

    const captainAuth = await TeamChallengeService.assertEitherTeamCaptain(
      callerUserId,
      challenge.challengerTeamId,
      challenge.opponentTeamId
    );

    const existingBouts = await db
      .select()
      .from(teamChallengeBouts)
      .where(eq(teamChallengeBouts.challengeId, challengeId))
      .orderBy(asc(teamChallengeBouts.boutOrder));

    const activeBouts = existingBouts.filter((b: any) => b.status !== "DROPPED");
    if (!Array.isArray(input.results) || input.results.length === 0) {
      throw new BadRequestError("At least 1 bout result is required in the friendly scorecard.");
    }

    const resultsByBoutId = new Map<string, any>();
    for (const r of input.results) {
      resultsByBoutId.set(r.boutId, r);
    }

    const now = new Date();
    let challengerScore = 0;
    let opponentScore = 0;

    for (const bout of activeBouts) {
      const res = resultsByBoutId.get(bout.id);
      if (!res) continue;

      let winnerSide: "CHALLENGER" | "OPPONENT";
      if (res.winnerSide) {
        winnerSide =
          String(res.winnerSide).toUpperCase() === "OPPONENT"
            ? "OPPONENT"
            : "CHALLENGER";
      } else if (res.winnerAthleteId) {
        const resolved = await TeamChallengeService.resolveAthleteProfile(
          res.winnerAthleteId
        );
        winnerSide =
          resolved && resolved.id === bout.opponentAthleteId
            ? "OPPONENT"
            : "CHALLENGER";
      } else {
        const sC = Number(res.scoreChallenger ?? 0);
        const sO = Number(res.scoreOpponent ?? 0);
        winnerSide = sO > sC ? "OPPONENT" : "CHALLENGER";
      }

      const winnerAthleteId =
        winnerSide === "CHALLENGER"
          ? bout.challengerAthleteId
          : bout.opponentAthleteId;

      const scoreChallenger =
        res.scoreChallenger !== undefined
          ? Number(res.scoreChallenger)
          : winnerSide === "CHALLENGER"
          ? 3
          : 0;
      const scoreOpponent =
        res.scoreOpponent !== undefined
          ? Number(res.scoreOpponent)
          : winnerSide === "OPPONENT"
          ? 3
          : 0;

      if (winnerSide === "CHALLENGER") {
        challengerScore += 1;
      } else {
        opponentScore += 1;
      }

      await db
        .update(teamChallengeBouts)
        .set({
          winnerSide,
          winnerAthleteId,
          scoreChallenger,
          scoreOpponent,
          status: "COMPLETED",
          updatedAt: now,
        })
        .where(eq(teamChallengeBouts.id, bout.id));
    }

    const [updatedChallenge] = await db
      .update(teamChallenges)
      .set({
        challengerScore,
        opponentScore,
        scorecardSubmittedByTeamId: captainAuth.callerTeamId,
        status: "SCORECARD_PENDING",
        updatedAt: now,
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    const opposingRoster = await TeamChallengeService.getTeamRosterMembership(
      captainAuth.opposingTeamId
    );
    await TeamChallengeService.notifyUsers(
      opposingRoster.captainUserIds,
      {
        title: "Friendly Club War Scorecard Submitted",
        content: `The opposing captain submitted the Friendly Club War scorecard (${challengerScore} - ${opponentScore}). Confirm to finalize team records.`,
        category: "TEAM_CHALLENGE",
        metadata: {
          challengeId,
          challengerScore,
          opponentScore,
          status: "SCORECARD_PENDING",
        },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(
      updatedChallenge,
      callerUserId
    );
  }

  /**
   * 9b. Friendly Mode 2-Captain Scorecard Confirmation (POST /api/team-challenges/:id/friendly-scorecard/confirm)
   */
  static async confirmFriendlyScorecard(challengeId: string, callerUserId: string) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    if (challenge.mode !== "FRIENDLY") {
      throw new BadRequestError(
        "Friendly scorecard confirmation is only valid for FRIENDLY mode Club Wars."
      );
    }

    if (challenge.status !== "SCORECARD_PENDING") {
      throw new ConflictError(
        `Challenge does not have a pending friendly scorecard awaiting confirmation (status: ${challenge.status}).`
      );
    }

    const expectedConfirmingTeamId =
      challenge.scorecardSubmittedByTeamId === challenge.challengerTeamId
        ? challenge.opponentTeamId
        : challenge.challengerTeamId;

    await TeamChallengeService.assertTeamCaptain(
      callerUserId,
      expectedConfirmingTeamId,
      "confirm the opposing captain's submitted scorecard"
    );

    const finalized = await db.transaction(async (tx) => {
      const bouts = await tx
        .select()
        .from(teamChallengeBouts)
        .where(eq(teamChallengeBouts.challengeId, challengeId));

      const activeBouts = bouts.filter((b: any) => b.status !== "DROPPED");
      const challengerScore = activeBouts.filter(
        (b: any) => b.winnerSide === "CHALLENGER"
      ).length;
      const opponentScore = activeBouts.filter(
        (b: any) => b.winnerSide === "OPPONENT"
      ).length;

      const winnerTeamId =
        challengerScore > opponentScore
          ? challenge.challengerTeamId
          : opponentScore > challengerScore
          ? challenge.opponentTeamId
          : null;

      const now = new Date();
      const [updatedChallenge] = await tx
        .update(teamChallenges)
        .set({
          challengerScore,
          opponentScore,
          winnerTeamId,
          status: "COMPLETED",
          completedAt: now,
          updatedAt: now,
        })
        .where(eq(teamChallenges.id, challengeId))
        .returning();

      await TeamChallengeService.applyTeamRecordDeltaInTx(
        tx,
        challenge.challengerTeamId,
        challenge.opponentTeamId,
        winnerTeamId,
        1
      );

      return updatedChallenge;
    });

    const [challengerRoster, opponentRoster] = await Promise.all([
      TeamChallengeService.getTeamRosterMembership(challenge.challengerTeamId),
      TeamChallengeService.getTeamRosterMembership(challenge.opponentTeamId),
    ]);

    await TeamChallengeService.notifyUsers(
      [...challengerRoster.memberUserIds, ...opponentRoster.memberUserIds],
      {
        title: "Club War Completed",
        content: `Friendly Club War finalized (${finalized.challengerScore} - ${finalized.opponentScore}). Team records have been updated.`,
        category: "TEAM_CHALLENGE",
        metadata: {
          challengeId,
          challengerScore: finalized.challengerScore,
          opponentScore: finalized.opponentScore,
          winnerTeamId: finalized.winnerTeamId,
        },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(finalized, callerUserId);
  }

  /**
   * Apply or reverse a team W/L/D delta on both competing teams inside a transaction.
   * direction = +1 to apply, -1 to reverse (used when a 48h referee override flips a completed Club War outcome).
   */
  static async applyTeamRecordDeltaInTx(
    tx: any,
    challengerTeamId: string,
    opponentTeamId: string,
    winnerTeamId: string | null,
    direction: 1 | -1
  ) {
    const [cTeam] = await tx
      .select()
      .from(teams)
      .where(eq(teams.id, challengerTeamId))
      .limit(1);
    const [oTeam] = await tx
      .select()
      .from(teams)
      .where(eq(teams.id, opponentTeamId))
      .limit(1);

    const now = new Date();

    if (cTeam) {
      const isWin = winnerTeamId === challengerTeamId;
      const isLoss = winnerTeamId === opponentTeamId;
      const isDraw = winnerTeamId === null;

      await tx
        .update(teams)
        .set({
          wins: Math.max(0, Number(cTeam.wins ?? 0) + (isWin ? direction : 0)),
          losses: Math.max(0, Number(cTeam.losses ?? 0) + (isLoss ? direction : 0)),
          draws: Math.max(0, Number(cTeam.draws ?? 0) + (isDraw ? direction : 0)),
          clubWarWins: Math.max(
            0,
            Number(cTeam.clubWarWins ?? 0) + (isWin ? direction : 0)
          ),
          clubWarLosses: Math.max(
            0,
            Number(cTeam.clubWarLosses ?? 0) + (isLoss ? direction : 0)
          ),
          clubWarDraws: Math.max(
            0,
            Number(cTeam.clubWarDraws ?? 0) + (isDraw ? direction : 0)
          ),
          updatedAt: now,
        })
        .where(eq(teams.id, challengerTeamId));
    }

    if (oTeam) {
      const isWin = winnerTeamId === opponentTeamId;
      const isLoss = winnerTeamId === challengerTeamId;
      const isDraw = winnerTeamId === null;

      await tx
        .update(teams)
        .set({
          wins: Math.max(0, Number(oTeam.wins ?? 0) + (isWin ? direction : 0)),
          losses: Math.max(0, Number(oTeam.losses ?? 0) + (isLoss ? direction : 0)),
          draws: Math.max(0, Number(oTeam.draws ?? 0) + (isDraw ? direction : 0)),
          clubWarWins: Math.max(
            0,
            Number(oTeam.clubWarWins ?? 0) + (isWin ? direction : 0)
          ),
          clubWarLosses: Math.max(
            0,
            Number(oTeam.clubWarLosses ?? 0) + (isLoss ? direction : 0)
          ),
          clubWarDraws: Math.max(
            0,
            Number(oTeam.clubWarDraws ?? 0) + (isDraw ? direction : 0)
          ),
          updatedAt: now,
        })
        .where(eq(teams.id, opponentTeamId));
    }
  }

  /**
   * 10a. Decline Challenge (POST /api/team-challenges/:id/decline)
   */
  static async declineChallenge(challengeId: string, callerUserId: string) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    await TeamChallengeService.assertTeamCaptain(
      callerUserId,
      challenge.opponentTeamId,
      "decline this incoming Club War challenge"
    );

    if (["COMPLETED", "IN_PROGRESS", "DECLINED", "CANCELLED"].includes(challenge.status)) {
      throw new ConflictError(`Cannot decline challenge in ${challenge.status} status.`);
    }

    const [updated] = await db
      .update(teamChallenges)
      .set({
        status: "DECLINED",
        updatedAt: new Date(),
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    const challengerRoster = await TeamChallengeService.getTeamRosterMembership(
      challenge.challengerTeamId
    );
    await TeamChallengeService.notifyUsers(
      challengerRoster.captainUserIds,
      {
        title: "Club War Challenge Declined",
        content: "The opposing team captain declined your Club War challenge.",
        category: "TEAM_CHALLENGE",
        metadata: { challengeId, status: "DECLINED" },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(updated, callerUserId);
  }

  /**
   * 10b. Cancel Challenge (POST /api/team-challenges/:id/cancel)
   */
  static async cancelChallenge(challengeId: string, callerUserId: string) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    const captainAuth = await TeamChallengeService.assertEitherTeamCaptain(
      callerUserId,
      challenge.challengerTeamId,
      challenge.opponentTeamId
    );

    if (["COMPLETED", "DECLINED", "CANCELLED"].includes(challenge.status)) {
      throw new ConflictError(`Cannot cancel challenge in ${challenge.status} status.`);
    }

    const [updated] = await db
      .update(teamChallenges)
      .set({
        status: "CANCELLED",
        updatedAt: new Date(),
      })
      .where(eq(teamChallenges.id, challengeId))
      .returning();

    const opposingRoster = await TeamChallengeService.getTeamRosterMembership(
      captainAuth.opposingTeamId
    );
    const recipients = [
      ...opposingRoster.captainUserIds,
      ...(challenge.refereeUserId ? [challenge.refereeUserId] : []),
    ];

    await TeamChallengeService.notifyUsers(
      recipients,
      {
        title: "Club War Challenge Cancelled",
        content: "The Club War challenge was cancelled by team leadership.",
        category: "TEAM_CHALLENGE",
        metadata: { challengeId, status: "CANCELLED" },
      },
      callerUserId
    );

    return await TeamChallengeService.hydrateChallenge(updated, callerUserId);
  }

  /**
   * PART 3.1: Referee Assignments Feed (Official Rated Club Wars invited or accepted by refereeUserId)
   */
  static async listRefereeClubWarAssignments(refereeUserId: string) {
    const challenges = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.refereeUserId, refereeUserId))
      .orderBy(desc(teamChallenges.createdAt));

    const active = challenges.filter(
      (c: any) =>
        c.mode === "OFFICIAL_RATED" &&
        !["DECLINED", "CANCELLED"].includes(c.status) &&
        c.refereeStatus !== "DECLINED"
    );

    const hydrated = await Promise.all(
      active.map((c: any) =>
        TeamChallengeService.hydrateChallenge(c, refereeUserId)
      )
    );

    return {
      invited: hydrated.filter((c) => c.refereeStatus === "INVITED"),
      accepted: hydrated.filter((c) => c.refereeStatus === "ACCEPTED"),
      all: hydrated,
    };
  }

  /**
   * PART 3.1b: Permanent Profile QR Pre-Bout Verification for Club War Bouts
   * Validates the scanned permanent Profile QR Code against the two nominated athletes on the bout.
   */
  static async verifyBoutParticipantQr(
    challengeId: string,
    boutId: string,
    callerUserId: string,
    qrPayloadInput: string
  ) {
    const [challenge] = await db
      .select()
      .from(teamChallenges)
      .where(eq(teamChallenges.id, challengeId))
      .limit(1);

    if (!challenge) {
      throw new NotFoundError("Club War challenge not found.");
    }

    const [isChallengerCapt, isOpponentCapt] = await Promise.all([
      TeamChallengeService.isUserTeamCaptain(callerUserId, challenge.challengerTeamId),
      TeamChallengeService.isUserTeamCaptain(callerUserId, challenge.opponentTeamId),
    ]);
    const isAssignedRef = challenge.refereeUserId === callerUserId;

    if (!isAssignedRef && !isChallengerCapt && !isOpponentCapt) {
      throw new ForbiddenError(
        "Only the assigned officiating referee or a team captain may verify athlete Profile QR codes for this Club War."
      );
    }

    const [bout] = await db
      .select()
      .from(teamChallengeBouts)
      .where(
        and(
          eq(teamChallengeBouts.id, boutId),
          eq(teamChallengeBouts.challengeId, challengeId)
        )
      )
      .limit(1);

    if (!bout) {
      throw new NotFoundError("Club War bout not found.");
    }

    const rawQr = String(qrPayloadInput || "").trim();
    if (!rawQr) {
      throw new BadRequestError("Profile QR Code payload is required.");
    }

    // Extract embedded ID if formatted as ARMSPHERE-ATHLETE-QR:<uuid>
    const extractedId = rawQr.startsWith("ARMSPHERE-ATHLETE-QR:")
      ? rawQr.replace("ARMSPHERE-ATHLETE-QR:", "").trim()
      : rawQr;

    const [allProfiles, allUsers, allTeams] = await Promise.all([
      db.select().from(athleteProfiles),
      db.select().from(users),
      db.select().from(teams),
    ]);

    const matchesProfile = (athleteProfileId: string | null | undefined) => {
      if (!athleteProfileId) return null;
      const profile = allProfiles.find((p: any) => p.id === athleteProfileId);
      if (!profile) return null;
      const user = allUsers.find((u: any) => u.id === profile.userId);
      const userQr = (user as any)?.profileQrCode;
      const profileQr = (profile as any)?.profileQrCode;
      const canonicalQr = `ARMSPHERE-ATHLETE-QR:${profile.userId}`;
      const canonicalAthleteQr = `ARMSPHERE-ATHLETE-QR:${profile.id}`;

      const isMatch =
        rawQr === userQr ||
        rawQr === profileQr ||
        rawQr === canonicalQr ||
        rawQr === canonicalAthleteQr ||
        extractedId === profile.userId ||
        extractedId === profile.id;

      return isMatch ? { profile, user } : null;
    };

    const matchedChallenger = matchesProfile(bout.challengerAthleteId);
    const matchedOpponent = matchesProfile(bout.opponentAthleteId);

    if (!matchedChallenger && !matchedOpponent) {
      throw new BadRequestError(
        `Scanned Profile QR Code does not match either nominated puller for Club War Bout #${bout.boutOrder}.`
      );
    }

    const isChallengerSide = Boolean(matchedChallenger);
    const matched = (matchedChallenger || matchedOpponent)!;
    const corner = isChallengerSide ? "RED" : "BLUE";
    const side = isChallengerSide ? "CHALLENGER" : "OPPONENT";
    const teamId = isChallengerSide
      ? challenge.challengerTeamId
      : challenge.opponentTeamId;
    const teamObj = allTeams.find((t: any) => t.id === teamId);

    await db
      .update(teamChallengeBouts)
      .set({
        ...(isChallengerSide
          ? { challengerQrVerified: true }
          : { opponentQrVerified: true }),
        updatedAt: new Date(),
      })
      .where(eq(teamChallengeBouts.id, bout.id));

    return {
      verified: true,
      challengeId: challenge.id,
      boutId: bout.id,
      boutOrder: bout.boutOrder,
      corner,
      side,
      athleteId: matched.profile.id,
      userId: matched.profile.userId,
      displayName:
        matched.profile.displayName || matched.user?.fullName || "Verified Puller",
      teamId,
      teamName: teamObj?.name || (isChallengerSide ? "Challenger Team" : "Opponent Team"),
      arm: bout.arm,
      weightCategory: bout.weightCategory || "Open",
      badgeLabel: `Verified for Club War Bout #${bout.boutOrder} • ${
        corner === "RED" ? "Red" : "Blue"
      } Corner`,
    };
  }
}
