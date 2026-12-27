/// Shared display formatters for clean, zero-raw-enum, typo-free UI labels.
class ArmSphereFormatters {
  ArmSphereFormatters._();

  static const Set<String> _invalidLocationTokens = {
    'unknown',
    'null',
    'n/a',
    'na',
    'none',
    'undefined',
    '-',
    '--',
  };

  /// Detects raw decimal GPS coordinate strings (e.g. `31.5204, 74.3587` or
  /// `31.52040, 74.35870`) so athlete-facing surfaces never leak raw lat/lng.
  static final RegExp _rawCoordinatesPattern = RegExp(
    r'^\s*-?\d{1,3}\.\d{2,}\s*,\s*-?\d{1,3}\.\d{2,}\s*$',
  );

  /// Detects a single bare coordinate fragment (e.g. `31.52040` after comma split).
  static final RegExp _singleCoordinateNumberPattern = RegExp(
    r'^-?\d{1,3}\.\d{3,}$',
  );

  /// Returns `true` when [raw] is a raw latitude/longitude pair or bare GPS number.
  static bool looksLikeRawCoordinates(String? raw) {
    if (raw == null) return false;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    return _rawCoordinatesPattern.hasMatch(trimmed) ||
        _singleCoordinateNumberPattern.hasMatch(trimmed);
  }

  /// Deduplicates address/city/province fragments and strips placeholder tokens
  /// (`UNKNOWN`, `null`, `N/A`) as well as raw GPS coordinate strings.
  ///
  /// Example:
  /// `formatCleanAddress(['Charsadda KPK', 'Charsadda KPK', 'UNKNOWN'])`
  /// -> `'Charsadda, KPK'`
  static String formatCleanAddress(Iterable<String?> rawParts) {
    final List<String> cleaned = [];
    final Set<String> seenNormalized = {};

    for (final raw in rawParts) {
      if (raw == null) continue;
      final wholeTrimmed = raw.trim();
      if (wholeTrimmed.isEmpty || looksLikeRawCoordinates(wholeTrimmed)) {
        continue;
      }
      // Split comma-separated segments so embedded duplicates are also removed.
      for (final segment in wholeTrimmed.split(',')) {
        final trimmed = segment.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (trimmed.isEmpty) continue;
        if (looksLikeRawCoordinates(trimmed)) continue;
        final lower = trimmed.toLowerCase();
        if (_invalidLocationTokens.contains(lower)) continue;

        // Normalize common combined "City KPK" / "City Punjab" pattern when
        // followed by or duplicating a known province code.
        final expanded = _splitTrailingProvinceSuffix(trimmed);
        for (final piece in expanded) {
          final p = piece.trim();
          if (p.isEmpty || looksLikeRawCoordinates(p)) continue;
          final pLower = p.toLowerCase();
          if (_invalidLocationTokens.contains(pLower)) continue;
          if (seenNormalized.add(pLower)) {
            cleaned.add(p);
          }
        }
      }
    }

    return cleaned.join(', ');
  }

  /// Formats a human-readable public venue/event/radar location, stripping any
  /// raw GPS coordinates and falling back gracefully to [fallback].
  static String formatPublicLocation({
    String? venueName,
    String? address,
    String? city,
    String? province,
    String fallback = 'Location TBA',
  }) {
    final clean = formatCleanAddress([
      venueName,
      address,
      city,
      province,
    ]);
    return clean.isEmpty ? fallback : clean;
  }

  /// Normalizes known province/region names to consistent compact display tokens
  /// so Tale of the Tape and share cards never mix `KPK` and `Khyber Pakhtunkhwa`.
  static String formatCompactRegion(String? raw) {
    if (raw == null) return '';
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    switch (trimmed.toLowerCase()) {
      case 'khyber pakhtunkhwa':
      case 'kp':
      case 'kpk':
        return 'KPK';
      case 'islamabad capital territory':
      case 'ict':
        return 'Islamabad';
      case 'azad jammu and kashmir':
      case 'azad kashmir':
      case 'ajk':
        return 'AJK';
      case 'gilgit baltistan':
      case 'gilgit-baltistan':
      case 'gb':
        return 'Gilgit-Baltistan';
      default:
        return trimmed;
    }
  }

  /// Resolves a concise competitor label that disambiguates shared first names
  /// (e.g., `Muhammad Hamad Latif` vs `Muhammad Latif` -> `M. Hamad Latif` vs `M. Latif`).
  static String formatDisambiguatedShortName({
    required String name,
    String? opponentName,
  }) {
    final cleaned = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return 'FAVORED';
    final parts = cleaned.split(' ');
    if (parts.length == 1) return parts.first;

    final oppCleaned =
        (opponentName ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    final oppParts = oppCleaned.isEmpty ? const <String>[] : oppCleaned.split(' ');
    final sharesFirstName = oppParts.isNotEmpty &&
        oppParts.first.toLowerCase() == parts.first.toLowerCase();

    if (!sharesFirstName) {
      return parts.first;
    }
    final rest = parts.sublist(1).join(' ');
    final initial = '${parts.first[0].toUpperCase()}.';
    final candidate = '$initial $rest';
    return candidate.length <= 18 ? candidate : '$initial ${parts[1]}';
  }

  /// Resolves truthful ELO favorability copy so a 0-point delta displays
  /// `EVEN MATCHUP` / `DEAD HEAT` instead of `+0 PTS FAVOR`, and disambiguates
  /// competitors who share the same first name when [opponentName] is provided.
  static ({bool isEven, String headline, String badgeLabel}) formatEloFavorability({
    required int eloDiff,
    required String favoredName,
    String? opponentName,
  }) {
    final safeDiff = eloDiff.abs();
    if (safeDiff == 0) {
      return (
        isEven: true,
        headline: 'EVEN MATCHUP',
        badgeLabel: 'DEAD HEAT',
      );
    }
    final shortLabel = formatDisambiguatedShortName(
      name: favoredName,
      opponentName: opponentName,
    );
    return (
      isEven: false,
      headline: shortLabel,
      badgeLabel: '+$safeDiff PTS FAVOR',
    );
  }

  static List<String> _splitTrailingProvinceSuffix(String segment) {
    final match = RegExp(
      r'^(.+?)\s+(KPK|Khyber Pakhtunkhwa|Punjab|Sindh|Balochistan|Islamabad|Gilgit-Baltistan|AJK)$',
      caseSensitive: false,
    ).firstMatch(segment);
    if (match == null) return [segment];
    final prefix = match.group(1)!.trim();
    final prov = match.group(2)!.trim();
    if (prefix.isEmpty || prefix.toLowerCase() == prov.toLowerCase()) {
      return [segment];
    }
    return [prefix, prov];
  }

  /// Normalizes known organization spelling typos (e.g. `ARMWRESLING`).
  static String formatOrganizationName(String? raw, {String fallback = 'Organization'}) {
    if (raw == null || raw.trim().isEmpty) return fallback;
    var text = raw.trim();
    text = text.replaceAllMapped(
      RegExp(r'ARMWRESLING', caseSensitive: false),
      (m) {
        final token = m.group(0) ?? '';
        if (token == token.toUpperCase()) return 'ARMWRESTLING';
        if (token == token.toLowerCase()) return 'armwrestling';
        return 'Armwrestling';
      },
    );
    return text;
  }

  /// Known official federation/league abbreviations for crisp compact labels
  /// (e.g., Event Detail `Sanctioning` card avoiding `PAKISTAN ARMWRE...`).
  static const Map<String, String> _knownFederationAbbreviations = {
    'pakistan armwrestling league': 'PAL',
    'pakistan armwrestling federation': 'PAF',
    'world armwrestling federation': 'WAF',
    'asian armwrestling federation': 'AAF',
    'east vs west': 'EvW',
    'king of the table': 'KOTT',
    'armsphere verified': 'ASV',
  };

  /// Returns a crisp federation short code (explicit field if present,
  /// canonical known abbreviation such as `PAL`, or uppercase initials fallback).
  static String formatOrganizationAbbreviation(
    String? rawName, {
    String? explicitAbbreviation,
    String fallback = 'ORG',
  }) {
    final explicit = (explicitAbbreviation ?? '').trim();
    if (explicit.isNotEmpty && explicit.length <= 8) {
      return explicit.toUpperCase();
    }

    final normalized = formatOrganizationName(rawName, fallback: '').trim();
    if (normalized.isEmpty) return fallback;

    final lookupKey = normalized
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final mapped = _knownFederationAbbreviations[lookupKey];
    if (mapped != null) return mapped;

    // Preserve short standalone acronyms cleanly (e.g. "PAL", "PAF", "WAF").
    if (normalized.length <= 6 && !normalized.contains(' ')) {
      return normalized.toUpperCase();
    }

    const stopWords = {'of', 'the', 'and', 'for', 'in', 'at', 'by', '&', '-'};
    final parts = normalized
        .split(RegExp(r'[\s/\-]+'))
        .map((p) => p.replaceAll(RegExp(r'[^A-Za-z0-9]'), ''))
        .where((p) => p.isNotEmpty && !stopWords.contains(p.toLowerCase()))
        .toList();

    if (parts.isEmpty) {
      return normalized
          .substring(0, normalized.length >= 3 ? 3 : normalized.length)
          .toUpperCase();
    }
    if (parts.length == 1) {
      final word = parts.first.toUpperCase();
      return word.length <= 6 ? word : word.substring(0, 4);
    }

    final initials = parts.map((w) => w[0].toUpperCase()).join();
    return initials.length <= 6 ? initials : initials.substring(0, 6);
  }

  /// Formats arm preference / division labels cleanly (`BOTH ARM` -> `Both Arms`).
  static String formatArmLabel(String? raw, {bool uppercase = false}) {
    final cleaned = (raw ?? '').trim().toUpperCase().replaceAll('_', ' ');
    String label;
    switch (cleaned) {
      case 'BOTH':
      case 'BOTH ARM':
      case 'BOTH ARMS':
        label = 'Both Arms';
        break;
      case 'AMBIDEXTROUS':
        label = 'Ambidextrous';
        break;
      case 'RIGHT':
      case 'RIGHT ARM':
        label = 'Right Arm';
        break;
      case 'LEFT':
      case 'LEFT ARM':
        label = 'Left Arm';
        break;
      default:
        label = cleaned.isEmpty ? 'Right Arm' : _titleCase(cleaned);
    }
    return uppercase ? label.toUpperCase() : label;
  }

  /// Dynamic singular/plural table counter (`1 Pro Table` vs `2 Pro Tables`).
  static String formatProTables(int count) {
    final safeCount = count < 0 ? 0 : count;
    return safeCount == 1 ? '1 Pro Table' : '$safeCount Pro Tables';
  }

  /// Human-readable role badge label (`SYSTEM_ADMIN` -> `System Admin`).
  static String formatRoleLabel(String? raw) {
    final upper = (raw ?? '').trim().toUpperCase();
    switch (upper) {
      case 'SYSTEM_ADMIN':
        return 'System Admin';
      case 'SUPER_ADMIN':
        return 'Super Admin';
      case 'ORG_ADMIN':
      case 'ORGANIZATION_ADMIN':
        return 'Organization Admin';
      case 'FEDERATION_ADMIN':
        return 'Federation Admin';
      case 'TOURNAMENT_OPERATOR':
      case 'ORGANIZER':
        return 'Tournament Operator';
      case 'REFEREE':
      case 'OFFICIAL':
        return 'Certified Referee';
      case 'ATHLETE':
        return 'Athlete';
      default:
        return upper.isEmpty ? 'Athlete' : _titleCase(upper.replaceAll('_', ' '));
    }
  }

  /// Human-readable tournament status (`REGISTRATION_OPEN` -> `Registration Open`).
  static String formatTournamentStatus(String? raw) {
    final upper = (raw ?? '').trim().toUpperCase();
    switch (upper) {
      case 'REGISTRATION_OPEN':
      case 'OPEN':
        return 'Registration Open';
      case 'REGISTRATION_CLOSED':
        return 'Registration Closed';
      case 'DRAFT':
        return 'Draft';
      case 'SCHEDULED':
      case 'PUBLISHED':
      case 'UPCOMING':
        return 'Scheduled';
      case 'WEIGH_IN':
      case 'WEIGH_IN_OPEN':
        return 'Weigh-In Open';
      case 'LIVE':
      case 'IN_PROGRESS':
      case 'ONGOING':
        return 'Live Now';
      case 'COMPLETED':
      case 'FINISHED':
        return 'Completed';
      case 'CANCELLED':
        return 'Cancelled';
      default:
        return upper.isEmpty ? 'Scheduled' : _titleCase(upper.replaceAll('_', ' '));
    }
  }

  /// Human-readable competition division (`SENIOR` -> `Senior`).
  static String formatDivisionLabel(String? raw) {
    final upper = (raw ?? '').trim().toUpperCase();
    switch (upper) {
      case 'SENIOR':
        return 'Senior';
      case 'JUNIOR':
        return 'Junior';
      case 'MASTERS':
        return 'Masters';
      case 'FEMALE':
      case 'WOMEN':
        return 'Women';
      default:
        return upper.isEmpty ? 'Senior' : _titleCase(upper.replaceAll('_', ' '));
    }
  }

  static String _titleCase(String input) {
    return input
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w.length == 1
            ? w.toUpperCase()
            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' ');
  }
}
