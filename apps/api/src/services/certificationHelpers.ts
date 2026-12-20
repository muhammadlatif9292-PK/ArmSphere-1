export type CertificationIssuerType = "ARMSPHERE" | "ORGANIZATION" | "TEAM";

export interface TeamCertEligibilityConfig {
  minTotalMembers: number;
  minVerifiedMembers: number;
  minCompletedTeamMatches: number;
  minTeamAgeDays: number;
}

/**
 * Single configurable backend source of truth governing when a team/club is
 * serious enough to certify referees under its own name.
 */
export const TEAM_REFEREE_CERT_ELIGIBILITY: TeamCertEligibilityConfig = {
  minTotalMembers: 5,
  minVerifiedMembers: 3,
  minCompletedTeamMatches: 2,
  minTeamAgeDays: 30,
};

export interface IssuerMeta {
  issuerType: CertificationIssuerType;
  issuerOrganizationId: string | null;
  issuerTeamId: string | null;
  issuerDisplayName: string;
  issuerAbbreviation: string | null;
  badgeLabel: string;
}

export function normalizeIssuerType(raw: unknown): CertificationIssuerType {
  const upper = String(raw || "").trim().toUpperCase();
  if (upper === "ORGANIZATION" || upper === "ORG") return "ORGANIZATION";
  if (upper === "TEAM" || upper === "CLUB") return "TEAM";
  return "ARMSPHERE";
}

export function formatIssuerBadgeLabel(params: {
  issuerType: CertificationIssuerType;
  issuerDisplayName?: string | null;
  issuerAbbreviation?: string | null;
}): string {
  if (params.issuerType === "ARMSPHERE") {
    return "Certified by ArmSphere";
  }
  const short = (params.issuerAbbreviation || "").trim();
  const full = (params.issuerDisplayName || "").trim();
  const chosen = short || full || (params.issuerType === "TEAM" ? "Team" : "Organization");
  return `Certified by ${chosen}`;
}

export function buildShortCodeFromName(name?: string | null): string | null {
  const cleaned = (name || "").trim();
  if (!cleaned) return null;
  const words = cleaned.split(/\s+/).filter(Boolean);
  if (words.length >= 2) {
    return words
      .slice(0, 4)
      .map((w) => w[0]?.toUpperCase() || "")
      .join("");
  }
  return cleaned.slice(0, 4).toUpperCase();
}

export function resolveCertIssuerMeta(
  cert: {
    issuerType?: string | null;
    issuingOrganizationId?: string | null;
    issuingTeamId?: string | null;
    issuingBody?: string | null;
    organizationName?: string | null;
    organizationAbbreviation?: string | null;
    teamName?: string | null;
  },
  fallbackOrg?: { name?: string | null; abbreviation?: string | null } | null,
  fallbackTeam?: { name?: string | null } | null
): IssuerMeta {
  const orgId = cert.issuingOrganizationId || null;
  const teamId = cert.issuingTeamId || null;

  let issuerType: CertificationIssuerType;
  if (cert.issuerType) {
    issuerType = normalizeIssuerType(cert.issuerType);
  } else if (orgId) {
    issuerType = "ORGANIZATION";
  } else if (teamId) {
    issuerType = "TEAM";
  } else {
    issuerType = "ARMSPHERE";
  }

  if (issuerType === "ORGANIZATION") {
    const displayName =
      (cert.organizationName || fallbackOrg?.name || cert.issuingBody || "Organization").trim();
    const abbr =
      (cert.organizationAbbreviation || fallbackOrg?.abbreviation || null)?.trim() || null;
    return {
      issuerType,
      issuerOrganizationId: orgId,
      issuerTeamId: null,
      issuerDisplayName: displayName,
      issuerAbbreviation: abbr,
      badgeLabel: formatIssuerBadgeLabel({
        issuerType,
        issuerDisplayName: displayName,
        issuerAbbreviation: abbr,
      }),
    };
  }

  if (issuerType === "TEAM") {
    const displayName = (cert.teamName || fallbackTeam?.name || cert.issuingBody || "Team").trim();
    return {
      issuerType,
      issuerOrganizationId: null,
      issuerTeamId: teamId,
      issuerDisplayName: displayName,
      issuerAbbreviation: null,
      badgeLabel: formatIssuerBadgeLabel({
        issuerType,
        issuerDisplayName: displayName,
        issuerAbbreviation: null,
      }),
    };
  }

  return {
    issuerType: "ARMSPHERE",
    issuerOrganizationId: null,
    issuerTeamId: null,
    issuerDisplayName: "ArmSphere",
    issuerAbbreviation: "ARMSPHERE",
    badgeLabel: "Certified by ArmSphere",
  };
}
