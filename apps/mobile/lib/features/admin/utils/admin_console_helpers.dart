// lib/features/admin/utils/admin_console_helpers.dart

/// Pure helper functions for the System Administrator Console (OPS-03).
///
/// Decoupled from Flutter widget trees so business rules for referee
/// certification tier resolution, Athlete Tier 1 vs Tier 2 differentiation,
/// Executive Command KPI parity, grammar formatting, role-grant athlete search,
/// and Audit Dossier actor attribution are deterministic and directly unit-testable.

const List<String> kAdminRefereeTierFilters = <String>[
  '',
  'NONE',
  'REGIONAL',
  'PROVINCIAL',
  'NATIONAL',
  'INTERNATIONAL',
];

const Map<String, int> _kRefereeTierRank = <String, int>{
  'NONE': 0,
  'REGIONAL': 1,
  'PROVINCIAL': 2,
  'NATIONAL': 3,
  'INTERNATIONAL': 4,
};

/// Normalizes any backend certification level string (e.g. `'Class II (Provincial)'`,
/// `'National Referee'`, `'Grade B'`, `'Regional Official'`, `null`) into a
/// canonical OPS-03 tier code: `'NONE'`, `'REGIONAL'`, `'PROVINCIAL'`, `'NATIONAL'`,
/// or `'INTERNATIONAL'`.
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
  if (upper.contains('INTERNATIONAL') ||
      upper.contains('MASTER') ||
      upper.contains('GRADE A') ||
      upper.contains('CLASS I ') ||
      upper == 'CLASS I' ||
      upper == 'WORLD') {
    return 'INTERNATIONAL';
  }
  if (upper.contains('NATIONAL') ||
      upper.contains('GRADE B') ||
      upper.contains('FEDERATION')) {
    return 'NATIONAL';
  }
  if (upper.contains('PROVINCIAL') ||
      upper.contains('GRADE C') ||
      upper.contains('CLASS II')) {
    return 'PROVINCIAL';
  }
  if (upper.contains('REGIONAL') ||
      upper.contains('DISTRICT') ||
      upper.contains('LOCAL') ||
      upper.contains('GRADE D') ||
      upper.contains('CLASS III')) {
    return 'REGIONAL';
  }
  return 'NONE';
}

bool _isCertificationActive(Map<String, dynamic> cert) {
  final status = (cert['status'] ?? 'ACTIVE').toString().trim().toUpperCase();
  return status.isEmpty || (status != 'REVOKED' && status != 'EXPIRED');
}

/// Extracts all active canonical certification tiers held by a referee.
///
/// Reads both `referee['certifications']` (multi-cert array from `/admin/referees`)
/// and top-level `licenseClass` / `licenseLevel` / `certificationLevel`.
/// Returns `{'NONE'}` when the referee holds no active certifications.
Set<String> extractRefereeCertificationTiers(Map<String, dynamic> referee) {
  final Set<String> tiers = <String>{};

  final rawCerts = referee['certifications'];
  if (rawCerts is List) {
    for (final item in rawCerts) {
      if (item is Map) {
        final cert = Map<String, dynamic>.from(item);
        if (_isCertificationActive(cert)) {
          final normalized = normalizeRefereeCertificationTier(
            cert['certificationLevel'] ?? cert['level'] ?? cert['licenseLevel'],
          );
          if (normalized != 'NONE') {
            tiers.add(normalized);
          }
        }
      }
    }
  }

  final topLevelStatus =
      (referee['certificationStatus'] ?? 'ACTIVE').toString().trim().toUpperCase();
  final bool topLevelAllowed =
      topLevelStatus.isEmpty || (topLevelStatus != 'REVOKED' && topLevelStatus != 'EXPIRED');
  if (topLevelAllowed) {
    final topLevelTier = normalizeRefereeCertificationTier(
      referee['licenseClass'] ??
          referee['licenseLevel'] ??
          referee['certificationLevel'],
    );
    if (topLevelTier != 'NONE') {
      tiers.add(topLevelTier);
    }
  }

  if (tiers.isEmpty) {
    tiers.add('NONE');
  }
  return tiers;
}

/// Picks the highest active canonical tier for display on a referee badge.
String resolveRefereePrimaryTier(Map<String, dynamic> referee) {
  final tiers = extractRefereeCertificationTiers(referee);
  String best = 'NONE';
  int bestRank = -1;
  for (final tier in tiers) {
    final rank = _kRefereeTierRank[tier] ?? 0;
    if (rank > bestRank) {
      bestRank = rank;
      best = tier;
    }
  }
  return best;
}

/// Formats a referee filter chip or badge label cleanly.
String formatRefereeFilterLabel(String filterValue) {
  switch (filterValue.trim().toUpperCase()) {
    case '':
    case 'ALL':
      return 'ALL';
    case 'NONE':
    case 'UNCERTIFIED':
      return 'NONE / UNCERTIFIED';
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

/// Resolves the issuing organization name for a referee's primary active cert.
String resolveRefereeIssuingOrg(Map<String, dynamic> referee) {
  final top = (referee['issuingOrganizationName'] ?? '').toString().trim();
  if (top.isNotEmpty) return top;

  final rawCerts = referee['certifications'];
  if (rawCerts is List) {
    for (final item in rawCerts) {
      if (item is Map) {
        final cert = Map<String, dynamic>.from(item);
        if (_isCertificationActive(cert)) {
          final org = (cert['issuingOrganizationName'] ?? cert['issuingBody'] ?? '')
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
