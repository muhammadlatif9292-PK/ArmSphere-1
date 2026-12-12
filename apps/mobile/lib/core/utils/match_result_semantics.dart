/// Canonical match result semantics helper (CI-01A).
///
/// Mirrors the backend `matchResultSemantics.ts` contract so every Flutter
/// screen and submission flow:
/// - Reads additive canonical fields (`parsedScoreA`, `parsedScoreB`,
///   `resultMethod`, `scoreOrientationStatus`, `scoreWinnerMismatch`,
///   `scoreUnit`, `pinDominanceAvailable`) first.
/// - Never fabricates `'3-0'`, `'0-0'`, `'Pins'`, or `'REFEREE_DECISION'`.
/// - Never silently reverses historical scores based on `winnerId`.
/// - Converts winner-perspective UI selections into canonical Corner-Ordered
///   (`scoreA-scoreB`, Red/Challenger/Athlete A first) scores before submission.
library;

enum MatchResultMethod {
  scoreLine,
  forfeitInjury,
  walkover,
  bye,
  cancelled,
  refereeDecision,
  unknown,
}

enum MatchScoreOrientationStatus {
  consistent,
  conflict,
  nonNumeric,
  missing,
}

class MatchScoreSemantics {
  final String? rawScoreLine;
  final int? parsedScoreA;
  final int? parsedScoreB;
  final MatchResultMethod resultMethod;
  final MatchScoreOrientationStatus scoreOrientationStatus;
  final bool scoreWinnerMismatch;
  final String? scoreUnit;
  final bool pinDominanceAvailable;

  const MatchScoreSemantics({
    required this.rawScoreLine,
    required this.parsedScoreA,
    required this.parsedScoreB,
    required this.resultMethod,
    required this.scoreOrientationStatus,
    required this.scoreWinnerMismatch,
    required this.scoreUnit,
    required this.pinDominanceAvailable,
  });

  /// True only when a clean, directionally consistent numeric bout score exists.
  bool get hasConsistentNumericScore =>
      resultMethod == MatchResultMethod.scoreLine &&
      scoreOrientationStatus == MatchScoreOrientationStatus.consistent &&
      !scoreWinnerMismatch &&
      parsedScoreA != null &&
      parsedScoreB != null;

  /// True when the historical scoreline disagrees with the recorded winnerId.
  bool get hasScoreConflict =>
      scoreWinnerMismatch ||
      scoreOrientationStatus == MatchScoreOrientationStatus.conflict;
}

class MatchResultSemanticsHelper {
  static final RegExp _pureNumericScoreRegex = RegExp(r'^(\d+)\s*-\s*(\d+)$');

  static MatchResultMethod _parseMethodString(String? raw) {
    final normalized = (raw ?? '')
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[\s/-]+'), '_');
    switch (normalized) {
      case 'SCORE_LINE':
        return MatchResultMethod.scoreLine;
      case 'FORFEIT_INJURY':
      case 'FORFEIT':
      case 'INJURY':
      case 'INJURY_FORFEIT':
        return MatchResultMethod.forfeitInjury;
      case 'WALKOVER':
      case 'WO':
      case 'W_O':
        return MatchResultMethod.walkover;
      case 'BYE':
        return MatchResultMethod.bye;
      case 'CANCELLED':
      case 'CANCELED':
        return MatchResultMethod.cancelled;
      case 'REFEREE_DECISION':
        return MatchResultMethod.refereeDecision;
      default:
        return MatchResultMethod.unknown;
    }
  }

  static MatchScoreOrientationStatus? _parseOrientationString(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'CONSISTENT':
        return MatchScoreOrientationStatus.consistent;
      case 'CONFLICT':
        return MatchScoreOrientationStatus.conflict;
      case 'NON_NUMERIC':
        return MatchScoreOrientationStatus.nonNumeric;
      case 'MISSING':
        return MatchScoreOrientationStatus.missing;
      default:
        return null;
    }
  }

  static int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim());
  }

  static MatchResultMethod? _classifyNonNumericText(String raw) {
    final lower = raw.toLowerCase();
    if (RegExp(r'\bwalkover\b|\bw/o\b|\(w/o\)|\bw\.o\.').hasMatch(lower)) {
      return MatchResultMethod.walkover;
    }
    if (RegExp(r'\bforfeit\b|\binjury\b|\bretired\b|\bmedical\b')
        .hasMatch(lower)) {
      return MatchResultMethod.forfeitInjury;
    }
    if (RegExp(r'\bbye\b|auto[\s-]*advance').hasMatch(lower)) {
      return MatchResultMethod.bye;
    }
    if (RegExp(r'\bcancel(?:led|ed)?\b').hasMatch(lower)) {
      return MatchResultMethod.cancelled;
    }
    return null;
  }

  /// Evaluates canonical match score semantics from an API/Hive match map.
  /// Prefers backend canonical fields when present; otherwise evaluates
  /// non-destructively without ever fabricating `'3-0'` or `'0-0'`.
  static MatchScoreSemantics evaluate(Map<String, dynamic> data) {
    final rawScoreStr = (data['scoreLine'] ?? data['score'])?.toString().trim();
    final rawScoreLine =
        (rawScoreStr != null && rawScoreStr.isNotEmpty) ? rawScoreStr : null;

    final hasCanonicalPayload = data.containsKey('resultMethod') ||
        data.containsKey('scoreOrientationStatus') ||
        data.containsKey('parsedScoreA') ||
        data.containsKey('parsedScoreB');

    if (hasCanonicalPayload) {
      final parsedA = _toInt(data['parsedScoreA'] ?? data['scoreA']);
      final parsedB = _toInt(data['parsedScoreB'] ?? data['scoreB']);
      final method = _parseMethodString(data['resultMethod']?.toString());
      final orientation =
          _parseOrientationString(data['scoreOrientationStatus']?.toString()) ??
              (parsedA != null && parsedB != null
                  ? MatchScoreOrientationStatus.consistent
                  : (rawScoreLine == null
                      ? MatchScoreOrientationStatus.missing
                      : MatchScoreOrientationStatus.nonNumeric));
      final mismatch = data['scoreWinnerMismatch'] == true ||
          orientation == MatchScoreOrientationStatus.conflict;
      final scoreUnit = data['scoreUnit']?.toString();
      final pinDominanceAvailable = data['pinDominanceAvailable'] == true;

      return MatchScoreSemantics(
        rawScoreLine: rawScoreLine,
        parsedScoreA: parsedA,
        parsedScoreB: parsedB,
        resultMethod: method,
        scoreOrientationStatus: orientation,
        scoreWinnerMismatch: mismatch,
        scoreUnit: scoreUnit,
        pinDominanceAvailable: pinDominanceAvailable,
      );
    }

    // Fallback evaluation for locally cached / legacy records without canonical keys
    final statusUpper = (data['status'] ?? '').toString().trim().toUpperCase();
    final explicitWinMethod = _parseMethodString(data['winMethod']?.toString());

    if (statusUpper == 'BYE') {
      return MatchScoreSemantics(
        rawScoreLine: rawScoreLine,
        parsedScoreA: null,
        parsedScoreB: null,
        resultMethod: MatchResultMethod.bye,
        scoreOrientationStatus: rawScoreLine != null
            ? MatchScoreOrientationStatus.nonNumeric
            : MatchScoreOrientationStatus.missing,
        scoreWinnerMismatch: false,
        scoreUnit: null,
        pinDominanceAvailable: false,
      );
    }

    if (statusUpper == 'CANCELLED') {
      return MatchScoreSemantics(
        rawScoreLine: rawScoreLine,
        parsedScoreA: null,
        parsedScoreB: null,
        resultMethod: MatchResultMethod.cancelled,
        scoreOrientationStatus: rawScoreLine != null
            ? MatchScoreOrientationStatus.nonNumeric
            : MatchScoreOrientationStatus.missing,
        scoreWinnerMismatch: false,
        scoreUnit: null,
        pinDominanceAvailable: false,
      );
    }

    if (rawScoreLine == null) {
      return MatchScoreSemantics(
        rawScoreLine: null,
        parsedScoreA: null,
        parsedScoreB: null,
        resultMethod: explicitWinMethod != MatchResultMethod.unknown
            ? explicitWinMethod
            : MatchResultMethod.unknown,
        scoreOrientationStatus: MatchScoreOrientationStatus.missing,
        scoreWinnerMismatch: false,
        scoreUnit: null,
        pinDominanceAvailable: false,
      );
    }

    final nonNumeric = _classifyNonNumericText(rawScoreLine);
    if (nonNumeric != null) {
      return MatchScoreSemantics(
        rawScoreLine: rawScoreLine,
        parsedScoreA: null,
        parsedScoreB: null,
        resultMethod: explicitWinMethod != MatchResultMethod.unknown
            ? explicitWinMethod
            : nonNumeric,
        scoreOrientationStatus: MatchScoreOrientationStatus.nonNumeric,
        scoreWinnerMismatch: false,
        scoreUnit: null,
        pinDominanceAvailable: false,
      );
    }

    final numericMatch = _pureNumericScoreRegex.firstMatch(rawScoreLine);
    if (numericMatch != null) {
      final a = int.parse(numericMatch.group(1)!);
      final b = int.parse(numericMatch.group(2)!);
      final winnerId = data['winnerId']?.toString().trim() ?? '';
      final athleteAId =
          (data['athleteAId'] ?? data['challengerId'])?.toString().trim() ?? '';
      final athleteBId =
          (data['athleteBId'] ?? data['opponentId'])?.toString().trim() ?? '';

      var mismatch = false;
      var orientation = MatchScoreOrientationStatus.consistent;

      if (a == b) {
        if (winnerId.isNotEmpty ||
            statusUpper == 'VERIFIED' ||
            statusUpper == 'COMPLETED') {
          orientation = MatchScoreOrientationStatus.conflict;
          mismatch = winnerId.isNotEmpty;
        }
      } else if (winnerId.isNotEmpty) {
        if (athleteAId.isNotEmpty && winnerId == athleteAId && a < b) {
          orientation = MatchScoreOrientationStatus.conflict;
          mismatch = true;
        } else if (athleteBId.isNotEmpty && winnerId == athleteBId && b < a) {
          orientation = MatchScoreOrientationStatus.conflict;
          mismatch = true;
        }
      }

      return MatchScoreSemantics(
        rawScoreLine: rawScoreLine,
        parsedScoreA: a,
        parsedScoreB: b,
        resultMethod: explicitWinMethod != MatchResultMethod.unknown
            ? explicitWinMethod
            : MatchResultMethod.scoreLine,
        scoreOrientationStatus: orientation,
        scoreWinnerMismatch: mismatch,
        scoreUnit: 'BOUT_POINTS',
        pinDominanceAvailable: false,
      );
    }

    return MatchScoreSemantics(
      rawScoreLine: rawScoreLine,
      parsedScoreA: null,
      parsedScoreB: null,
      resultMethod: explicitWinMethod != MatchResultMethod.unknown
          ? explicitWinMethod
          : MatchResultMethod.unknown,
      scoreOrientationStatus: MatchScoreOrientationStatus.nonNumeric,
      scoreWinnerMismatch: false,
      scoreUnit: null,
      pinDominanceAvailable: false,
    );
  }

  /// Converts a winner-perspective numeric preset (e.g. `'3-1'`) into a
  /// canonical Corner-Ordered (`scoreA-scoreB`, Red/Athlete A first) scoreline.
  /// Never fabricates scores for non-numeric inputs.
  static String toCornerOrderedScoreLine({
    required String winnerPerspectiveScore,
    required bool isWinnerAthleteA,
  }) {
    final trimmed = winnerPerspectiveScore.trim();
    final match = _pureNumericScoreRegex.firstMatch(trimmed);
    if (match == null) return trimmed;
    final high = int.parse(match.group(1)!);
    final low = int.parse(match.group(2)!);
    return isWinnerAthleteA ? '$high-$low' : '$low-$high';
  }

  /// Human-readable label for a match's result method when no consistent
  /// numeric scoreline is available. Never returns `'3-0'` or `'0-0'`.
  static String formatMethodLabel(
    MatchScoreSemantics semantics, {
    bool compact = false,
  }) {
    if (semantics.hasScoreConflict) {
      return compact ? 'REVIEW' : 'Score Under Review';
    }
    switch (semantics.resultMethod) {
      case MatchResultMethod.forfeitInjury:
        return compact ? 'FF' : 'Forfeit / Injury';
      case MatchResultMethod.walkover:
        return compact ? 'W/O' : 'Walkover';
      case MatchResultMethod.bye:
        return 'BYE';
      case MatchResultMethod.cancelled:
        return compact ? 'CANC' : 'Cancelled';
      case MatchResultMethod.refereeDecision:
        return compact ? 'DEC' : 'Referee Decision';
      case MatchResultMethod.scoreLine:
        if (semantics.hasConsistentNumericScore) {
          return '${semantics.parsedScoreA}-${semantics.parsedScoreB}';
        }
        return compact ? 'DONE' : 'Official Result';
      case MatchResultMethod.unknown:
        return compact ? '—' : 'Official Result';
    }
  }

  /// Formats a match summary scoreline for feeds and cards (e.g. Discover).
  static String formatFeedScoreLabel(Map<String, dynamic> data) {
    final semantics = evaluate(data);
    if (semantics.hasConsistentNumericScore) {
      return 'Scoreline  ${semantics.parsedScoreA}-${semantics.parsedScoreB}';
    }
    return formatMethodLabel(semantics);
  }

  /// Formats a match score from a specific athlete's perspective (for Public
  /// Profile match history) ONLY when the underlying corner-ordered score is
  /// consistent; otherwise returns a clean method/review label.
  static String formatAthletePerspectiveScore(
    Map<String, dynamic> data, {
    required bool isChallenger,
  }) {
    final semantics = evaluate(data);
    if (semantics.hasConsistentNumericScore) {
      final a = semantics.parsedScoreA!;
      final b = semantics.parsedScoreB!;
      return isChallenger ? '$a — $b' : '$b — $a';
    }
    return formatMethodLabel(semantics);
  }
}
