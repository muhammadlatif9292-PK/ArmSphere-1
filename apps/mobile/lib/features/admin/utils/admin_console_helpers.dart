// lib/features/admin/utils/admin_console_helpers.dart

/// Pure helper functions for the System Administrator Console (OPS-03).
///
/// Decoupled from Flutter widget trees so business rules for referee
/// certification tier resolution, Athlete Tier 1 vs Tier 2 differentiation,
/// Executive Command KPI parity, grammar formatting, role-grant athlete search,
/// and Audit Dossier actor attribution are deterministic and directly unit-testable.

const List<String> kAdminRefereeIssuerFilters = <String>[
  '',
  'ARMSPHERE',
  'ORGANIZATION',
  'TEAM',
  'REVOKED',
];

/// Kept as an alias so any legacy reference automatically inherits the
/// issuer-based ORG-CERT-03 filter list.
const List<String> kAdminRefereeTierFilters = kAdminRefereeIssuerFilters;

/// Resolves the canonical issuer type for a referee record:
/// `'ARMSPHERE'`, `'ORGANIZATION'`, `'TEAM'`, or `'NONE'` if uncertified.
String resolveRefereeIssuerType(Map<String, dynamic> referee) {
  final topIssuer = (referee['issuerType'] ?? '').toString().trim().toUpperCase();
  if (topIssuer == 'ARMSPHERE' || topIssuer == 'ORGANIZATION' || topIssuer == 'TEAM') {
    return topIssuer;
  }
  final rawCerts = referee['certifications'];
  if (rawCerts is List) {
    Map<String, dynamic>? firstAny;
    for (final item in rawCerts) {
      if (item is Map) {
        final cert = Map<String, dynamic>.from(item);
        firstAny ??= cert;
        if (_isCertificationActive(cert)) {
          final ct = (cert['issuerType'] ?? '').toString().trim().toUpperCase();
          if (ct == 'ARMSPHERE' || ct == 'ORGANIZATION' || ct == 'TEAM') return ct;
          if ((cert['issuingTeamId'] ?? cert['issuerTeamId'])?.toString().isNotEmpty == true) {
            return 'TEAM';
          }
          if ((cert['issuingOrganizationId'] ?? cert['issuerOrganizationId'])?.toString().isNotEmpty == true) {
            return 'ORGANIZATION';
          }
          return 'ARMSPHERE';
        }
      }
    }
    if (firstAny != null) {
      final ct = (firstAny['issuerType'] ?? '').toString().trim().toUpperCase();
      if (ct == 'ARMSPHERE' || ct == 'ORGANIZATION' || ct == 'TEAM') return ct;
    }
  }
  if ((referee['issuingTeamId'] ?? referee['issuerTeamId'])?.toString().isNotEmpty == true) {
    return 'TEAM';
  }
  if ((referee['issuingOrganizationId'] ?? referee['issuerOrganizationId'])?.toString().isNotEmpty == true) {
    return 'ORGANIZATION';
  }
  if ((referee['licenseClass'] ?? referee['certificationLevel'])?.toString().trim().isNotEmpty == true) {
    return 'ARMSPHERE';
  }
  return 'NONE';
}

bool isRefereeCertificationRevoked(Map<String, dynamic> referee) {
  final topStatus = (referee['certificationStatus'] ?? '').toString().trim().toUpperCase();
  if (topStatus == 'REVOKED') return true;
  final rawCerts = referee['certifications'];
  if (rawCerts is List && rawCerts.isNotEmpty) {
    final hasActive = rawCerts.any((item) => item is Map && _isCertificationActive(Map<String, dynamic>.from(item)));
    final hasRevoked = rawCerts.any((item) => item is Map && (item['status'] ?? '').toString().trim().toUpperCase() == 'REVOKED');
    return !hasActive && hasRevoked;
  }
  return false;
}

/// Checks whether a referee record matches an Admin Roster issuer filter chip.
bool matchesRefereeIssuerFilter(Map<String, dynamic> referee, String filterValue) {
  final f = filterValue.trim().toUpperCase();
  if (f.isEmpty || f == 'ALL') return true;
  if (f == 'REVOKED') return isRefereeCertificationRevoked(referee);
  if (isRefereeCertificationRevoked(referee)) return false;
  return resolveRefereeIssuerType(referee) == f;
}

/// Returns the user-facing `"Certified by ..."` badge text for a referee.
String resolveRefereeIssuerBadge(Map<String, dynamic> referee) {
  final explicit = (referee['badgeLabel'] ?? '').toString().trim();
  if (explicit.isNotEmpty) return explicit;
  final issuerType = resolveRefereeIssuerType(referee);
  if (issuerType == 'NONE') return 'Uncertified';
  if (issuerType == 'ARMSPHERE') return 'Certified by ArmSphere';
  final abbr = (referee['issuerAbbreviation'] ?? '').toString().trim();
  if (abbr.isNotEmpty) return 'Certified by $abbr';
  final display = resolveRefereeIssuingOrg(referee);
  if (display.isNotEmpty) return 'Certified by $display';
  return issuerType == 'TEAM' ? 'Certified by Team' : 'Certified by Organization';
}

/// Normalizes legacy tier strings if encountered while keeping uncertified
/// entries strictly `'NONE'` (never fabricating `'PROVINCIAL'`).
String normalizeRefereeCertificationTier(dynamic raw) {
  if (raw == null) return 'NONE';
  final upper = raw.toString().trim().toUpperCase();
  if (upper.isEmpty ||
      upper == 'NONE' ||
      upper == 'UNCERTIFIED' ||
      upper == 'NONE / UNCERTIFIED' ||
      upper == 'N/A' ||
      upper == 'NULL') {
    return 'NONE';
  }
  return upper;
}

bool _isCertificationActive(Map<String, dynamic> cert) {
  final status = (cert['status'] ?? 'ACTIVE').toString().trim().toUpperCase();
  return status.isEmpty || (status != 'REVOKED' && status != 'EXPIRED' && status != 'SUSPENDED');
}

/// Returns active issuer codes (or `{'REVOKED'}` / `{'NONE'}`).
Set<String> extractRefereeCertificationTiers(Map<String, dynamic> referee) {
  if (isRefereeCertificationRevoked(referee)) return <String>{'REVOKED'};
  final issuerType = resolveRefereeIssuerType(referee);
  return <String>{issuerType};
}

/// Returns the primary display status/issuer code for a referee row.
String resolveRefereePrimaryTier(Map<String, dynamic> referee) {
  if (isRefereeCertificationRevoked(referee)) return 'REVOKED';
  return resolveRefereeIssuerType(referee);
}

/// Formats an issuer filter chip label cleanly (`ALL`, `ARMSPHERE`, `ORGANIZATION`, `TEAM`, `REVOKED`).
String formatRefereeFilterLabel(String filterValue) {
  switch (filterValue.trim().toUpperCase()) {
    case '':
    case 'ALL':
      return 'ALL';
    case 'ARMSPHERE':
      return 'ARMSPHERE';
    case 'ORGANIZATION':
      return 'ORGANIZATION';
    case 'TEAM':
      return 'TEAM';
    case 'REVOKED':
      return 'REVOKED';
    case 'NONE':
    case 'UNCERTIFIED':
      return 'UNCERTIFIED';
    default:
      return filterValue.trim().toUpperCase();
  }
}

/// Resolves referee coverage from `/admin/referees` (`region`) and legacy aliases.
String resolveRefereeCoverage(
  Map<String, dynamic> referee, {
  String fallback = 'Unassigned',
}) {
  final candidates = [
    referee['region'],
    referee['regionalCoverage'],
    referee['province'],
  ];
  for (final candidate in candidates) {
    final str = candidate?.toString().trim() ?? '';
    if (str.isNotEmpty) return str;
  }
  return fallback;
}

/// Resolves the issuing name (ArmSphere, Organization, or Team) for a referee.
String resolveRefereeIssuingOrg(Map<String, dynamic> referee) {
  final topDisplay = (referee['issuerDisplayName'] ?? referee['issuingOrganizationName'] ?? '').toString().trim();
  if (topDisplay.isNotEmpty) return topDisplay;

  final rawCerts = referee['certifications'];
  if (rawCerts is List) {
    for (final item in rawCerts) {
      if (item is Map) {
        final cert = Map<String, dynamic>.from(item);
        if (_isCertificationActive(cert)) {
          final org = (cert['issuerDisplayName'] ?? cert['issuingOrganizationName'] ?? cert['issuingBody'] ?? '')
              .toString()
              .trim();
          if (org.isNotEmpty) return org;
        }
      }
    }
  }
  return '';
}

/// Structured WO-02 athlete verification classification for Roster cards & sheets.
class AthleteVerificationDisplay {
  final String rawStatus;
  final String badgeLabel;
  final bool isVerified;
  final bool isPhoneVerified;
  final bool isFullyVerified;
  final bool isTier2Only;

  const AthleteVerificationDisplay({
    required this.rawStatus,
    required this.badgeLabel,
    required this.isVerified,
    required this.isPhoneVerified,
    required this.isFullyVerified,
    required this.isTier2Only,
  });
}

/// Differentiates `FULL VERIFIED (T1+2)` vs `TIER 2 APPROVED` per WO-02 while
/// preserving standard `PENDING`, `UNVERIFIED`, `REJECTED`, `SUSPENDED`, `BLACKLISTED`
/// status badges.
AthleteVerificationDisplay classifyAthleteVerification(
  Map<String, dynamic> athlete,
) {
  final rawStatus =
      (athlete['verificationStatus'] ?? athlete['status'] ?? 'PENDING')
          .toString()
          .trim()
          .toUpperCase();
  final bool phoneVerified = athlete['phoneVerified'] == true ||
      (athlete['phoneVerificationStatus']?.toString().trim().toUpperCase() ==
          'VERIFIED');
  final bool explicitlyFull = athlete['isFullyVerified'] == true;

  if (rawStatus == 'VERIFIED') {
    final bool full = explicitlyFull || phoneVerified;
    return AthleteVerificationDisplay(
      rawStatus: rawStatus,
      badgeLabel: full ? 'FULL VERIFIED (T1+2)' : 'TIER 2 APPROVED',
      isVerified: true,
      isPhoneVerified: phoneVerified,
      isFullyVerified: full,
      isTier2Only: !full,
    );
  }

  return AthleteVerificationDisplay(
    rawStatus: rawStatus,
    badgeLabel: rawStatus,
    isVerified: false,
    isPhoneVerified: phoneVerified,
    isFullyVerified: false,
    isTier2Only: false,
  );
}

/// Resolves the canonical Sanctioned Bouts count so Executive Command's KPI
/// stays synchronized with `Arena Ops -> Match Oversight`.
int resolveCanonicalSanctionedBoutsCount({
  required List<Map<String, dynamic>>? matchesList,
  required int fallbackStatsTotal,
}) {
  if (matchesList != null) {
    return matchesList.length;
  }
  return fallbackStatsTotal;
}

/// Formats singular/plural event labels (`1 Event` vs `2 Events`).
String formatEventCountLabel(int count) {
  return '$count ${count == 1 ? 'Event' : 'Events'}';
}

/// Filters `/admin/athletes` results by name, email, province, city, or ID
/// for the Direct Federation Role Grant picker.
List<Map<String, dynamic>> filterAthletesForRoleGrant(
  List<Map<String, dynamic>> athletes,
  String query, {
  int limit = 8,
}) {
  final q = query.trim().toLowerCase();
  final matches = q.isEmpty
      ? athletes
      : athletes.where((athlete) {
          final name = (athlete['displayName'] ??
                  athlete['fullName'] ??
                  athlete['name'] ??
                  '')
              .toString()
              .toLowerCase();
          final email = (athlete['email'] ?? '').toString().toLowerCase();
          final province = (athlete['province'] ?? '').toString().toLowerCase();
          final city = (athlete['city'] ?? '').toString().toLowerCase();
          final userId =
              (athlete['userId'] ?? athlete['id'] ?? '').toString().toLowerCase();
          return name.contains(q) ||
              email.contains(q) ||
              province.contains(q) ||
              city.contains(q) ||
              userId.contains(q);
        }).toList();
  return matches.take(limit).toList();
}

/// Formats a truthful actor label for Audit Dossier rows & modals without
/// fabricating names when only an ID or `System` is recorded.
String formatAuditActorLabel(
  Map<String, dynamic> event, [
  Map<String, dynamic>? payloadMap,
]) {
  final rawActorId =
      (event['actorId'] ?? event['userId'] ?? 'System').toString().trim();
  final shortActor = rawActorId.length > 10
      ? '${rawActorId.substring(0, 8)}…'
      : (rawActorId.isEmpty ? 'System' : rawActorId);

  final candidateNames = [
    event['actorName'],
    event['actorDisplayName'],
    event['actorEmail'],
    payloadMap?['actorName'],
    payloadMap?['refereeName'],
  ];

  for (final candidate in candidateNames) {
    final name = candidate?.toString().trim() ?? '';
    if (name.isNotEmpty && name != rawActorId && name.toUpperCase() != 'SYSTEM') {
      if (rawActorId.isEmpty || rawActorId.toUpperCase() == 'SYSTEM') {
        return name;
      }
      return '$name ($shortActor)';
    }
  }

  if (rawActorId.isEmpty || rawActorId.toUpperCase() == 'SYSTEM') {
    return 'System';
  }
  return 'ID $shortActor';
}
