import { and, desc, eq, inArray, or } from "drizzle-orm";
import { db } from "../config/db.js";
import {
  athleteProfiles,
  athleteVerifications,
  refereeCertifications,
  roleApplications,
  teamChallenges,
  teamMembers,
  teams,
  users,
} from "@armsphere/db-schema";
import {
  BadRequestError,
  ConflictError,
  ForbiddenError,
  NotFoundError,
  logger,
} from "@armsphere/core";
import { UserRole } from "@armsphere/types";
import { auditLedgerService } from "./auditLedger.js";
import { IdentityVerificationService } from "./identityVerification.js";
import { UserRoleService } from "./userRole.js";
import {
  TEAM_REFEREE_CERT_ELIGIBILITY,
  formatIssuerBadgeLabel,
} from "./certificationHelpers.js";

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ADMIN_ROLES = new Set<string>([
  UserRole.SYSTEM_ADMIN,
  UserRole.NATIONAL_DIRECTOR,
]);

export interface TeamEligibilityResult {
  teamId: string;
  teamName: string;
  eligible: boolean;
  requirements: typeof TEAM_REFEREE_CERT_ELIGIBILITY;
  stats: {
    totalMembers: number;
    verifiedMembers: number;
    completedTeamMatches: number;
    teamAgeDays: number;
  };
  reasons: string[];
  primaryReason: string | null;
}

export class TeamCertificationService {
  /**
   * Authoritative server-side evaluation of whether a team/club is eligible
   * to certify referees under its own name.
   */
  static async evaluateEligibility(teamId: string): Promise<TeamEligibilityResult> {
    if (!UUID_RE.test(teamId)) {
      throw new BadRequestError("Invalid team ID format.");
    }

    const [team] = await db
      .select()
      .from(teams)
      .where(eq(teams.id, teamId))
      .limit(1);

    if (!team) {
      throw new NotFoundError("Team not found.");
    }

    const rawMembers = await db
      .select({ athleteId: teamMembers.athleteId })
      .from(teamMembers)
      .where(eq(teamMembers.teamId, teamId));

    const athleteIds = rawMembers.map((m) => m.athleteId).filter(Boolean);

    let memberRows: Array<{
      athleteId: string;
      userId: string;
      phoneVerificationStatus: string | null;
    }> = [];

    if (athleteIds.length > 0) {
      const profiles = await db
        .select({
          id: athleteProfiles.id,
          userId: athleteProfiles.userId,
          isDeleted: athleteProfiles.isDeleted,
        })
        .from(athleteProfiles)
        .where(inArray(athleteProfiles.id, athleteIds));

      const activeProfiles = profiles.filter((p) => p.isDeleted !== true);
      const userIds = activeProfiles.map((p) => p.userId).filter(Boolean);

      if (userIds.length > 0) {
        const userRows = await db
          .select({
            id: users.id,
            isActive: users.isActive,
            phoneVerificationStatus: users.phoneVerificationStatus,
          })
          .from(users)
          .where(inArray(users.id, userIds));

        const activeUserMap = new Map<string, { phoneVerificationStatus: string | null }>();
        for (const u of userRows) {
          if (u.isActive !== false) {
            activeUserMap.set(u.id, { phoneVerificationStatus: u.phoneVerificationStatus ?? null });
          }
        }

        memberRows = activeProfiles
          .filter((p) => activeUserMap.has(p.userId))
          .map((p) => ({
            athleteId: p.id,
            userId: p.userId,
            phoneVerificationStatus: activeUserMap.get(p.userId)?.phoneVerificationStatus ?? null,
          }));
      }
    }

    const totalMembers = memberRows.length;
    const memberUserIds = memberRows.map((m) => m.userId);

    let verifiedMembers = 0;
    if (memberUserIds.length > 0) {
      const verRows = await db
        .select({
          athleteId: athleteVerifications.athleteId,
          status: athleteVerifications.status,
        })
        .from(athleteVerifications)
        .where(
          and(
            inArray(athleteVerifications.athleteId, memberUserIds),
            eq(athleteVerifications.status, "VERIFIED")
          )
        );
      const verifiedSet = new Set(verRows.map((v) => v.athleteId));
      verifiedMembers = memberRows.filter(
        (m) =>
          String(m.phoneVerificationStatus || "").toUpperCase() === "VERIFIED" &&
          verifiedSet.has(m.userId)
      ).length;
    }

    const recordMatches =
      Number(team.clubWarWins || 0) +
      Number(team.clubWarLosses || 0) +
      Number(team.clubWarDraws || 0);

    const completedChallenges = await db
      .select({ id: teamChallenges.id })
      .from(teamChallenges)
      .where(
        and(
          or(
            eq(teamChallenges.challengerTeamId, teamId),
            eq(teamChallenges.opponentTeamId, teamId)
          ),
          eq(teamChallenges.status, "COMPLETED")
        )
      );

    const completedTeamMatches = Math.max(recordMatches, completedChallenges.length);

    const ageAnchor = team.foundedAt || team.createdAt || new Date();
    const ageMs = Math.max(0, Date.now() - new Date(ageAnchor).getTime());
    const teamAgeDays = Math.floor(ageMs / (1000 * 60 * 60 * 24));

    const reasons: string[] = [];
    if (totalMembers < TEAM_REFEREE_CERT_ELIGIBILITY.minTotalMembers) {
      reasons.push(
        `Requires ${TEAM_REFEREE_CERT_ELIGIBILITY.minTotalMembers} active athletes to certify referees (currently ${totalMembers}/${TEAM_REFEREE_CERT_ELIGIBILITY.minTotalMembers}).`
      );
    }
    if (verifiedMembers < TEAM_REFEREE_CERT_ELIGIBILITY.minVerifiedMembers) {
      reasons.push(
        `Requires ${TEAM_REFEREE_CERT_ELIGIBILITY.minVerifiedMembers} verified active athletes to certify referees (currently ${verifiedMembers}/${TEAM_REFEREE_CERT_ELIGIBILITY.minVerifiedMembers}).`
      );
    }
    if (completedTeamMatches < TEAM_REFEREE_CERT_ELIGIBILITY.minCompletedTeamMatches) {
      reasons.push(
        `Requires ${TEAM_REFEREE_CERT_ELIGIBILITY.minCompletedTeamMatches} completed team matches (currently ${completedTeamMatches}/${TEAM_REFEREE_CERT_ELIGIBILITY.minCompletedTeamMatches}).`
      );
    }
    if (teamAgeDays < TEAM_REFEREE_CERT_ELIGIBILITY.minTeamAgeDays) {
      reasons.push(
        `Team must be active for at least ${TEAM_REFEREE_CERT_ELIGIBILITY.minTeamAgeDays} days (currently ${teamAgeDays}/${TEAM_REFEREE_CERT_ELIGIBILITY.minTeamAgeDays}).`
      );
    }

    return {
      teamId: team.id,
      teamName: team.name,
      eligible: reasons.length === 0,
      requirements: TEAM_REFEREE_CERT_ELIGIBILITY,
      stats: {
        totalMembers,
        verifiedMembers,
        completedTeamMatches,
        teamAgeDays,
      },
      reasons,
      primaryReason: reasons[0] || null,
    };
  }

  /**
   * Public list of teams eligible to certify referees (used in ApplyRoleScreen picker).
   */
  static async listEligibleTeams() {
    const allTeams = await db.select().from(teams).orderBy(desc(teams.createdAt));
    const results: Array<{
      id: string;
      name: string;
      city: string | null;
      region: string | null;
      totalMembers: number;
      verifiedMembers: number;
      completedTeamMatches: number;
      teamAgeDays: number;
    }> = [];

    for (const team of allTeams) {
      const eligibility = await this.evaluateEligibility(team.id);
      if (eligibility.eligible) {
        results.push({
          id: team.id,
          name: team.name,
          city: team.city,
          region: team.region,
          ...eligibility.stats,
        });
      }
    }

    return results;
  }

  static async assertCaptainOrAdmin(
    actorUserId: string,
    actorRole: string,
    teamId: string
  ) {
    if (!UUID_RE.test(teamId)) {
      throw new BadRequestError("Invalid team ID format.");
    }
    const [team] = await db
      .select()
      .from(teams)
      .where(eq(teams.id, teamId))
      .limit(1);
    if (!team) {
      throw new NotFoundError("Team not found.");
    }

    const isAdmin = ADMIN_ROLES.has(String(actorRole || "").toUpperCase());
    if (isAdmin) {
      return { team, isAdmin: true };
    }

    const [profile] = await db
      .select({ id: athleteProfiles.id })
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.userId, actorUserId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    if (!profile) {
      throw new ForbiddenError("Only the active team captain can manage team referee certifications.");
    }

    const [membership] = await db
      .select()
      .from(teamMembers)
      .where(
        and(
          eq(teamMembers.teamId, teamId),
          eq(teamMembers.athleteId, profile.id),
          eq(teamMembers.role, "CAPTAIN")
        )
      )
      .limit(1);

    if (!membership) {
      throw new ForbiddenError("Only the active team captain can manage team referee certifications.");
    }

    return { team, isAdmin: false };
  }

  static async listRequests(
    actorUserId: string,
    actorRole: string,
    teamId: string,
    statusFilter?: string
  ) {
    const { team } = await this.assertCaptainOrAdmin(actorUserId, actorRole, teamId);

    const conditions = [
      eq(roleApplications.targetTeamId, teamId),
      eq(roleApplications.role, UserRole.REFEREE),
    ];
    if (statusFilter && statusFilter.toUpperCase() !== "ALL") {
      conditions.push(eq(roleApplications.status, statusFilter.toUpperCase()));
    }

    const rows = await db
      .select({
        id: roleApplications.id,
        userId: roleApplications.userId,
        athleteId: roleApplications.athleteId,
        targetIssuerType: roleApplications.targetIssuerType,
        targetTeamId: roleApplications.targetTeamId,
        role: roleApplications.role,
        status: roleApplications.status,
        experienceDetails: roleApplications.experienceDetails,
        certificationNumber: roleApplications.certificationNumber,
        reviewNotes: roleApplications.reviewNotes,
        decidedByLabel: roleApplications.decidedByLabel,
        adminOverrideReason: roleApplications.adminOverrideReason,
        reviewedAt: roleApplications.reviewedAt,
        createdAt: roleApplications.createdAt,
        userFullName: users.fullName,
        displayName: athleteProfiles.displayName,
        city: athleteProfiles.city,
        province: athleteProfiles.province,
        profilePhoto: athleteProfiles.profilePhoto,
      })
      .from(roleApplications)
      .leftJoin(users, eq(roleApplications.userId, users.id))
      .leftJoin(athleteProfiles, eq(roleApplications.userId, athleteProfiles.userId))
      .where(and(...conditions))
      .orderBy(desc(roleApplications.createdAt));

    return rows.map((r) => ({
      id: r.id,
      userId: r.userId,
      athleteId: r.athleteId,
      targetIssuerType: "TEAM",
      targetTeamId: r.targetTeamId,
      targetTeamName: team.name,
      targetIssuerDisplayName: team.name,
      role: r.role,
      status: r.status,
      experienceDetails: r.experienceDetails,
      certificationNumber: r.certificationNumber,
      reviewNotes: r.reviewNotes,
      decidedByLabel: r.decidedByLabel,
      adminOverrideReason: r.adminOverrideReason,
      reviewedAt: r.reviewedAt,
      createdAt: r.createdAt,
      fullName: r.displayName || r.userFullName || "Registered Athlete",
      displayName: r.displayName || r.userFullName || "Registered Athlete",
      city: r.city,
      province: r.province,
      profilePhoto: r.profilePhoto,
    }));
  }

  static async reviewRequest(
    actorUserId: string,
    actorRole: string,
    teamId: string,
    requestId: string,
    input: {
      decision: "APPROVE" | "REJECT";
      certificationLevel?: string;
      reviewNotes?: string;
      notes?: string;
    }
  ) {
    const { team, isAdmin } = await this.assertCaptainOrAdmin(actorUserId, actorRole, teamId);

    if (!isAdmin) {
      const eligibility = await this.evaluateEligibility(teamId);
      if (!eligibility.eligible) {
        throw new ForbiddenError(
          eligibility.primaryReason || "This team is not yet eligible to certify referees.",
          {
            code: "TEAM_NOT_ELIGIBLE",
            details: eligibility as any,
          }
        );
      }
    }

    if (!UUID_RE.test(requestId)) {
      throw new BadRequestError("Invalid request ID format.");
    }

    const [request] = await db
      .select()
      .from(roleApplications)
      .where(
        and(
          eq(roleApplications.id, requestId),
          eq(roleApplications.targetTeamId, teamId),
          eq(roleApplications.role, UserRole.REFEREE)
        )
      )
      .limit(1);

    if (!request) {
      throw new NotFoundError("Referee request not found for this team.");
    }
    if (request.status !== "PENDING") {
      throw new BadRequestError(`This request has already been reviewed (status: ${request.status}).`);
    }
    if (request.userId === actorUserId) {
      throw new ForbiddenError("Captains cannot certify or approve their own referee request.");
    }

    const isApprove = input.decision === "APPROVE";
    const reasonText = (input.reviewNotes || input.notes || "").trim();

    if (!isApprove && reasonText.length < 3) {
      throw new BadRequestError("A concise reason is required when declining a referee request.");
    }

    if (isApprove) {
      await IdentityVerificationService.assertRefereeCertificationEligibility({
        athleteUserId: request.userId,
        contextLabel: "team referee certification",
      });
    }

    const now = new Date();
    const nextStatus = isApprove ? "APPROVED" : "REJECTED";
    const decidedByLabel = isAdmin ? `Admin (${team.name})` : `${team.name} Captain`;

    const [updatedRequest] = await db
      .update(roleApplications)
      .set({
        status: nextStatus,
        reviewerId: actorUserId,
        reviewedAt: now,
        reviewNotes: reasonText || null,
        decidedByLabel,
        updatedAt: now,
      })
      .where(eq(roleApplications.id, requestId))
      .returning();

    let certification: any = null;
    let roleGrant: any = null;

    if (isApprove) {
      const level = (input.certificationLevel || "Team Certified Referee").trim();

      const [existingActive] = await db
        .select()
        .from(refereeCertifications)
        .where(
          and(
            eq(refereeCertifications.userId, request.userId),
            eq(refereeCertifications.issuingTeamId, team.id),
            eq(refereeCertifications.status, "ACTIVE")
          )
        )
        .limit(1);

      if (existingActive) {
        const [updatedCert] = await db
          .update(refereeCertifications)
          .set({
            issuerType: "TEAM",
            certificationLevel: level,
            issuingBody: team.name,
            issuedByUserId: actorUserId,
            issuedAt: now,
            notes: reasonText || null,
            updatedAt: now,
          })
          .where(eq(refereeCertifications.id, existingActive.id))
          .returning();
        certification = updatedCert;
      } else {
        const [insertedCert] = await db
          .insert(refereeCertifications)
          .values({
            userId: request.userId,
            athleteId: request.athleteId || null,
            issuerType: "TEAM",
            issuingOrganizationId: null,
            issuingTeamId: team.id,
            issuedByUserId: actorUserId,
            certificationLevel: level,
            issuedAt: now,
            issuingBody: team.name,
            status: "ACTIVE",
            notes: reasonText || null,
          })
          .returning();
        certification = insertedCert;
      }

      roleGrant = await UserRoleService.grantRole(
        request.userId,
        UserRole.REFEREE,
        actorUserId,
        {
          issuerType: "TEAM",
          issuingTeamId: team.id,
          issuingTeamName: team.name,
          certificationId: certification.id,
          applicationId: request.id,
          approvedAt: now.toISOString(),
        }
      );
    }

    await auditLedgerService.logEvent({
      actorId: actorUserId,
      entityType: "ROLE_APPLICATION",
      entityId: request.id,
      action: isApprove ? "TEAM_REFEREE_CERT_APPROVED" : "TEAM_REFEREE_CERT_DECLINED",
      payload: {
        teamId: team.id,
        teamName: team.name,
        targetUserId: request.userId,
        certificationId: certification?.id ?? null,
        reason: reasonText || null,
      },
    }).catch((err) => logger.warn({ err }, "Failed to log team cert decision to audit ledger"));

    try {
      const { NotificationService } = await import("./notification.js");
      await NotificationService.createNotification({
        userId: request.userId,
        title: isApprove
          ? `Referee Certification Issued by ${team.name}`
          : `Team Referee Request Update`,
        content: isApprove
          ? `${team.name} approved your referee certification request. You are now ${formatIssuerBadgeLabel({ issuerType: "TEAM", issuerDisplayName: team.name })}.`
          : `${team.name} declined your referee certification request. Reason: ${reasonText}`,
        priority: isApprove ? "HIGH" : "MEDIUM",
        category: "SYSTEM",
        metadata: {
          issuerType: "TEAM",
          teamId: team.id,
          teamName: team.name,
          requestId: request.id,
          certificationId: certification?.id ?? null,
        },
      });
    } catch (err) {
      logger.warn({ err, requestId }, "Failed to send team cert notification");
    }

    return {
      request: {
        ...updatedRequest,
        targetIssuerType: "TEAM",
        targetTeamName: team.name,
      },
      certification: certification
        ? {
            ...certification,
            issuerType: "TEAM",
            issuerTeamId: team.id,
            issuerDisplayName: team.name,
            badgeLabel: formatIssuerBadgeLabel({ issuerType: "TEAM", issuerDisplayName: team.name }),
          }
        : null,
      roleGrant,
    };
  }

  static async grantCertification(
    actorUserId: string,
    actorRole: string,
    teamId: string,
    input: {
      userId?: string;
      athleteId?: string;
      certificationLevel?: string;
      notes?: string;
    }
  ) {
    const { team, isAdmin } = await this.assertCaptainOrAdmin(actorUserId, actorRole, teamId);

    if (!isAdmin) {
      const eligibility = await this.evaluateEligibility(teamId);
      if (!eligibility.eligible) {
        throw new ForbiddenError(
          eligibility.primaryReason || "This team is not yet eligible to certify referees.",
          {
            code: "TEAM_NOT_ELIGIBLE",
            details: eligibility as any,
          }
        );
      }
    }

    let targetUserId = input.userId?.trim() || null;
    let targetAthleteId = input.athleteId?.trim() || null;

    if (targetAthleteId && !targetUserId) {
      const [profile] = await db
        .select({ id: athleteProfiles.id, userId: athleteProfiles.userId })
        .from(athleteProfiles)
        .where(eq(athleteProfiles.id, targetAthleteId))
        .limit(1);
      if (profile) {
        targetUserId = profile.userId;
        targetAthleteId = profile.id;
      }
    }

    if (!targetUserId || !UUID_RE.test(targetUserId)) {
      throw new NotFoundError("Target athlete user account not found.");
    }

    if (targetUserId === actorUserId) {
      throw new ForbiddenError("Captains cannot certify themselves as referees.");
    }

    await IdentityVerificationService.assertRefereeCertificationEligibility({
      athleteUserId: targetUserId,
      contextLabel: "team referee certification",
    });

    const [existingActive] = await db
      .select({ id: refereeCertifications.id })
      .from(refereeCertifications)
      .where(
        and(
          eq(refereeCertifications.userId, targetUserId),
          eq(refereeCertifications.issuingTeamId, team.id),
          eq(refereeCertifications.status, "ACTIVE")
        )
      )
      .limit(1);

    if (existingActive) {
      throw new ConflictError(`This athlete already holds an active referee certification from ${team.name}.`);
    }

    const now = new Date();
    const level = (input.certificationLevel || "Team Certified Referee").trim();

    const [certification] = await db
      .insert(refereeCertifications)
      .values({
        userId: targetUserId,
        athleteId: targetAthleteId,
        issuerType: "TEAM",
        issuingOrganizationId: null,
        issuingTeamId: team.id,
        issuedByUserId: actorUserId,
        certificationLevel: level,
        issuedAt: now,
        issuingBody: team.name,
        status: "ACTIVE",
        notes: input.notes?.trim() || null,
      })
      .returning();

    const roleGrant = await UserRoleService.grantRole(
      targetUserId,
      UserRole.REFEREE,
      actorUserId,
      {
        issuerType: "TEAM",
        issuingTeamId: team.id,
        issuingTeamName: team.name,
        certificationId: certification.id,
        grantedDirectly: true,
        grantedAt: now.toISOString(),
      }
    );

    await auditLedgerService.logEvent({
      actorId: actorUserId,
      entityType: "REFEREE_CERTIFICATION",
      entityId: certification.id,
      action: "TEAM_REFEREE_CERT_GRANTED",
      payload: {
        teamId: team.id,
        teamName: team.name,
        targetUserId,
        certificationLevel: level,
      },
    }).catch((err) => logger.warn({ err }, "Failed to log team cert grant to audit ledger"));

    return {
      certification: {
        ...certification,
        issuerType: "TEAM",
        issuerTeamId: team.id,
        issuerDisplayName: team.name,
        badgeLabel: formatIssuerBadgeLabel({ issuerType: "TEAM", issuerDisplayName: team.name }),
      },
      roleGrant,
    };
  }

  static async listCertifications(
    actorUserId: string,
    actorRole: string,
    teamId: string
  ) {
    const { team } = await this.assertCaptainOrAdmin(actorUserId, actorRole, teamId);

    const rows = await db
      .select({
        id: refereeCertifications.id,
        userId: refereeCertifications.userId,
        athleteId: refereeCertifications.athleteId,
        issuerType: refereeCertifications.issuerType,
        issuingTeamId: refereeCertifications.issuingTeamId,
        certificationLevel: refereeCertifications.certificationLevel,
        issuedAt: refereeCertifications.issuedAt,
        status: refereeCertifications.status,
        notes: refereeCertifications.notes,
        revokedReason: refereeCertifications.revokedReason,
        revokedAt: refereeCertifications.revokedAt,
        userFullName: users.fullName,
        displayName: athleteProfiles.displayName,
        city: athleteProfiles.city,
        profilePhoto: athleteProfiles.profilePhoto,
      })
      .from(refereeCertifications)
      .leftJoin(users, eq(refereeCertifications.userId, users.id))
      .leftJoin(athleteProfiles, eq(refereeCertifications.userId, athleteProfiles.userId))
      .where(eq(refereeCertifications.issuingTeamId, teamId))
      .orderBy(desc(refereeCertifications.issuedAt));

    return rows.map((r) => ({
      ...r,
      issuerType: "TEAM",
      issuerTeamId: team.id,
      issuerDisplayName: team.name,
      badgeLabel: formatIssuerBadgeLabel({ issuerType: "TEAM", issuerDisplayName: team.name }),
      fullName: r.displayName || r.userFullName || "Certified Referee",
      displayName: r.displayName || r.userFullName || "Certified Referee",
    }));
  }

  static async revokeCertification(
    actorUserId: string,
    actorRole: string,
    teamId: string,
    certId: string,
    reason: string
  ) {
    const { team } = await this.assertCaptainOrAdmin(actorUserId, actorRole, teamId);
    const cleanedReason = (reason || "").trim();
    if (cleanedReason.length < 3) {
      throw new BadRequestError("A concise reason is required to revoke a certification.");
    }

    const [existing] = await db
      .select()
      .from(refereeCertifications)
      .where(
        and(
          eq(refereeCertifications.id, certId),
          eq(refereeCertifications.issuingTeamId, team.id)
        )
      )
      .limit(1);

    if (!existing) {
      throw new NotFoundError("Certification not found for this team.");
    }

    const now = new Date();
    const [updated] = await db
      .update(refereeCertifications)
      .set({
        status: "REVOKED",
        revokedReason: cleanedReason,
        revokedAt: now,
        updatedAt: now,
      })
      .where(eq(refereeCertifications.id, certId))
      .returning();

    await auditLedgerService.logEvent({
      actorId: actorUserId,
      entityType: "REFEREE_CERTIFICATION",
      entityId: certId,
      action: "TEAM_REFEREE_CERT_REVOKED",
      payload: {
        teamId: team.id,
        teamName: team.name,
        targetUserId: existing.userId,
        reason: cleanedReason,
      },
    }).catch((err) => logger.warn({ err }, "Failed to log team cert revocation to audit ledger"));

    return {
      ...updated,
      issuerType: "TEAM",
      issuerTeamId: team.id,
      issuerDisplayName: team.name,
      badgeLabel: formatIssuerBadgeLabel({ issuerType: "TEAM", issuerDisplayName: team.name }),
    };
  }
}
