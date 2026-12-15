import 'package:flutter/foundation.dart';
import '../../match/models/match_dossier_models.dart';

/// Selectable visual card export themes available regardless of whether the
/// athlete currently uses Classic Arena or Forged Mythic in App Settings.
enum ShareCardVisualStyle {
  forgedGold,
  noirAura,
  classicTitanium,
}

extension ShareCardVisualStyleLabel on ShareCardVisualStyle {
  String get label => switch (this) {
        ShareCardVisualStyle.forgedGold => 'Forged Gold',
        ShareCardVisualStyle.noirAura => 'Noir Aura',
        ShareCardVisualStyle.classicTitanium => 'Classic Titanium',
      };
}

/// Supported regional landmark archetypes mapped across supported
/// provinces/regions/territories.
enum RegionalLandmarkKind {
  islamabadFaisal,
  lahoreMinar,
  kpkKhyber,
  karachiQuaid,
  balochistanPass,
  northPeaks,
  obsidianFallback,
}

@immutable
class RegionalLandmarkResolution {
  final RegionalLandmarkKind kind;

  /// Primary MYTH-07 landmark asset path (`apps/mobile/assets/mythic/...`),
  /// or `null` when unknown / city-region mismatch -> safe obsidian gradient.
  final String? assetPath;

  /// Optional legacy forged alias fallback when primary file is not on disk.
  final String? secondaryAssetPath;

  /// Human-readable region caption for diagnostics/accessibility.
  final String regionLabel;

  /// True when city and region belonged to conflicting territories.
  final bool hadCityRegionMismatch;

  const RegionalLandmarkResolution({
    required this.kind,
    required this.assetPath,
    this.secondaryAssetPath,
    required this.regionLabel,
    this.hadCityRegionMismatch = false,
  });

  bool get usesObsidianFallback => assetPath == null;
}

/// Canonical MYTH-07 landmark filenames inside `apps/mobile/assets/mythic/`.
abstract final class RegionalLandmarkAssets {
  static const String islamabadFaisal =
      'assets/mythic/landmark_islamabad_faisal.webp';
  static const String lahoreMinar =
      'assets/mythic/landmark_lahore_minar.webp';
  static const String kpkKhyber = 'assets/mythic/landmark_kpk_khyber.webp';
  static const String karachiQuaid =
      'assets/mythic/landmark_karachi_quaid.webp';
  static const String balochistanPass =
      'assets/mythic/landmark_balochistan_pass.webp';
  static const String northPeaks = 'assets/mythic/landmark_north_peaks.webp';

  static const String islamabadLegacyForged =
      'assets/mythic/landmark_islamabad_faisal_forged.webp';
  static const String lahoreLegacyForged =
      'assets/mythic/landmark_lahore_minar_forged.webp';

  static const List<String> allSixPrimaryPaths = <String>[
    islamabadFaisal,
    lahoreMinar,
    kpkKhyber,
    karachiQuaid,
    balochistanPass,
    northPeaks,
  ];
}

/// Maps an athlete's stored city and region/province/territory across all 6
/// regional landmark silhouettes, falling back cleanly to obsidian gradient
/// whenever region is null, unknown, future, or city contradicts province.
RegionalLandmarkResolution resolveRegionalLandmark({
  String? province,
  String? city,
}) {
  final normProvince = _normalizeGeo(province);
  final normCity = _normalizeGeo(city);

  final provinceKind = _matchProvinceRegion(normProvince);
  final cityKind = _matchCityRegion(normCity);

  // City-specific / region conflict guard: if both map to different known
  // territories (except Rawalpindi/Twin Cities in Punjab -> Islamabad Twin Cities),
  // fall back safely to obsidian instead of showing the wrong landmark.
  if (provinceKind != null && cityKind != null && provinceKind != cityKind) {
    final isTwinCitiesInPunjab =
        cityKind == RegionalLandmarkKind.islamabadFaisal &&
            provinceKind == RegionalLandmarkKind.lahoreMinar &&
            (normCity == 'rawalpindi' ||
                normCity == 'pindi' ||
                normCity == 'twin cities');
    if (isTwinCitiesInPunjab) {
      return _resolutionForKind(RegionalLandmarkKind.islamabadFaisal);
    }
    return const RegionalLandmarkResolution(
      kind: RegionalLandmarkKind.obsidianFallback,
      assetPath: null,
      regionLabel: 'ArmSphere Regional Fallback',
      hadCityRegionMismatch: true,
    );
  }

  // City-specific Punjab rule: for Punjab, only map Lahore landmark when city
  // is explicitly Lahore (or Punjab-city-compatible / unspecified city).
  final resolvedKind = cityKind ?? provinceKind;
  if (resolvedKind == null ||
      resolvedKind == RegionalLandmarkKind.obsidianFallback) {
    return const RegionalLandmarkResolution(
      kind: RegionalLandmarkKind.obsidianFallback,
      assetPath: null,
      regionLabel: 'ArmSphere Obsidian',
    );
  }

  // If province is Punjab with a non-Lahore city that didn't match another
  // territory (e.g. Multan, Faisalabad, Sialkot), keep Lahore Minar only when
  // Lahore is matched or city is omitted; otherwise safe obsidian fallback
  // respects city-specific landmark accuracy.
  if (resolvedKind == RegionalLandmarkKind.lahoreMinar &&
      normCity.isNotEmpty &&
      cityKind == null) {
    return const RegionalLandmarkResolution(
      kind: RegionalLandmarkKind.obsidianFallback,
      assetPath: null,
      regionLabel: 'Punjab Regional',
    );
  }

  return _resolutionForKind(resolvedKind);
}

RegionalLandmarkResolution _resolutionForKind(RegionalLandmarkKind kind) {
  return switch (kind) {
    RegionalLandmarkKind.islamabadFaisal => const RegionalLandmarkResolution(
        kind: RegionalLandmarkKind.islamabadFaisal,
        assetPath: RegionalLandmarkAssets.islamabadFaisal,
        secondaryAssetPath: RegionalLandmarkAssets.islamabadLegacyForged,
        regionLabel: 'Islamabad / Twin Cities',
      ),
    RegionalLandmarkKind.lahoreMinar => const RegionalLandmarkResolution(
        kind: RegionalLandmarkKind.lahoreMinar,
        assetPath: RegionalLandmarkAssets.lahoreMinar,
        secondaryAssetPath: RegionalLandmarkAssets.lahoreLegacyForged,
        regionLabel: 'Lahore / Punjab',
      ),
    RegionalLandmarkKind.kpkKhyber => const RegionalLandmarkResolution(
        kind: RegionalLandmarkKind.kpkKhyber,
        assetPath: RegionalLandmarkAssets.kpkKhyber,
        regionLabel: 'Khyber Pakhtunkhwa / Peshawar',
      ),
    RegionalLandmarkKind.karachiQuaid => const RegionalLandmarkResolution(
        kind: RegionalLandmarkKind.karachiQuaid,
        assetPath: RegionalLandmarkAssets.karachiQuaid,
        regionLabel: 'Karachi / Sindh',
      ),
    RegionalLandmarkKind.balochistanPass => const RegionalLandmarkResolution(
        kind: RegionalLandmarkKind.balochistanPass,
        assetPath: RegionalLandmarkAssets.balochistanPass,
        regionLabel: 'Balochistan / Quetta',
      ),
    RegionalLandmarkKind.northPeaks => const RegionalLandmarkResolution(
        kind: RegionalLandmarkKind.northPeaks,
        assetPath: RegionalLandmarkAssets.northPeaks,
        regionLabel: 'Azad Kashmir / Gilgit-Baltistan',
      ),
    RegionalLandmarkKind.obsidianFallback => const RegionalLandmarkResolution(
        kind: RegionalLandmarkKind.obsidianFallback,
        assetPath: null,
        regionLabel: 'ArmSphere Obsidian',
      ),
  };
}

String _normalizeGeo(String? raw) {
  if (raw == null) return '';
  return raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

RegionalLandmarkKind? _matchProvinceRegion(String norm) {
  if (norm.isEmpty) return null;
  if (norm == 'islamabad' ||
      norm == 'ict' ||
      norm.contains('islamabad capital') ||
      norm.contains('federal capital') ||
      norm.contains('twin cities')) {
    return RegionalLandmarkKind.islamabadFaisal;
  }
  if (norm == 'punjab' || norm == 'pb') {
    return RegionalLandmarkKind.lahoreMinar;
  }
  if (norm == 'kpk' ||
      norm == 'kp' ||
      norm.contains('khyber') ||
      norm.contains('pakhtunkhwa') ||
      norm.contains('nwfp')) {
    return RegionalLandmarkKind.kpkKhyber;
  }
  if (norm == 'sindh' || norm == 'sd') {
    return RegionalLandmarkKind.karachiQuaid;
  }
  if (norm == 'balochistan' || norm == 'baluchistan' || norm == 'bl') {
    return RegionalLandmarkKind.balochistanPass;
  }
  if (norm == 'ajk' ||
      norm == 'gb' ||
      norm.contains('azad kashmir') ||
      norm.contains('azad jammu') ||
      norm.contains('kashmir') ||
      norm.contains('gilgit') ||
      norm.contains('baltistan') ||
      norm.contains('northern areas') ||
      norm == 'north') {
    return RegionalLandmarkKind.northPeaks;
  }
  return null;
}

RegionalLandmarkKind? _matchCityRegion(String norm) {
  if (norm.isEmpty) return null;
  if (norm == 'islamabad' ||
      norm == 'rawalpindi' ||
      norm == 'pindi' ||
      norm == 'twin cities') {
    return RegionalLandmarkKind.islamabadFaisal;
  }
  if (norm == 'lahore' || norm == 'lhr') {
    return RegionalLandmarkKind.lahoreMinar;
  }
  if (norm == 'peshawar' ||
      norm == 'abbottabad' ||
      norm == 'mardan' ||
      norm == 'swat' ||
      norm == 'mingora' ||
      norm == 'kohat' ||
      norm == 'nowshera' ||
      norm == 'mansehra' ||
      norm == 'charsadda' ||
      norm == 'bannu' ||
      norm == 'dera ismail khan' ||
      norm == 'swabi') {
    return RegionalLandmarkKind.kpkKhyber;
  }
  if (norm == 'karachi' ||
      norm == 'khi' ||
      norm == 'hyderabad' ||
      norm == 'sukkur' ||
      norm == 'larkana' ||
      norm == 'nawabshah' ||
      norm == 'mirpurkhas') {
    return RegionalLandmarkKind.karachiQuaid;
  }
  if (norm == 'quetta' ||
      norm == 'gwadar' ||
      norm == 'turbat' ||
      norm == 'khuzdar' ||
      norm == 'sibi' ||
      norm == 'chaman' ||
      norm == 'zhob') {
    return RegionalLandmarkKind.balochistanPass;
  }
  if (norm == 'muzaffarabad' ||
      norm == 'mirpur' ||
      norm == 'kotli' ||
      norm == 'rawalakot' ||
      norm == 'gilgit' ||
      norm == 'skardu' ||
      norm == 'hunza' ||
      norm == 'chitral' ||
      norm == 'ghizer' ||
      norm == 'diamer') {
    return RegionalLandmarkKind.northPeaks;
  }
  return null;
}

/// Strictly isolated public share link resolver implementing the MYTH-07
/// Two-Path Public Domain Rule:
///
/// - **Path A:** Active ONLY when `ARMSPHERE_PUBLIC_WEB_URL` (or an explicit
///   [configuredBaseUrl] override) provides a valid `https://` public web host.
///   Produces canonical public URLs (`/athlete/:id`, `/matches/:id`,
///   `/matches/head-to-head?...`) for public QR rendering and Copy Link.
/// - **Path B:** Default when no live public web landing host is configured.
///   Omits public QR blocks (`qrUrl == null`) and displays the athlete's
///   `@handle` + tagline footer cleanly without inventing fake domains or ever
///   touching the physical check-in credential (`ARMSPHERE-ATHLETE-QR:`).
@immutable
class PublicShareLinkConfig {
  /// Compile-time environment configuration for the live public web/App-Link
  /// host (e.g. `--dart-define=ARMSPHERE_PUBLIC_WEB_URL=https://app.armsphere.com`).
  /// Empty by default until `.well-known/assetlinks.json` and web landing routes
  /// are verified live (Path B active by default).
  static const String envPublicWebBaseUrl = String.fromEnvironment(
    'ARMSPHERE_PUBLIC_WEB_URL',
    defaultValue: '',
  );

  /// Prefix reserved strictly for the physical venue check-in QR credential
  /// (`OfficialQrPassSheet`). MUST NEVER appear in any public share card.
  static const String forbiddenOfficialQrPrefix = 'ARMSPHERE-ATHLETE-QR:';

  final String? _normalizedBaseUrl;

  PublicShareLinkConfig({String? configuredBaseUrl})
      : _normalizedBaseUrl = _sanitizePublicBaseUrl(
          configuredBaseUrl ?? envPublicWebBaseUrl,
        );

  /// Default config driven strictly by build-time environment.
  static final PublicShareLinkConfig active = PublicShareLinkConfig();

  /// True when Path A is active (verified public web base URL configured).
  bool get isPathAConfigured => _normalizedBaseUrl != null;

  /// True when Path B is active (no public web domain configured yet).
  bool get isPathBFallback => !isPathAConfigured;

  String? get baseUrl => _normalizedBaseUrl;

  static String? _sanitizePublicBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.toUpperCase().contains(forbiddenOfficialQrPrefix)) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'https') return null;
    if (uri.host.trim().isEmpty || !uri.host.contains('.')) return null;
    // Strip trailing slashes for clean path joining.
    final cleaned = trimmed.replaceAll(RegExp(r'/+$'), '');
    return cleaned;
  }

  /// Runtime guardrail guaranteeing no public share QR or link ever leaks the
  /// physical check-in credential prefix.
  static String assertSafePublicSharePayload(String payload) {
    final trimmed = payload.trim();
    if (trimmed.toUpperCase().contains(forbiddenOfficialQrPrefix)) {
      throw StateError(
        'Security violation: Official check-in QR payload is strictly forbidden in public share cards.',
      );
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
      throw StateError(
        'Invalid public share QR payload: expected verified HTTPS URL.',
      );
    }
    return trimmed;
  }

  /// Canonical public Athlete Dossier URL (Path A) or `null` under Path B.
  String? buildAthleteProfileUrl(String? publicAthleteId) {
    final id = _sanitizePathSegment(publicAthleteId);
    if (!isPathAConfigured || id == null) return null;
    return assertSafePublicSharePayload('$_normalizedBaseUrl/athlete/$id');
  }

  /// Canonical public Matchup Dossier URL (Path A) or `null` under Path B.
  String? buildMatchupUrl({
    String? matchId,
    String? athleteId1,
    String? athleteId2,
  }) {
    if (!isPathAConfigured) return null;
    final cleanMatchId = _sanitizePathSegment(matchId);
    if (cleanMatchId != null) {
      return assertSafePublicSharePayload(
        '$_normalizedBaseUrl/matches/$cleanMatchId/head-to-head',
      );
    }
    final id1 = _sanitizePathSegment(athleteId1);
    final id2 = _sanitizePathSegment(athleteId2);
    if (id1 == null || id2 == null) return null;
    final uri = Uri.parse('$_normalizedBaseUrl/matches/head-to-head').replace(
      queryParameters: <String, String>{
        'athleteId1': id1,
        'athleteId2': id2,
      },
    );
    return assertSafePublicSharePayload(uri.toString());
  }

  /// Canonical public Official Bout Dossier URL (Path A) or `null` under Path B.
  String? buildOfficialResultUrl(String? matchId) {
    final id = _sanitizePathSegment(matchId);
    if (!isPathAConfigured || id == null) return null;
    return assertSafePublicSharePayload('$_normalizedBaseUrl/matches/$id');
  }

  /// Canonical public Team Dossier URL (Path A) or `null` under Path B.
  String? buildTeamUrl(String? teamId) {
    final id = _sanitizePathSegment(teamId);
    if (!isPathAConfigured || id == null) return null;
    return assertSafePublicSharePayload('$_normalizedBaseUrl/teams/$id');
  }

  /// Canonical public Event/Tournament URL (Path A) or `null` under Path B.
  String? buildEventUrl(String? tournamentId) {
    final id = _sanitizePathSegment(tournamentId);
    if (!isPathAConfigured || id == null) return null;
    return assertSafePublicSharePayload('$_normalizedBaseUrl/tournament/$id');
  }

  static String? _sanitizePathSegment(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed == '_' ||
        trimmed == 'me' ||
        trimmed == 'self' ||
        trimmed.toUpperCase().contains(forbiddenOfficialQrPrefix)) {
      return null;
    }
    return Uri.encodeComponent(trimmed);
  }
}

/// Truthful view-model for [ShareableFighterCardWidget].
/// Every unknown field stays `null` and is omitted rather than guessed.
@immutable
class ShareableFighterCardData {
  final String? publicAthleteId;
  final String displayName;
  final String handle;
  final String? photoUrl;
  final String? city;
  final String? province;
  final String? division;
  final String? activeTeamName;
  final String? verificationTierLabel;
  final bool isTier2Verified;
  final int? rightArmElo;
  final int? leftArmElo;
  final int? rankPosition;
  final double? winRatePercent;
  final int? wins;
  final int? losses;
  final RegionalLandmarkResolution landmark;

  const ShareableFighterCardData({
    this.publicAthleteId,
    required this.displayName,
    required this.handle,
    this.photoUrl,
    this.city,
    this.province,
    this.division,
    this.activeTeamName,
    this.verificationTierLabel,
    this.isTier2Verified = false,
    this.rightArmElo,
    this.leftArmElo,
    this.rankPosition,
    this.winRatePercent,
    this.wins,
    this.losses,
    required this.landmark,
  });

  String? get formattedLocation {
    final parts = <String>[
      if (city != null && city!.trim().isNotEmpty) city!.trim(),
      if (province != null && province!.trim().isNotEmpty) province!.trim(),
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// Highest known valid ELO for Noir Aura single gold rank/ELO focus.
  int? get focusElo {
    if (rightArmElo != null && leftArmElo != null) {
      return rightArmElo! >= leftArmElo! ? rightArmElo : leftArmElo;
    }
    return rightArmElo ?? leftArmElo;
  }

  String get focusEloArmLabel {
    if (rightArmElo != null && leftArmElo != null) {
      return rightArmElo! >= leftArmElo! ? 'RIGHT ARM ELO' : 'LEFT ARM ELO';
    }
    if (rightArmElo != null) return 'RIGHT ARM ELO';
    if (leftArmElo != null) return 'LEFT ARM ELO';
    return 'OFFICIAL ELO';
  }

  /// Formats a clean shareable handle (`@handle`).
  static String buildSafeHandle({
    String? username,
    String? displayName,
  }) {
    final raw = (username != null && username.trim().isNotEmpty)
        ? username.trim()
        : (displayName ?? 'athlete').trim();
    final cleaned = raw
        .replaceFirst(RegExp(r'^@+'), '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9._]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return '@${cleaned.isEmpty ? 'armsphere_athlete' : cleaned}';
  }

  static int? _parsePositiveInt(dynamic raw) {
    if (raw == null) return null;
    final parsed = raw is num ? raw.toInt() : int.tryParse(raw.toString().trim());
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  static int? _parseNonNegativeInt(dynamic raw) {
    if (raw == null) return null;
    final parsed = raw is num ? raw.toInt() : int.tryParse(raw.toString().trim());
    if (parsed == null || parsed < 0) return null;
    return parsed;
  }

  static String? _cleanText(dynamic raw) {
    if (raw == null) return null;
    final text = raw.toString().trim();
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();
    if (lower == 'null' || lower == 'unknown' || lower == 'none' || lower == 'n/a') {
      return null;
    }
    return text;
  }

  factory ShareableFighterCardData.fromProfile(
    Map<String, dynamic> profile, {
    String? activeTeamName,
    String? customPhotoUrl,
    String? verificationTierOverride,
    bool? isTier2VerifiedOverride,
  }) {
    final publicId = _cleanText(profile['id'] ?? profile['athleteId']);
    final displayName = _cleanText(profile['displayName']) ??
        _cleanText(profile['fullName']) ??
        _cleanText(profile['name']) ??
        'ArmSphere Athlete';
    final handle = buildSafeHandle(
      username: _cleanText(profile['username'] ?? profile['handle']),
      displayName: displayName,
    );
    final city = _cleanText(profile['city']);
    final province = _cleanText(profile['province'] ?? profile['region']);
    final division = _cleanText(profile['weightClass'] ?? profile['division']);
    final clubObj = profile['club'] is Map ? profile['club'] as Map : null;
    final teamObj = profile['team'] is Map ? profile['team'] as Map : null;
    final resolvedTeam = _cleanText(activeTeamName) ??
        _cleanText(teamObj?['name']) ??
        _cleanText(profile['teamName']) ??
        _cleanText(clubObj?['name']) ??
        _cleanText(profile['clubName']);

    final rawPhoto = _cleanText(customPhotoUrl) ??
        _cleanText(profile['profilePhoto']) ??
        _cleanText(profile['avatarUrl']);

    // Truthful verification tier: ONLY mark Tier 2 Verified when explicitly verified.
    final identityStatus = (profile['identityVerificationStatus'] ??
            profile['verificationStatus'] ??
            '')
        .toString()
        .trim()
        .toUpperCase();
    final phoneStatus =
        (profile['phoneVerificationStatus'] ?? '').toString().trim().toUpperCase();
    final bool isTier2 = isTier2VerifiedOverride ??
        (identityStatus == 'VERIFIED' ||
            identityStatus == 'APPROVED' ||
            profile['isVerified'] == true);
    String? verifLabel = _cleanText(verificationTierOverride);
    if (verifLabel == null) {
      if (isTier2) {
        verifLabel = 'TIER 2 VERIFIED';
      } else if (identityStatus == 'PENDING_REVIEW' ||
          identityStatus == 'PENDING') {
        verifLabel = 'TIER 2 PENDING';
      } else if (phoneStatus == 'VERIFIED') {
        verifLabel = 'TIER 1 VERIFIED';
      }
    }

    final rightElo = _parsePositiveInt(
      profile['rightArmElo'] ?? profile['eloRight'] ?? profile['eloRating'],
    );
    final leftElo = _parsePositiveInt(
      profile['leftArmElo'] ?? profile['eloLeft'],
    );
    final rank = _parsePositiveInt(
      profile['nationalRank'] ??
          profile['globalRank'] ??
          profile['rank'] ??
          profile['rankPosition'],
    );

    final wins = _parseNonNegativeInt(profile['wins']);
    final losses = _parseNonNegativeInt(profile['losses']);
    double? winRate;
    if (wins != null && losses != null && (wins + losses) > 0) {
      winRate = (wins / (wins + losses)) * 100.0;
    } else if (profile['winRate'] is num) {
      final rawRate = (profile['winRate'] as num).toDouble();
      if (rawRate >= 0 && rawRate <= 100 && ((wins ?? 0) + (losses ?? 0)) > 0) {
        winRate = rawRate;
      }
    }

    return ShareableFighterCardData(
      publicAthleteId: publicId,
      displayName: displayName,
      handle: handle,
      photoUrl: rawPhoto,
      city: city,
      province: province,
      division: division,
      activeTeamName: resolvedTeam,
      verificationTierLabel: verifLabel,
      isTier2Verified: isTier2,
      rightArmElo: rightElo,
      leftArmElo: leftElo,
      rankPosition: rank,
      winRatePercent: winRate,
      wins: wins,
      losses: losses,
      landmark: resolveRegionalLandmark(province: province, city: city),
    );
  }
}

/// Truthful comparative metric row for [ShareableMatchupCardWidget].
@immutable
class MatchupCardMetricRow {
  final String label;
  final String redValue;
  final String blueValue;

  const MatchupCardMetricRow({
    required this.label,
    required this.redValue,
    required this.blueValue,
  });
}

/// Truthful view-model for [ShareableMatchupCardWidget] built from Tale of the Tape.
@immutable
class ShareableMatchupCardData {
  final String? matchId;
  final String? redAthleteId;
  final String? blueAthleteId;
  final String redName;
  final String blueName;
  final String? redPhotoUrl;
  final String? bluePhotoUrl;
  final String? redClubOrRegion;
  final String? blueClubOrRegion;
  final String armLabel;
  final String divisionLabel;
  final int? redElo;
  final int? blueElo;
  final String favorabilityHeadline;
  final List<MatchupCardMetricRow> metrics;

  const ShareableMatchupCardData({
    this.matchId,
    this.redAthleteId,
    this.blueAthleteId,
    required this.redName,
    required this.blueName,
    this.redPhotoUrl,
    this.bluePhotoUrl,
    this.redClubOrRegion,
    this.blueClubOrRegion,
    required this.armLabel,
    required this.divisionLabel,
    this.redElo,
    this.blueElo,
    required this.favorabilityHeadline,
    this.metrics = const <MatchupCardMetricRow>[],
  });
}

/// Truthful view-model for [ShareableOfficialResultCardWidget] built strictly
/// from [resolveBoutDossierPresentation] so unverified, disputed, or
/// mismatched records never display fake winner crowns or invented pin telemetry.
@immutable
class ShareableOfficialResultCardData {
  final String matchId;
  final String eventName;
  final String divisionAndArmLabel;
  final String redCornerName;
  final String blueCornerName;
  final String? redPhotoUrl;
  final String? bluePhotoUrl;
  final String statusLabel;
  final bool isOfficiallyVerified;
  final bool hasConflictOrUnverified;
  final String? winnerCornerLabel;
  final String? winnerDisplayName;
  final String scoreDisplay;
  final String? resultMethodLabel;
  final num? redEloDelta;
  final num? blueEloDelta;
  final bool showPinTelemetry;
  final int? pinCountRed;
  final int? pinCountBlue;
  final String? dateDisplay;

  const ShareableOfficialResultCardData({
    required this.matchId,
    required this.eventName,
    required this.divisionAndArmLabel,
    required this.redCornerName,
    required this.blueCornerName,
    this.redPhotoUrl,
    this.bluePhotoUrl,
    required this.statusLabel,
    required this.isOfficiallyVerified,
    required this.hasConflictOrUnverified,
    this.winnerCornerLabel,
    this.winnerDisplayName,
    required this.scoreDisplay,
    this.resultMethodLabel,
    this.redEloDelta,
    this.blueEloDelta,
    this.showPinTelemetry = false,
    this.pinCountRed,
    this.pinCountBlue,
    this.dateDisplay,
  });

  /// Whether the Bout Dossier should offer official result sharing as verified.
  bool get canShareVerifiedResult =>
      isOfficiallyVerified && !hasConflictOrUnverified;

  factory ShareableOfficialResultCardData.fromMatch({
    required String matchId,
    required Map<String, dynamic> matchData,
  }) {
    final presentation = resolveBoutDossierPresentation(matchData);
    final sem = presentation.semantics;

    final aObj = matchData['athleteA'] is Map
        ? matchData['athleteA'] as Map
        : (matchData['challenger'] is Map ? matchData['challenger'] as Map : null);
    final bObj = matchData['athleteB'] is Map
        ? matchData['athleteB'] as Map
        : (matchData['opponent'] is Map ? matchData['opponent'] as Map : null);

    final redName = (aObj?['displayName'] ??
            matchData['athleteAName'] ??
            matchData['challengerName'] ??
            'Red Corner')
        .toString()
        .trim();
    final blueName = (bObj?['displayName'] ??
            matchData['athleteBName'] ??
            matchData['opponentName'] ??
            'Blue Corner')
        .toString()
        .trim();

    final redPhoto =
        (aObj?['profilePhoto'] ?? aObj?['avatarUrl'])?.toString().trim();
    final bluePhoto =
        (bObj?['profilePhoto'] ?? bObj?['avatarUrl'])?.toString().trim();

    final eventObj = matchData['event'] is Map
        ? matchData['event'] as Map
        : (matchData['tournament'] is Map ? matchData['tournament'] as Map : null);
    final rawEvent = (eventObj?['name'] ??
            eventObj?['title'] ??
            matchData['eventName'] ??
            matchData['tournamentName'] ??
            '')
        .toString()
        .trim();
    final eventName =
        rawEvent.isNotEmpty ? rawEvent : 'Sanctioned Open / Independent Match';

    final arm = (matchData['arm'] ?? 'RIGHT').toString().trim().toUpperCase();
    final weightClass =
        (matchData['weightClass'] ?? matchData['division'] ?? '')
            .toString()
            .trim();
    final divisionAndArm = weightClass.isNotEmpty
        ? '$weightClass • ${arm == 'LEFT' ? 'LEFT ARM' : 'RIGHT ARM'}'
        : (arm == 'LEFT' ? 'LEFT ARM' : 'RIGHT ARM');

    final bool officiallyVerified = presentation.isVerifiedStatus &&
        !sem.hasScoreConflict &&
        !presentation.isArchived;

    final bool safeNeutral = !officiallyVerified;

    String? winnerCorner;
    String? winnerName;
    if (!safeNeutral && presentation.showWinnerBanner) {
      if (presentation.isAWinner) {
        winnerCorner = 'RED CORNER WINNER';
        winnerName = redName;
      } else if (presentation.isBWinner) {
        winnerCorner = 'BLUE CORNER WINNER';
        winnerName = blueName;
      }
    }

    final String scoreDisplay;
    if (safeNeutral) {
      scoreDisplay = sem.hasScoreConflict
          ? 'RECORD UNDER REVIEW'
          : 'PENDING VERIFICATION';
    } else if (sem.hasConsistentNumericScore &&
        sem.parsedScoreA != null &&
        sem.parsedScoreB != null) {
      scoreDisplay = '${sem.parsedScoreA} – ${sem.parsedScoreB}';
    } else {
      final rawScore = (matchData['score'] ?? '').toString().trim();
      scoreDisplay = rawScore.isNotEmpty ? rawScore : 'FINALIZED';
    }

    final rawMethod =
        (matchData['resultMethod'] ?? matchData['method'] ?? '').toString().trim();
    final String? methodLabel = (!safeNeutral && rawMethod.isNotEmpty)
        ? rawMethod.replaceAll('_', ' ').toUpperCase()
        : null;

    final rawDate =
        (matchData['verifiedAt'] ?? matchData['completedAt'] ?? matchData['createdAt'] ?? '')
            .toString()
            .trim();
    final dateDisplay = rawDate.contains('T') ? rawDate.split('T').first : rawDate;

    return ShareableOfficialResultCardData(
      matchId: matchId,
      eventName: eventName,
      divisionAndArmLabel: divisionAndArm,
      redCornerName: redName.isEmpty ? 'Red Corner' : redName,
      blueCornerName: blueName.isEmpty ? 'Blue Corner' : blueName,
      redPhotoUrl: (redPhoto != null && redPhoto.isNotEmpty) ? redPhoto : null,
      bluePhotoUrl: (bluePhoto != null && bluePhoto.isNotEmpty) ? bluePhoto : null,
      statusLabel: safeNeutral
          ? (sem.hasScoreConflict
              ? 'OFFICIAL RECORD UNDER REVIEW'
              : 'UNVERIFIED BOUT RECORD')
          : 'OFFICIALLY VERIFIED RESULT',
      isOfficiallyVerified: officiallyVerified,
      hasConflictOrUnverified: safeNeutral,
      winnerCornerLabel: winnerCorner,
      winnerDisplayName: winnerName,
      scoreDisplay: scoreDisplay,
      resultMethodLabel: methodLabel,
      redEloDelta: safeNeutral ? null : presentation.eloDeltaA,
      blueEloDelta: safeNeutral ? null : presentation.eloDeltaB,
      showPinTelemetry: !safeNeutral && presentation.showPinDominanceModule,
      pinCountRed:
          (!safeNeutral && presentation.showPinDominanceModule) ? presentation.pinCountA : null,
      pinCountBlue:
          (!safeNeutral && presentation.showPinDominanceModule) ? presentation.pinCountB : null,
      dateDisplay: dateDisplay.isNotEmpty ? dateDisplay : null,
    );
  }
}
