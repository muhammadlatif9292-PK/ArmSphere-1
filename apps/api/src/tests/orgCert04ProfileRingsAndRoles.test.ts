import { describe, it, expect, beforeEach } from "vitest";
import { testDbStore } from "./setup.js";
import { UserRole } from "@armsphere/types";
import { UserRoleService } from "../services/userRole.js";
import { AthleteService } from "../services/athlete.js";
import { RankingsService } from "../services/rankings.js";
import { MatchService } from "../services/match.js";

describe("ORG-CERT-04 — Backend Ring Flags, Issuer Hydration & Pending Issuer Enrichment", () => {
  const verifiedRefUserId = "61000000-0000-4000-8000-000000000001";
  const verifiedRefAthleteId = "62000000-0000-4000-8000-000000000001";
  const verifiedOnlyUserId = "61000000-0000-4000-8000-000000000002";
  const verifiedOnlyAthleteId = "62000000-0000-4000-8000-000000000002";
  const unverifiedUserId = "61000000-0000-4000-8000-000000000003";
  const unverifiedAthleteId = "62000000-0000-4000-8000-000000000003";
  const orgId = "63000000-0000-4000-8000-000000000001";

  beforeEach(() => {
    RankingsService.clearCache();
    testDbStore.users = [];
    testDbStore.athleteProfiles = [];
    testDbStore.athleteVerifications = [];
    testDbStore.organizations = [];
    testDbStore.teams = [];
    testDbStore.roleApplications = [];
    testDbStore.userRoleGrants = [];
    testDbStore.refereeCertifications = [];
    testDbStore.matches = [];

    const now = new Date();
    testDbStore.organizations.push({
      id: orgId,
      name: "Pakistan Armwrestling League",
      slug: "pal",
      abbreviation: "PAL",
      logoUrl: "https://cdn.armsphere.test/pal-crest.webp",
      status: "APPROVED",
      isActive: true,
      createdAt: now,
    });

    testDbStore.users.push(
      {
        id: verifiedRefUserId,
        email: "dual@armsphere.test",
        fullName: "Hamad Dual",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
        createdAt: now,
      },
      {
        id: verifiedOnlyUserId,
        email: "verified@armsphere.test",
        fullName: "Bilal Verified",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
        createdAt: now,
      },
      {
        id: unverifiedUserId,
        email: "unverified@armsphere.test",
        fullName: "Saad Unverified",
        role: UserRole.ATHLETE,
        isActive: true,
        phoneVerificationStatus: "UNVERIFIED",
        createdAt: now,
      }
    );

    testDbStore.athleteProfiles.push(
      {
        id: verifiedRefAthleteId,
        userId: verifiedRefUserId,
        displayName: "Hamad Dual",
        city: "Lahore",
        province: "Punjab",
        weightClass: "75kg",
        rightArmElo: 1450,
        leftArmElo: 1390,
        isSearchable: true,
        isDeleted: false,
        createdAt: now,
      },
      {
        id: verifiedOnlyAthleteId,
        userId: verifiedOnlyUserId,
        displayName: "Bilal Verified",
        city: "Karachi",
        province: "Sindh",
        weightClass: "85kg",
        rightArmElo: 1350,
        leftArmElo: 1300,
        isSearchable: true,
        isDeleted: false,
        createdAt: now,
      },
      {
        id: unverifiedAthleteId,
        userId: unverifiedUserId,
        displayName: "Saad Unverified",
        city: "Quetta",
        province: "Balochistan",
        weightClass: "75kg",
        rightArmElo: 1200,
        leftArmElo: 1200,
        isSearchable: true,
        isDeleted: false,
        createdAt: now,
      }
    );

    testDbStore.athleteVerifications.push(
      { id: "ver-1", athleteId: verifiedRefUserId, status: "VERIFIED", createdAt: now },
      { id: "ver-2", athleteId: verifiedOnlyUserId, status: "VERIFIED", createdAt: now }
    );

    testDbStore.userRoleGrants.push({
      id: "grant-1",
      userId: verifiedRefUserId,
      role: UserRole.REFEREE,
      status: "ACTIVE",
      grantedAt: now,
    });

    testDbStore.refereeCertifications.push({
      id: "cert-1",
      userId: verifiedRefUserId,
      issuerType: "ORGANIZATION",
      issuingOrganizationId: orgId,
      issuingBody: "Pakistan Armwrestling League",
      certificationLevel: "OFFICIAL REFEREE",
      status: "ACTIVE",
      issuedAt: now,
      overrideNote: "Verified table track record",
    });

    testDbStore.roleApplications.push({
      id: "app-1",
      userId: verifiedOnlyUserId,
      requestedRole: "REFEREE",
      targetIssuerType: "ORGANIZATION",
      targetOrganizationId: orgId,
      status: "PENDING",
      createdAt: now,
    });
  });

  it("enriches UserRoleService.getUserRolesOverview pending applications with target issuer metadata", async () => {
    const overview = await UserRoleService.getUserRolesOverview(verifiedOnlyUserId);
    expect(overview.pendingApplications).toHaveLength(1);
    expect(overview.pendingApplications[0]).toMatchObject({
      requestedRole: "REFEREE",
      targetIssuerType: "ORGANIZATION",
      targetIssuerDisplayName: "Pakistan Armwrestling League",
      targetIssuerShortLabel: "PAL",
    });
  });

  it("hydrates AthleteService.getProfileByUserId with ring flags and organization logo/badgeLabel", async () => {
    const dualProfile: any = await AthleteService.getProfileByUserId(
      verifiedRefAthleteId,
      verifiedRefUserId,
      "ATHLETE"
    );
    expect(dualProfile.isVerifiedAthlete).toBe(true);
    expect(dualProfile.isCertifiedReferee).toBe(true);
    expect(dualProfile.isRefereeOnlyOfficial).toBe(false);
    expect(dualProfile.verifiedRoles).toContain("REFEREE");
    expect(dualProfile.refereeCertifications[0]).toMatchObject({
      issuerType: "ORGANIZATION",
      issuingOrganizationAbbreviation: "PAL",
      issuingOrganizationLogoUrl: "https://cdn.armsphere.test/pal-crest.webp",
      overrideNote: "Verified table track record",
    });
  });

  it("enriches RankingsService.getLeaderboard items with verification & referee flags", async () => {
    const board = await RankingsService.getLeaderboard({ arm: "RIGHT", limit: 10 });
    const hamad = board.items.find((r: any) => r.athleteId === verifiedRefAthleteId);
    const bilal = board.items.find((r: any) => r.athleteId === verifiedOnlyAthleteId);
    const saad = board.items.find((r: any) => r.athleteId === unverifiedAthleteId);

    expect(hamad).toMatchObject({
      isVerified: true,
      isCertifiedReferee: true,
      isRefereeOnlyOfficial: false,
    });
    expect(bilal).toMatchObject({
      isVerified: true,
      isCertifiedReferee: false,
    });
    expect(saad).toMatchObject({
      isVerified: false,
      isCertifiedReferee: false,
    });
  });

  it("enriches MatchService.enrichMatchRecords with challenger/opponent ring flags", async () => {
    const enriched = await MatchService.enrichMatchRecords([
      {
        id: "m-1",
        challengerId: verifiedRefAthleteId,
        opponentId: unverifiedAthleteId,
        status: "COMPLETED",
      },
    ]);

    expect(enriched[0]).toMatchObject({
      challengerIsVerified: true,
      challengerIsCertifiedReferee: true,
      athleteAIsVerified: true,
      athleteAIsCertifiedReferee: true,
      opponentIsVerified: false,
      opponentIsCertifiedReferee: false,
      athleteBIsVerified: false,
    });
  });
});
