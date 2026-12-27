import '../../../core/storage/hive_storage.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/match_result_semantics.dart';

/// Pure Tale of the Tape favorability evaluation (MYTH-04).
///
/// Treats exact ELO ties (`redElo == blueElo`) symmetrically across both Right
/// and Left arms so `EVEN MATCHUP • DEAD HEAT` is emitted without falsely
/// tinting or labeling Red Corner as favored.
class TapeComparisonFavorability {
  final bool isEven;
  final bool redFavored;
  final bool blueFavored;
  final int eloDiff;
  final String headline;
  final String badgeLabel;

  const TapeComparisonFavorability({
    required this.isEven,
    required this.redFavored,
    required this.blueFavored,
    required this.eloDiff,
    required this.headline,
    required this.badgeLabel,
  });

  /// Canonical combined display label used when an even tie pill is shown.
  String get combinedLabel =>
      isEven ? 'EVEN MATCHUP • DEAD HEAT' : '$headline • $badgeLabel';
}

TapeComparisonFavorability resolveTapeComparisonFavorability({
  required int redElo,
  required int blueElo,
  required String redName,
  required String blueName,
}) {
  final diff = (redElo - blueElo).abs();
  if (diff == 0) {
    final even = ArmSphereFormatters.formatEloFavorability(
      eloDiff: 0,
      favoredName: 'EVEN MATCHUP',
    );
    return TapeComparisonFavorability(
      isEven: true,
      redFavored: false,
      blueFavored: false,
      eloDiff: 0,
      headline: even.headline,
      badgeLabel: even.badgeLabel,
    );
  }
  final redLeads = redElo > blueElo;
  final favored = ArmSphereFormatters.formatEloFavorability(
    eloDiff: diff,
    favoredName: redLeads ? redName : blueName,
    opponentName: redLeads ? blueName : redName,
  );
  return TapeComparisonFavorability(
    isEven: favored.isEven,
    redFavored: !favored.isEven && redLeads,
    blueFavored: !favored.isEven && !redLeads,
    eloDiff: diff,
    headline: favored.headline,
    badgeLabel: favored.badgeLabel,
  );
}

/// Evaluates symmetric bilateral dominance for physical & competitive bars.
///
/// Exact ties set `isTie: true` and `redLeads: false, blueLeads: false` so ties
/// never give Red Corner unfair highlight or glow.
({
  bool hasRed,
  bool hasBlue,
  bool isTie,
  bool redLeads,
  bool blueLeads,
}) resolveBilateralBarDominance({
  required double? redVal,
  required double? blueVal,
  bool isPhysical = true,
}) {
  final bool hasRed =
      redVal != null && redVal.isFinite && (!isPhysical || redVal > 0.0);
  final bool hasBlue =
      blueVal != null && blueVal.isFinite && (!isPhysical || blueVal > 0.0);
  final bool isTie = hasRed && hasBlue && redVal == blueVal;
  final bool redLeads = hasRed && !isTie && (!hasBlue || redVal > blueVal);
  final bool blueLeads = hasBlue && !isTie && (!hasRed || blueVal > redVal);
  return (
    hasRed: hasRed,
    hasBlue: hasBlue,
    isTie: isTie,
    redLeads: redLeads,
    blueLeads: blueLeads,
  );
}

/// Pure competitive-truth view model for [MatchDetailScreen] (MYTH-04).
class BoutDossierPresentation {
  final String statusUpper;
  final MatchScoreSemantics semantics;
  final bool isVerifiedStatus;
  final bool isArchived;
  final bool isReopened;
  final bool canHighlightWinner;
  final bool isAWinner;
  final bool isBWinner;
  final bool showWinnerBanner;
  final int? pinCountA;
  final int? pinCountB;
  final bool showPinDominanceModule;
  final bool isCelebrationEligibleBase;
  final num? eloDeltaA;
  final num? eloDeltaB;

  const BoutDossierPresentation({
    required this.statusUpper,
    required this.semantics,
    required this.isVerifiedStatus,
    required this.isArchived,
    required this.isReopened,
    required this.canHighlightWinner,
    required this.isAWinner,
    required this.isBWinner,
    required this.showWinnerBanner,
    required this.pinCountA,
    required this.pinCountB,
    required this.showPinDominanceModule,
    required this.isCelebrationEligibleBase,
    required this.eloDeltaA,
    required this.eloDeltaB,
  });

  bool get hasAnyWinner => isAWinner || isBWinner;
}

int? _parseNonNegativeInt(dynamic raw) {
  if (raw == null) return null;
  int? parsed;
  if (raw is int) {
    parsed = raw;
  } else if (raw is num) {
    parsed = raw.toInt();
  } else {
    parsed = int.tryParse(raw.toString().trim());
  }
  if (parsed == null || parsed < 0) return null;
  return parsed;
}

/// Derives verified-only winner highlighting, strict Pin Dominance availability,
/// and archive/reopen celebration gating from a canonical bout payload.
BoutDossierPresentation resolveBoutDossierPresentation(
  Map<String, dynamic> data,
) {
  final semantics = MatchResultSemanticsHelper.evaluate(data);
  final statusUpper =
      (data['status'] ?? 'VERIFIED').toString().trim().toUpperCase();

  final isVerifiedStatus =
      statusUpper == 'VERIFIED' || statusUpper == 'COMPLETED';
  final isArchived = data['isArchived'] == true ||
      data['archived'] == true ||
      statusUpper == 'ARCHIVED' ||
      (data['archivedAt']?.toString().trim().isNotEmpty ?? false);
  final isReopened = data['isReopened'] == true ||
      (data['reopenedAt']?.toString().trim().isNotEmpty ?? false);

  // Guard: winner crown, gold border, and OFFICIAL WINNER banner appear ONLY
  // on verified/completed bouts without score/winner conflicts or archiving.
  final canHighlightWinner =
      isVerifiedStatus && !semantics.hasScoreConflict && !isArchived;

  final athleteAId =
      (data['athleteAId'] ?? data['challengerId'] ?? '').toString().trim();
  final athleteBId =
      (data['athleteBId'] ?? data['opponentId'] ?? '').toString().trim();
  final winnerId = data['winnerId']?.toString().trim() ?? '';

  final scoreA = semantics.parsedScoreA;
  final scoreB = semantics.parsedScoreB;

  final rawWinnerA = (winnerId.isNotEmpty && winnerId == athleteAId) ||
      (winnerId.isEmpty &&
          semantics.hasConsistentNumericScore &&
          scoreA! > scoreB!);
  final rawWinnerB = (winnerId.isNotEmpty && winnerId == athleteBId) ||
      (winnerId.isEmpty &&
          semantics.hasConsistentNumericScore &&
          scoreB! > scoreA!);

  final isAWinner = canHighlightWinner && rawWinnerA && !rawWinnerB;
  final isBWinner = canHighlightWinner && rawWinnerB && !rawWinnerA;
  final showWinnerBanner = canHighlightWinner && (isAWinner || isBWinner);

  // Strict Pin Dominance guard: require canonical `pinDominanceAvailable == true`
  // AND explicit non-null integer pin counts on both corners. Never infer pins
  // from bout scores such as 3-0 or 2-1.
  // Canonical pin-scored bouts (scoreUnit == 'Pins') carry their pin counts in
  // parsedScoreA/B; explicit pinCount* fields still win when present.
  final bool isCanonicalPinScored = semantics.pinDominanceAvailable &&
      (semantics.scoreUnit ?? '').trim().toUpperCase() == 'PINS';
  final pinCountA = _parseNonNegativeInt(
    data['pinCountA'] ?? data['pinsA'] ?? data['challengerPins'],
  ) ??
      (isCanonicalPinScored ? semantics.parsedScoreA : null);
  final pinCountB = _parseNonNegativeInt(
    data['pinCountB'] ?? data['pinsB'] ?? data['opponentPins'],
  ) ??
      (isCanonicalPinScored ? semantics.parsedScoreB : null);
  final showPinDominanceModule = semantics.pinDominanceAvailable &&
      !semantics.hasScoreConflict &&
      pinCountA != null &&
      pinCountB != null;

  final eloDeltaA = data['challengerEloDelta'] as num?;
  final eloDeltaB = data['opponentEloDelta'] as num?;

  final isCelebrationEligibleBase = canHighlightWinner &&
      !isArchived &&
      !isReopened &&
      (showWinnerBanner || eloDeltaA != null || eloDeltaB != null);

  return BoutDossierPresentation(
    statusUpper: statusUpper,
    semantics: semantics,
    isVerifiedStatus: isVerifiedStatus,
    isArchived: isArchived,
    isReopened: isReopened,
    canHighlightWinner: canHighlightWinner,
    isAWinner: isAWinner,
    isBWinner: isBWinner,
    showWinnerBanner: showWinnerBanner,
    pinCountA: pinCountA,
    pinCountB: pinCountB,
    showPinDominanceModule: showPinDominanceModule,
    isCelebrationEligibleBase: isCelebrationEligibleBase,
    eloDeltaA: eloDeltaA,
    eloDeltaB: eloDeltaB,
  );
}

/// One-time first-view celebration tracker for Official Bout Dossiers (MYTH-04).
///
/// Ensures ELO delta reveal animations run once per `(userScope, matchId)` on
/// fresh verified, non-archived, non-reopened bouts, and render statically at
/// final values on every revisit or whenever animations are reduced.
class BoutCelebrationTracker {
  static const String _hiveKeyPrefix = 'mythic_bout_celebration_v1::';
  static final Set<String> _seenMemoryKeys = <String>{};

  final HiveStorage? _hiveStorage;

  BoutCelebrationTracker({HiveStorage? hiveStorage}) : _hiveStorage = hiveStorage;

  static void clearMemory() {
    _seenMemoryKeys.clear();
  }

  static String _scopedKey(String userScope, String matchId) {
    final normalizedScope =
        userScope.trim().isEmpty ? 'anon' : userScope.trim();
    return '$_hiveKeyPrefix$normalizedScope::${matchId.trim()}';
  }

  bool hasSeen({
    required String userScope,
    required String matchId,
  }) {
    final trimmedId = matchId.trim();
    if (trimmedId.isEmpty) return true;
    final key = _scopedKey(userScope, trimmedId);
    if (_seenMemoryKeys.contains(key)) return true;

    final hive = _hiveStorage;
    if (hive != null) {
      try {
        final raw = hive.getCachedData(key);
        if (raw == true) {
          _seenMemoryKeys.add(key);
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  bool shouldAnimateReveal({
    required String userScope,
    required String matchId,
    required BoutDossierPresentation presentation,
    required bool reducedMotion,
  }) {
    if (reducedMotion) return false;
    if (!presentation.isCelebrationEligibleBase) return false;
    if (hasSeen(userScope: userScope, matchId: matchId)) return false;
    return true;
  }

  Future<void> markSeen({
    required String userScope,
    required String matchId,
  }) async {
    final trimmedId = matchId.trim();
    if (trimmedId.isEmpty) return;
    final key = _scopedKey(userScope, trimmedId);
    _seenMemoryKeys.add(key);
    final hive = _hiveStorage;
    if (hive != null) {
      try {
        await hive.cacheData(key, true);
      } catch (_) {}
    }
  }
}
