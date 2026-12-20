import { describe, it, expect, beforeEach, vi } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { UserRole } from "@armsphere/types";
import { generateAccessToken } from "@armsphere/cryptography";
import env from "../config/env.js";
import {
  TEAM_REFEREE_CERT_ELIGIBILITY,
  formatIssuerBadgeLabel,
  normalizeIssuerType,
  buildShortCodeFromName,
  resolveCertIssuerMeta,
} from "../services/certificationHelpers.js";
import { auditLedgerService } from "../services/auditLedger.js";

function bearer(role: UserRole | string, userId: string, orgId?: string, orgName?: string) {
  if (orgId) {
    return `Bearer ${generateAccessToken(
      { sub: orgId, orgId, orgName: orgName || "Organization", role: "TOURNAMENT_OPERATOR" } as any,
      undefined,
      "TOURNAMENT_OPERATOR",
      env.JWT_ACCESS_SECRET
    )}`;
  }
  return `Bearer ${generateAccessToken(userId, `${userId}@armsphere.com`, role as UserRole, env.JWT_ACCESS_SECRET)}`;
}

describe("ORG-CERT-03 — Issuer-Based Referee Certifications, Team Eligibility, Routing, Admin Override & Verification Gates", () => {
  const adminId = "90000000-0000-4000-8000-000000000001";
  const orgAId = "10000000-0000-4000-8000-00000000000a";
  const orgBId = "10000000-0000-4000-8000-00000000000b";

  const teamEligibleId = "20000000-0000-4000-8000-000000000001";
  const teamDummyId = "20000000-0000-4000-8000-000000000002";
  const teamOtherId = "20000000-0000-4000-8000-000000000003";

  const captainUserId = "30000000-0000-4000-8000-000000000001";
  const captainAthleteId = "40000000-0000-4000-8000-000000000001";

  const verifiedUserId = "30000000-0000-4000-8000-000000000002";
  const verifiedAthleteId = "40000000-0000-4000-8000-000000000002";

  const unverifiedUserId = "30000000-0000-4000-8000-000000000003";
  const unverifiedAthleteId = "40000000-0000-4000-8000-000000000003";

  const otherCaptainUserId = "30000000-0000-4000-8000-000000000004";
  const otherCaptainAthleteId = "40000000-0000-4000-8000-000000000004";

  const dummyMember5UserId = "30000000-0000-4000-8000-000000000005";
  const dummyMember5AthleteId = "40000000-0000-4000-8000-000000000005";

  const dummyMember6UserId = "30000000-0000-4000-8000-000000000006";
  const dummyMember6AthleteId = "40000000-0000-4000-8000-000000000006";

  beforeEach(() => {
    vi.restoreAllMocks();
    testDbStore.users = [];
    testDbStore.athleteProfiles = [];
    testDbStore.athleteVerifications = [];
    testDbStore.organizations = [];
    testDbStore.teams = [];
    testDbStore.teamMembers = [];
    testDbStore.teamChallenges = [];
    testDbStore.roleApplications = [];
    testDbStore.refereeCertifications = [];
    testDbStore.auditEvents = [];
    testDbStore.auditLogs = [];
    testDbStore.notifications = [];

    const oldDate = new Date(Date.now() - 45 * 24 * 60 * 60 * 1000);
    const recentDate = new Date(Date.now() - 2 * 24 * 60 * 60 * 1000);

    testDbStore.organizations.push(
      {
        id: orgAId,
        name: "Pakistan Armwrestling League",
        slug: "pal",
        abbreviation: "PAL",
        province: "Punjab",
        city: "Lahore",
        status: "APPROVED",
        isActive: true,
        createdAt: oldDate,
      },
      {
        id: orgBId,
        name: "Sindh Grip Federation",
        slug: "sgf",
        abbreviation: "SGF",
        province: "Sindh",
        city: "Karachi",
        status: "APPROVED",
        isActive: true,
        createdAt: oldDate,
      }
    );

    const makeUser = (id: string, name: string, role: UserRole, phoneStatus: string) => ({
      id,
      email: `${id}@armsphere.com`,
      username: name.toLowerCase().replace(/\s+/g, "_"),
      fullName: name,
      role,
      isActive: true,
      phoneVerificationStatus: phoneStatus,
      city: "Lahore",
      province: "Punjab",
      createdAt: oldDate,
    });

    testDbStore.users.push(
      makeUser(adminId, "System Admin", UserRole.SYSTEM_ADMIN, "VERIFIED"),
      makeUser(captainUserId, "Captain Khan", UserRole.ATHLETE, "VERIFIED"),
      makeUser(verifiedUserId, "Verified Ali", UserRole.ATHLETE, "VERIFIED"),
      makeUser(unverifiedUserId, "Unverified Bilal", UserRole.ATHLETE, "UNVERIFIED"),
      makeUser(otherCaptainUserId, "Other Captain", UserRole.ATHLETE, "VERIFIED"),
      makeUser(dummyMember5UserId, "Member Five", UserRole.ATHLETE, "VERIFIED"),
      makeUser(dummyMember6UserId, "Member Six", UserRole.ATHLETE, "UNVERIFIED")
    );

    const makeProfile = (id: string, userId: string, displayName: string) => ({
      id,
      userId,
      displayName,
      city: "Lahore",
      province: "Punjab",
      weightClass: "75kg",
      rightArmElo: 1250,
      leftArmElo: 1180,
      isDeleted: false,
      createdAt: oldDate,
    });

    testDbStore.athleteProfiles.push(
      makeProfile(captainAthleteId, captainUserId, "Captain Khan"),
      makeProfile(verifiedAthleteId, verifiedUserId, "Verified Ali"),
      makeProfile(unverifiedAthleteId, unverifiedUserId, "Unverified Bilal"),
      makeProfile(otherCaptainAthleteId, otherCaptainUserId, "Other Captain"),
      makeProfile(dummyMember5AthleteId, dummyMember5UserId, "Member Five"),
      makeProfile(dummyMember6AthleteId, dummyMember6UserId, "Member Six")
    );

    // Tier 2 verified athletes (athleteVerifications.athleteId references users.id)
    testDbStore.athleteVerifications.push(
      { id: "v-1", athleteId: captainUserId, status: "VERIFIED", createdAt: oldDate },
      { id: "v-2", athleteId: verifiedUserId, status: "VERIFIED", createdAt: oldDate },
      { id: "v-3", athleteId: otherCaptainUserId, status: "VERIFIED", createdAt: oldDate },
      { id: "v-4", athleteId: dummyMember5UserId, status: "VERIFIED", createdAt: oldDate }
    );

    testDbStore.teams.push(
      {
        id: teamEligibleId,
        name: "Iron Grip Lahore",
        city: "Lahore",
        captainId: captainAthleteId,
        createdAt: oldDate,
      },
      {
        id: teamDummyId,
        name: "Solo Dummy Team",
        city: "Islamabad",
        captainId: verifiedAthleteId,
        createdAt: recentDate,
      },
      {
        id: teamOtherId,
        name: "Karachi Titans",
        city: "Karachi",
        captainId: otherCaptainAthleteId,
        createdAt: oldDate,
      }
    );

    // Eligible team: 5 active members (4 verified), >= 2 completed team matches, 45 days old
    testDbStore.teamMembers.push(
      { id: "tm-1", teamId: teamEligibleId, athleteId: captainAthleteId, role: "CAPTAIN", status: "ACTIVE" },
      { id: "tm-2", teamId: teamEligibleId, athleteId: verifiedAthleteId, role: "MEMBER", status: "ACTIVE" },
      { id: "tm-3", teamId: teamEligibleId, athleteId: otherCaptainAthleteId, role: "MEMBER", status: "ACTIVE" },
      { id: "tm-4", teamId: teamEligibleId, athleteId: dummyMember5AthleteId, role: "MEMBER", status: "ACTIVE" },
      { id: "tm-5", teamId: teamEligibleId, athleteId: dummyMember6AthleteId, role: "MEMBER", status: "ACTIVE" },
      // Dummy team: only 1 member
      { id: "tm-d1", teamId: teamDummyId, athleteId: verifiedAthleteId, role: "CAPTAIN", status: "ACTIVE" },
      // Other team
      { id: "tm-o1", teamId: teamOtherId, athleteId: otherCaptainAthleteId, role: "CAPTAIN", status: "ACTIVE" }
    );

    testDbStore.teamChallenges.push(
      {
        id: "tc-1",
        challengerTeamId: teamEligibleId,
        opponentTeamId: teamOtherId,
        status: "COMPLETED",
        createdAt: oldDate,
      },
      {
        id: "tc-2",
        challengerTeamId: teamOtherId,
        opponentTeamId: teamEligibleId,
        status: "COMPLETED",
        createdAt: oldDate,
      }
    );
  });

  describe("1. Certification helpers & legacy issuer mapping", () => {
    it("normalizes issuer types and formats accurate issuer badges", () => {
      expect(normalizeIssuerType("ARMSPHERE")).toBe("ARMSPHERE");
      expect(normalizeIssuerType("organization")).toBe("ORGANIZATION");
      expect(normalizeIssuerType("team")).toBe("TEAM");
      expect(normalizeIssuerType(null)).toBe("ARMSPHERE");

      expect(buildShortCodeFromName("Pakistan Armwrestling League")).toBe("PAL");
      expect(formatIssuerBadgeLabel({ issuerType: "ARMSPHERE" })).toBe("Certified by ArmSphere");
      expect(
        formatIssuerBadgeLabel({
          issuerType: "ORGANIZATION",
          issuerDisplayName: "Pakistan Armwrestling League",
        })
      ).toBe("Certified by Pakistan Armwrestling League");
      expect(
        formatIssuerBadgeLabel({
          issuerType: "TEAM",
          issuerDisplayName: "Iron Grip Lahore",
        })
      ).toBe("Certified by Iron Grip Lahore");

      const legacyMeta = resolveCertIssuerMeta({
        issuingOrganizationId: orgAId,
        organizationName: "Pakistan Armwrestling League",
        organizationAbbreviation: "PAL",
        issuingBody: "PROVINCIAL",
      });
      expect(legacyMeta.issuerType).toBe("ORGANIZATION");
      expect(legacyMeta.issuerDisplayName).toBe("Pakistan Armwrestling League");
      expect(legacyMeta.issuerAbbreviation).toBe("PAL");
      expect(legacyMeta.badgeLabel).toBe("Certified by PAL");
    });
  });

  describe("2. Verification Gate Matrix (Blocked vs. Allowed)", () => {
    it("blocks unverified athletes from applying for REFEREE role", async () => {
      const res = await request(app)
        .post("/auth/roles/apply")
        .set("Authorization", bearer(UserRole.ATHLETE, unverifiedUserId))
        .send({
          role: "REFEREE",
          targetIssuerType: "ARMSPHERE",
          experienceDetails: "Want to become a referee right away.",
        });

      expect(res.status).toBe(403);
      expect(JSON.stringify(res.body)).toContain("VERIFICATION_REQUIRED");
    });

    it("blocks Organization direct grant and Admin issue for unverified athletes", async () => {
      const orgRes = await request(app)
        .post(`/organizations/${orgAId}/certifications/grant`)
        .set("Authorization", bearer("TOURNAMENT_OPERATOR", orgAId, orgAId, "Pakistan Armwrestling League"))
        .send({
          athleteId: unverifiedAthleteId,
          certificationLevel: "Official Referee",
        });
      expect(orgRes.status).toBe(403);
      expect(JSON.stringify(orgRes.body)).toContain("VERIFICATION_REQUIRED");

      const adminRes = await request(app)
        .post(`/referees/${unverifiedUserId}/certifications`)
        .set("Authorization", bearer(UserRole.SYSTEM_ADMIN, adminId))
        .send({
          certificationLevel: "Official Referee",
          issuedAt: new Date().toISOString(),
          issuingBody: "ArmSphere",
        });
      expect(adminRes.status).toBe(403);
      expect(JSON.stringify(adminRes.body)).toContain("VERIFICATION_REQUIRED");
    });

    it("blocks Team direct grant for unverified athletes", async () => {
      const res = await request(app)
        .post(`/social/teams/${teamEligibleId}/certifications/grant`)
        .set("Authorization", bearer(UserRole.ATHLETE, captainUserId))
        .send({
          userId: unverifiedUserId,
          certificationLevel: "Official Referee",
        });
      expect(res.status).toBe(403);
      expect(JSON.stringify(res.body)).toContain("VERIFICATION_REQUIRED");
    });

    it("still allows unverified athletes to create casual Peer 1v1 matches", async () => {
      const res = await request(app)
        .post("/api/v1/matches/peer")
        .set("Authorization", bearer(UserRole.ATHLETE, unverifiedUserId))
        .send({
          opponentId: verifiedAthleteId,
          arm: "RIGHT",
          format: "BO3",
          scoreA: 2,
          scoreB: 0,
          winnerId: unverifiedAthleteId,
        });

      expect(res.status).not.toBe(403);
      expect(JSON.stringify(res.body)).not.toContain("VERIFICATION_REQUIRED");
    });
  });

  describe("3. Team Eligibility Threshold & Self-Certification Guard", () => {
    it("exposes eligible teams and rejects dummy 1-member teams with exact reasons", async () => {
      expect(TEAM_REFEREE_CERT_ELIGIBILITY).toEqual({
        minTotalMembers: 5,
        minVerifiedMembers: 3,
        minCompletedTeamMatches: 2,
        minTeamAgeDays: 30,
      });

      const listRes = await request(app)
        .get("/social/teams/eligible-issuers")
        .set("Authorization", bearer(UserRole.ATHLETE, verifiedUserId));
      expect(listRes.status).toBe(200);
      const ids = (listRes.body.data || []).map((t: any) => t.id);
      expect(ids).toContain(teamEligibleId);
      expect(ids).not.toContain(teamDummyId);

      const applyDummyRes = await request(app)
        .post("/auth/roles/apply")
        .set("Authorization", bearer(UserRole.ATHLETE, verifiedUserId))
        .send({
          role: "REFEREE",
          targetIssuerType: "TEAM",
          targetTeamId: teamDummyId,
          experienceDetails: "Trying to apply to a 1-member dummy team.",
        });
      expect(applyDummyRes.status).toBe(403);
      expect(JSON.stringify(applyDummyRes.body)).toContain("TEAM_NOT_ELIGIBLE");
      expect(JSON.stringify(applyDummyRes.body)).toContain("5 active athletes");
    });

    it("prevents a team captain from self-certifying", async () => {
      const res = await request(app)
        .post(`/social/teams/${teamEligibleId}/certifications/grant`)
        .set("Authorization", bearer(UserRole.ATHLETE, captainUserId))
        .send({
          userId: captainUserId,
          certificationLevel: "Official Referee",
        });
      expect(res.status).toBe(403);
      expect(JSON.stringify(res.body).toLowerCase()).toContain("themselves");
    });
  });

  describe("4. Scoped Routing, Duplicate Prevention & Org/Team Oversight", () => {
    it("blocks duplicate PENDING applications to the exact same issuer but allows different issuers", async () => {
      const first = await request(app)
        .post("/auth/roles/apply")
        .set("Authorization", bearer(UserRole.ATHLETE, verifiedUserId))
        .send({
          role: "REFEREE",
          targetIssuerType: "ORGANIZATION",
          targetOrganizationId: orgAId,
          experienceDetails: "Experienced regional table official.",
        });
      expect(first.status).toBe(201);

      const duplicate = await request(app)
        .post("/auth/roles/apply")
        .set("Authorization", bearer(UserRole.ATHLETE, verifiedUserId))
        .send({
          role: "REFEREE",
          targetIssuerType: "ORGANIZATION",
          targetOrganizationId: orgAId,
          experienceDetails: "Duplicate request to same organization.",
        });
      expect([400, 409]).toContain(duplicate.status);

      const differentIssuer = await request(app)
        .post("/auth/roles/apply")
        .set("Authorization", bearer(UserRole.ATHLETE, verifiedUserId))
        .send({
          role: "REFEREE",
          targetIssuerType: "TEAM",
          targetTeamId: teamEligibleId,
          experienceDetails: "Also applying to my eligible team.",
        });
      expect(differentIssuer.status).toBe(201);
    });

    it("enforces strict Organization and Team isolation while Admin sees all routed applications", async () => {
      const orgApp = await request(app)
        .post("/auth/roles/apply")
        .set("Authorization", bearer(UserRole.ATHLETE, verifiedUserId))
        .send({
          role: "REFEREE",
          targetIssuerType: "ORGANIZATION",
          targetOrganizationId: orgAId,
          experienceDetails: "Applying to PAL specifically.",
        });
      expect(orgApp.status).toBe(201);

      // Org B cannot access Org A's certification requests
      const crossOrg = await request(app)
        .get(`/organizations/${orgAId}/certifications/requests`)
        .set("Authorization", bearer("TOURNAMENT_OPERATOR", orgBId, orgBId, "Sindh Grip Federation"));
      expect(crossOrg.status).toBe(403);

      // Team Other captain cannot access Team Eligible's certification requests
      const crossTeam = await request(app)
        .get(`/social/teams/${teamEligibleId}/certifications/requests`)
        .set("Authorization", bearer(UserRole.ATHLETE, otherCaptainUserId));
      expect(crossTeam.status).toBe(403);

      // Admin sees ALL applications with routing metadata
      const adminList = await request(app)
        .get("/admin/roles/applications")
        .set("Authorization", bearer(UserRole.SYSTEM_ADMIN, adminId));
      expect(adminList.status).toBe(200);
      const list = adminList.body.data || [];
      expect(list.length).toBeGreaterThanOrEqual(1);
      expect(list[0].targetIssuerType).toBe("ORGANIZATION");
      expect(list[0].targetIssuerRouteLabel || list[0].targetIssuerDisplayName).toBeTruthy();
    });
  });

  describe("5. Admin Master Override, Hash-Chained Audit Ledger & Notifications", () => {
    it("overrides a rejected team application to APPROVED, logs SHA-256 audit chain, notifies athlete & captain", async () => {
      const appRes = await request(app)
        .post("/auth/roles/apply")
        .set("Authorization", bearer(UserRole.ATHLETE, verifiedUserId))
        .send({
          role: "REFEREE",
          targetIssuerType: "TEAM",
          targetTeamId: teamEligibleId,
          experienceDetails: "Team referee application for override test.",
        });
      expect(appRes.status).toBe(201);
      const applicationId = appRes.body.data.id;

      // Team captain declines with valid reason
      const declineRes = await request(app)
        .post(`/social/teams/${teamEligibleId}/certifications/requests/${applicationId}/review`)
        .set("Authorization", bearer(UserRole.ATHLETE, captainUserId))
        .send({
          decision: "REJECT",
          reviewNotes: "Needs one more clinic session",
        });
      expect(declineRes.status).toBe(200);

      // Override requires reason >= 5 chars
      const badOverride = await request(app)
        .post(`/admin/roles/applications/${applicationId}/override`)
        .set("Authorization", bearer(UserRole.SYSTEM_ADMIN, adminId))
        .send({
          decision: "APPROVED",
          reason: "no",
        });
      expect(badOverride.status).toBe(400);

      // Valid Admin override flips REJECTED -> APPROVED
      const okOverride = await request(app)
        .post(`/admin/roles/applications/${applicationId}/override`)
        .set("Authorization", bearer(UserRole.SYSTEM_ADMIN, adminId))
        .send({
          decision: "APPROVED",
          reason: "Verified official clinic certificate submitted manually",
        });
      expect(okOverride.status).toBe(200);
      expect(okOverride.body.data.application.status).toBe("APPROVED");

      // Active certification exists for athlete
      const certs = testDbStore.refereeCertifications.filter(
        (c: any) => c.userId === verifiedUserId && c.status === "ACTIVE"
      );
      expect(certs.length).toBeGreaterThanOrEqual(1);

      // Audit chain integrity verified
      expect(testDbStore.auditEvents.length).toBeGreaterThan(0);
      const chainResult = await auditLedgerService.verifyChainIntegrity();
      expect(chainResult.valid).toBe(true);

      // Athlete notified
      expect(
        testDbStore.notifications.some((n: any) => n.userId === verifiedUserId)
      ).toBe(true);
    });
  });

  describe("6. Admin Referees Issuer Payload & Real DB Persistence", () => {
    it("returns issuer fields (no fake PROVINCIAL) and persists updateRefereeLicense edits", async () => {
      testDbStore.users.push({
        id: "30000000-0000-4000-8000-000000000099",
        email: "ref99@armsphere.com",
        username: "ref_99",
        fullName: "Referee NinetyNine",
        role: UserRole.REFEREE,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
        city: "Lahore",
        province: "Punjab",
      });

      const listRes = await request(app)
        .get("/admin/referees")
        .set("Authorization", bearer(UserRole.SYSTEM_ADMIN, adminId));
      expect(listRes.status).toBe(200);
      const refRow = (listRes.body.data || []).find(
        (r: any) => r.id === "30000000-0000-4000-8000-000000000099"
      );
      expect(refRow).toBeDefined();
      expect(refRow.licenseTier).not.toBe("PROVINCIAL");

      const updateRes = await request(app)
        .post(`/admin/referees/${refRow.id}/license`)
        .set("Authorization", bearer(UserRole.SYSTEM_ADMIN, adminId))
        .send({
          certification: "Senior Referee",
          status: "ACTIVE",
        });
      expect(updateRes.status).toBe(200);

      const persisted = testDbStore.refereeCertifications.find(
        (c: any) => c.userId === refRow.id && c.status === "ACTIVE"
      );
      expect(persisted).toBeDefined();
      expect(persisted.certificationLevel).toBe("Senior Referee");
    });
  });
});
