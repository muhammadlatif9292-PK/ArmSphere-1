import '../../../core/utils/display_formatters.dart';
import '../../../core/constants/asset_paths.dart';

/// Canonical, single-source Athlete Arena summary (MYTH-03).
///
/// Powers Rank, W/L, Win Rate, Right/Left ELO, Weight/Division, Discipline,
/// Primary Team (including truthful Captain status), and Avatar resolution
/// across the Arena Hero Card and Competitive Standing rail without ever
/// fabricating unrecorded telemetry.
class ArenaAthleteSummary {
  final String displayName;
  final String initials;
  final String? avatarUrl;
  final bool hasRealPhoto;

  final String rankLabel;
  final bool hasRank;
  final int? rankInt;
  final bool isPodium;
  final String? rankDelta;

  final int? wins;
  final int? losses;
  final String? recordLabel;
  final String? winRateLabel;

  final int? rightArmElo;
  final int? leftArmElo;
  final int? overallRightArmElo;
  final int? overallLeftArmElo;
  final int? eloDelta;

  final String? weightKgLabel;
  final String? divisionLabel;
  final String? dominantArmLabel;
  final String? country;

  final String? primaryTeamId;
  final String? primaryTeamName;
  final bool hasTeamAffiliation;
  final bool isTeamCaptain;

  const ArenaAthleteSummary({
    required this.displayName,
    required this.initials,
    required this.avatarUrl,
    required this.hasRealPhoto,
    required this.rankLabel,
    required this.hasRank,
    required this.rankInt,
    required this.isPodium,
    required this.rankDelta,
    required this.wins,
    required this.losses,
    required this.recordLabel,
    required this.winRateLabel,
    required this.rightArmElo,
    required this.leftArmElo,
    this.overallRightArmElo,
    this.overallLeftArmElo,
    required this.eloDelta,
    required this.weightKgLabel,
    required this.divisionLabel,
    required this.dominantArmLabel,
    required this.country,
    required this.primaryTeamId,
    required this.primaryTeamName,
    required this.hasTeamAffiliation,
    required this.isTeamCaptain,
  });

  /// Active arm rating for the selected arm toggle (Official Verified ELO).
  int? activeArmElo(bool isRightArm) => isRightArm ? rightArmElo : leftArmElo;

  /// Active arm overall rating including peer-confirmed casual matches.
  int? activeOverallArmElo(bool isRightArm) =>
      isRightArm ? overallRightArmElo : overallLeftArmElo;

  /// Opposite arm rating shown as secondary comparison line.
  int? otherArmElo(bool isRightArm) => isRightArm ? leftArmElo : rightArmElo;

  /// Display club/team label (`No club registered` only when unaffiliated).
  String get clubDisplayLabel =>
      (primaryTeamName != null && primaryTeamName!.isNotEmpty)
          ? primaryTeamName!
          : 'No club registered';
}

/// Canonical 9-lift Training & PR preview item (MYTH-03).
class ArenaPrPreviewItem {
  final String exerciseKey;
  final String exerciseLabel;
  final double weightKg;
  final String formattedWeight;
  final String? arm;

  const ArenaPrPreviewItem({
    required this.exerciseKey,
    required this.exerciseLabel,
    required this.weightKg,
    required this.formattedWeight,
    this.arm,
  });
}

/// Canonical 9-lift Training & PR preview summary for the Arena rail.
class ArenaTrainingPreviewSummary {
  final int loggedSessionCount;
  final String lastLoggedLabel;
  final int totalPrCount;
  final ArenaPrPreviewItem? peakPr;
  final List<ArenaPrPreviewItem> topPrs;

  const ArenaTrainingPreviewSummary({
    required this.loggedSessionCount,
    required this.lastLoggedLabel,
    required this.totalPrCount,
    required this.peakPr,
    required this.topPrs,
  });

  int get loggedSessionsCount => loggedSessionCount;
  String get lastSessionLabel => lastLoggedLabel;
  bool get hasAnyActivity => loggedSessionCount > 0 || totalPrCount > 0;

  /// Whether the preview holds any renderable training/PR data.
  bool get hasData => hasAnyActivity;
}

int? _parseNullableInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw.toString().trim());
}

double? _parseNullableDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is double) return raw;
  if (raw is num) return raw.toDouble();
  return double.tryParse(raw.toString().trim());
}

String _computeInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'AS';
  if (parts.length == 1) {
    final word = parts.first;
    return word.length >= 2
        ? word.substring(0, 2).toUpperCase()
        : word.toUpperCase();
  }
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}

bool _isRealPhotoCandidate(String? candidate) {
  if (candidate == null) return false;
  final trimmed = candidate.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed == ArmSphereAssets.defaultAvatar ||
      trimmed == ArmSphereAssets.avatarNeutralDark ||
      trimmed.endsWith('avatar_neutral_dark.webp') ||
      trimmed.endsWith('avatar_forged_silhouette_default.webp')) {
    return false;
  }
  return true;
}

String? _normalizeArmDiscipline(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (lower == 'r' || lower == 'right' || lower == 'right arm') {
    return 'Right Arm';
  }
  if (lower == 'l' || lower == 'left' || lower == 'left arm') {
    return 'Left Arm';
  }
  if (lower == 'ambidextrous' ||
      lower == 'ambidextrous arm' ||
      lower == 'both') {
    return 'Ambidextrous';
  }
  if (lower.endsWith('arm')) {
    final prefix = trimmed.substring(0, trimmed.length - 3).trim();
    if (prefix.isEmpty) return 'Arm';
    return '${prefix[0].toUpperCase()}${prefix.substring(1).toLowerCase()} Arm';
  }
  return '${trimmed[0].toUpperCase()}${trimmed.substring(1).toLowerCase()} Arm';
}

/// Canonical 9-lift display name formatter (aligned with the 9-lift Training Log).
String formatArenaLiftLabel(String? raw) {
  if (raw == null || raw.trim().isEmpty) return 'Armwrestling Lift';
  final normalized = raw.trim().toUpperCase().replaceAll(' ', '_');
  return switch (normalized) {
    'BACK_PRESSURE' => 'Back Pressure',
    'PRONATION' || 'PRONATION_LIFT' => 'Pronation',
    'RISING' || 'RISER' || 'RISING_LIFT' => 'Rising',
    'WRIST_CURL' || 'CUPPING' => 'Cupping / Wrist Curl',
    'SIDE_PRESSURE' => 'Side Pressure',
    'SUPINATION' => 'Supination',
    'FINGER_CONTAINMENT' || 'CONTAINMENT' => 'Finger Containment',
    'STATIC_HOLD' || 'ISOMETRIC_HOLD' => 'Static Hold',
    'HAMMER_CURL' => 'Hammer Curl',
    _ => raw
        .trim()
        .toLowerCase()
        .split('_')
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' '),
  };
}

/// Resolves one canonical [ArenaAthleteSummary] from auth profile, athlete
/// profile, and active teams so every Arena surface stays 100% synchronized.
ArenaAthleteSummary resolveArenaAthleteSummary({
  required Map<String, dynamic> authProfile,
  required Map<String, dynamic> athleteProfile,
  required List<Map<String, dynamic>> myTeams,
  String? customPortraitImage,
}) {
  final p = athleteProfile.isNotEmpty ? athleteProfile : authProfile;
  final rawName = p['displayName'] ??
      p['fullName'] ??
      p['name'] ??
      authProfile['displayName'] ??
      authProfile['name'] ??
      authProfile['fullName'] ??
      authProfile['email']?.toString().split('@').first;
  final displayName =
      (rawName != null && rawName.toString().trim().isNotEmpty)
          ? rawName.toString().trim()
          : 'Athlete';

  final String? rawPhoto = customPortraitImage ??
      (p['profilePhoto'] ??
              p['avatarUrl'] ??
              authProfile['profilePhoto'] ??
              authProfile['avatarUrl'])
          ?.toString();
  final bool hasRealPhoto = _isRealPhotoCandidate(rawPhoto);
  final String? avatarUrl = hasRealPhoto ? rawPhoto!.trim() : null;

  // Rank (truthful — never fabricated)
  final rawRank = p['rank']?.toString().trim();
  final rankDigits = (rawRank ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  final rankInt = int.tryParse(rankDigits);
  final hasRank = rankInt != null && rankInt > 0;
  final rankLabel = hasRank ? '#$rankInt' : 'Unranked';
  final isPodium = hasRank && rankInt <= 3;
  final rawDelta = p['rankDelta']?.toString().trim();
  final rankDelta =
      (rawDelta != null && rawDelta.isNotEmpty && rawDelta != '0')
          ? '↑ $rawDelta'
          : null;

  // W/L Record & Win Rate (truthful — never fabricates a percentage for 0 matches)
  final int? wins = _parseNullableInt(p['wins'] ?? p['totalWins']);
  final int? losses = _parseNullableInt(p['losses'] ?? p['totalLosses']);
  final bool hasRecord = wins != null || losses != null;
  final int safeWins = wins ?? 0;
  final int safeLosses = losses ?? 0;
  final String? recordLabel = hasRecord ? '${safeWins}W - ${safeLosses}L' : null;

  final int totalMatches = safeWins + safeLosses;
  final double? explicitWinRate = _parseNullableDouble(p['winRate']);
  String? winRateLabel;
  if (hasRecord && totalMatches == 0) {
    // Backend sends winRate: 0 even for a brand-new 0W - 0L record; keep '--'.
    winRateLabel = null;
  } else if (explicitWinRate != null) {
    winRateLabel = '${explicitWinRate.toStringAsFixed(1)}%';
  } else if (totalMatches > 0) {
    final computed = (safeWins / totalMatches) * 100.0;
    winRateLabel = '${computed.toStringAsFixed(1)}%';
  }

  // Right / Left ELO (arm-specific first; generic fallback only when both are absent)
  final int? specificRight = _parseNullableInt(p['rightArmElo']);
  final int? specificLeft = _parseNullableInt(p['leftArmElo']);
  final int? genericElo = _parseNullableInt(p['eloRating']);
  final int? rightArmElo =
      specificRight ?? (specificLeft == null ? genericElo : null);
  final int? leftArmElo =
      specificLeft ?? (specificRight == null ? genericElo : null);
  final int? overallRightArmElo = _parseNullableInt(p['overallRightArmElo']);
  final int? overallLeftArmElo = _parseNullableInt(p['overallLeftArmElo']);
  final int? eloDelta = _parseNullableInt(p['eloDelta']);

  // Weight & Division
  final double? weightVal = _parseNullableDouble(p['weightKg'] ?? p['weight']);
  final String? weightKgLabel =
      weightVal != null && weightVal > 0 ? '${weightVal.toStringAsFixed(1)} kg' : null;

  final rawDiv = (p['weightClass'] ?? p['division'] ?? p['weightCategory'])
      ?.toString()
      .trim();
  final String? divisionLabel = (rawDiv != null && rawDiv.isNotEmpty)
      ? ArmSphereFormatters.formatDivisionLabel(rawDiv)
      : null;

  final rawArm = p['armDominance']?.toString().trim() ??
      p['dominantArm']?.toString().trim();
  final String? dominantArmLabel = _normalizeArmDiscipline(rawArm);

  final rawCountry = p['country']?.toString().trim();
  final String? country =
      (rawCountry != null && rawCountry.isNotEmpty) ? rawCountry : null;

  // Primary Team & Truthful Captaincy
  final String? myAthleteId = p['id']?.toString().trim();
  final String? myUserId =
      (authProfile['id'] ?? authProfile['userId'] ?? p['userId'])
          ?.toString()
          .trim();

  String? primaryTeamId;
  String? primaryTeamName;
  bool isTeamCaptain = false;

  if (myTeams.isNotEmpty) {
    final team = myTeams.first;
    primaryTeamId = (team['id'] ?? team['teamId'])?.toString().trim();
    final nameCandidate = (team['name'] ?? team['teamName'])?.toString().trim();
    if (nameCandidate != null && nameCandidate.isNotEmpty) {
      primaryTeamName = nameCandidate;
    }
    final memberRole =
        (team['myRole'] ?? team['memberRole'] ?? team['role'])
            ?.toString()
            .trim()
            .toUpperCase();
    final captainId = (team['captainId'] ?? team['captainAthleteId'])
        ?.toString()
        .trim();
    final captainUserId = team['captainUserId']?.toString().trim();
    final bool flagCaptain = team['isCaptain'] == true;
    isTeamCaptain = flagCaptain ||
        memberRole == 'CAPTAIN' ||
        (captainId != null &&
            captainId.isNotEmpty &&
            myAthleteId != null &&
            captainId == myAthleteId) ||
        (captainUserId != null &&
            captainUserId.isNotEmpty &&
            myUserId != null &&
            captainUserId == myUserId);
  } else {
    final rawClub =
        p['club']?.toString().trim() ?? p['clubName']?.toString().trim();
    if (rawClub != null && rawClub.isNotEmpty) {
      primaryTeamName = rawClub;
    }
  }

  return ArenaAthleteSummary(
    displayName: displayName,
    initials: _computeInitials(displayName),
    avatarUrl: avatarUrl,
    hasRealPhoto: hasRealPhoto,
    rankLabel: rankLabel,
    hasRank: hasRank,
    rankInt: rankInt,
    isPodium: isPodium,
    rankDelta: rankDelta,
    wins: wins,
    losses: losses,
    recordLabel: recordLabel,
    winRateLabel: winRateLabel,
    rightArmElo: rightArmElo,
    leftArmElo: leftArmElo,
    overallRightArmElo: overallRightArmElo,
    overallLeftArmElo: overallLeftArmElo,
    eloDelta: eloDelta,
    weightKgLabel: weightKgLabel,
    divisionLabel: divisionLabel,
    dominantArmLabel: dominantArmLabel,
    country: country,
    primaryTeamId: primaryTeamId,
    primaryTeamName: primaryTeamName,
    hasTeamAffiliation: primaryTeamName != null && primaryTeamName.isNotEmpty,
    isTeamCaptain: isTeamCaptain,
  );
}

/// Resolves a canonical 9-lift Training & PR preview from [trainingLogs] and [prs].
ArenaTrainingPreviewSummary resolveArenaTrainingPreview({
  required List<Map<String, dynamic>> trainingLogs,
  required List<Map<String, dynamic>> prs,
  DateTime? now,
}) {
  final referenceNow = now ?? DateTime.now();

  String lastLoggedLabel = 'None';
  if (trainingLogs.isNotEmpty) {
    final latest = trainingLogs.first;
    final dateStr = latest['date'] ?? latest['createdAt'];
    final parsedDate = DateTime.tryParse(dateStr?.toString() ?? '');
    if (parsedDate != null) {
      final daysAgo = referenceNow.difference(parsedDate).inDays;
      if (daysAgo <= 0) {
        lastLoggedLabel = 'Today';
      } else {
        lastLoggedLabel = '${daysAgo}d ago';
      }
    } else {
      lastLoggedLabel = 'Activity tracked';
    }
  }

  final parsedPrs = <ArenaPrPreviewItem>[];
  for (final pr in prs) {
    final weight = _parseNullableDouble(pr['weightKg'] ?? pr['weight']);
    if (weight == null || weight <= 0) continue;
    final key = (pr['exerciseType'] ?? pr['exercise'] ?? '').toString().trim();
    final isWhole = weight == weight.roundToDouble();
    final formatted = isWhole
        ? '${weight.toInt()} kg'
        : '${weight.toStringAsFixed(1)} kg';
    parsedPrs.add(
      ArenaPrPreviewItem(
        exerciseKey: key,
        exerciseLabel: formatArenaLiftLabel(key),
        weightKg: weight,
        formattedWeight: formatted,
        arm: pr['arm']?.toString().trim(),
      ),
    );
  }

  parsedPrs.sort((a, b) => b.weightKg.compareTo(a.weightKg));

  return ArenaTrainingPreviewSummary(
    loggedSessionCount: trainingLogs.length,
    lastLoggedLabel: lastLoggedLabel,
    totalPrCount: parsedPrs.length,
    peakPr: parsedPrs.isNotEmpty ? parsedPrs.first : null,
    topPrs: parsedPrs,
  );
}
