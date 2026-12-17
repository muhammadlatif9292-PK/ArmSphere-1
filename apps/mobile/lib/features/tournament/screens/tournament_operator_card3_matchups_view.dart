import 'dart:math' as math;
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_horizontal_chip_strip.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/status_chip.dart';
import '../services/tournament_offline_store.dart';
import 'tournament_operator_hub_cards_views.dart';

/// Card 3 — Matchups & Brackets Screen (Operator Tournament Hub)
///
/// Implements:
/// 1. Manual Pairing, Smart "Random Matchups" (by Elo, PRs, and Max Lift), and
///    Odd-Numbered "BYE (Auto-Advance to Next Round)" handling + full manual edit/swap.
/// 2. Context-Aware Filter Bars (NO Superfights vs. Elimination filter since locked in Card 1):
///    - Weight Category Filters (70kg Right, 70kg Left, 80kg Right, etc.)
///    - Pairing Status Filters ("Matched Up" vs. "Non-Matched Up")
///    - Completion Status Filters (inside Matched Up: "Pending", "Done", "All")
///    - Elimination Round Filters (ONLY shown for Elimination formats; hidden for Superfights):
///      "First Round / First Matchups", "Second Round Matches", ..., up to "Final"
///    - Table Filters (ONLY shown when No. of Tables > 1): "Table 1", "Table 2", etc.
/// 3. Matchup Card UI (Left-vs-Right athlete layout with Name, Elo, PR/Max Lift badge, Table badge):
///    - Superfights: Compact result badge showing Elo point transfer (+N ELO <- -N ELO),
///      "Winner" highlighted on winner side, "Loss" on loser side, or "Pending".
///    - Elimination: Loss Counter Badges ("0L", "1L", "2L", "3L", "Eliminated") and
///      automatic survivor advancement into next round matchups up to the "Final".
/// 4. Round Locking & Operator "Next Round Matchups & Cancel Any Left Pending" Override.
/// 5. Multi-Table Display & Manual Table Reassignment (when Tables > 1) +
///    Dynamic Free-Table Queue & Absent Players Rule ("Skip for Now / Play Next Matchup").
/// 6. Automatic Category Winners / Podium Summary Card (1st, 2nd, 3rd Place) &
///    Overall Tournament Winners Summary connected directly to Card 1 Awards & Prizes.
class Card3MatchupsBracketsView extends StatefulWidget {
  final Map<String, dynamic> tournament;
  final List<Map<String, String>> separatedDivisions;
  final List<Map<String, dynamic>> appliedAthletes;
  final String autoSaveBannerText;
  final Future<void> Function({
    required Map<String, dynamic> updatedMatchupsState,
    required List<Map<String, dynamic>> updatedAthletes,
    required String actionType,
    required Map<String, dynamic> syncPayload,
    required String bannerMessage,
  }) onCommitMatchupsAction;
  final VoidCallback onBackToHub;

  const Card3MatchupsBracketsView({
    super.key,
    required this.tournament,
    required this.separatedDivisions,
    required this.appliedAthletes,
    required this.autoSaveBannerText,
    required this.onCommitMatchupsAction,
    required this.onBackToHub,
  });

  @override
  State<Card3MatchupsBracketsView> createState() =>
      _Card3MatchupsBracketsViewState();
}

class _Card3MatchupsBracketsViewState extends State<Card3MatchupsBracketsView> {
  late String _selectedCategory;
  String _pairingFilter = 'MATCHED_UP'; // 'MATCHED_UP' | 'NON_MATCHED_UP'
  String _completionFilter = 'ALL'; // 'ALL' | 'PENDING' | 'DONE'
  int _selectedRound = 1;
  String _selectedTableFilter = 'ALL'; // 'ALL' | 'Table 1' | 'Table 2' ...
  String _byeAssignmentPolicy = 'HIGHEST_ELO_PR'; // 'HIGHEST_ELO_PR' | 'RANDOM'

  late Map<String, dynamic> _matchupsState;
  late List<Map<String, dynamic>> _athletes;

  @override
  void initState() {
    super.initState();
    _athletes = _normalizeAthletesWithPrAndMaxLift(widget.appliedAthletes);
    final categories = _availableCategoryLabels();
    _selectedCategory =
        categories.isNotEmpty ? categories.first : '70 kg • Right Arm';

    final rawState = widget.tournament['card3MatchupsState'];
    _matchupsState = rawState is Map
        ? Map<String, dynamic>.from(rawState)
        : <String, dynamic>{
            'matchesByCategory': <String, dynamic>{},
            'unlockedRoundsByCategory': <String, dynamic>{},
            'lastFreedTable': null,
            'lastAutoAssignedSummary': null,
          };

    _ensureInitialMatchupsSeededForCategories(categories);
    _sanitizeDuplicateOrSoloMatchesForAllCategories(categories);
    _synchronizeDynamicFreeTableActiveSlots(_selectedCategory);
  }

  @override
  void didUpdateWidget(covariant Card3MatchupsBracketsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tournament['card3MatchupsState'] is Map) {
      _matchupsState = Map<String, dynamic>.from(
        widget.tournament['card3MatchupsState'] as Map,
      );
    }
    _athletes = _normalizeAthletesWithPrAndMaxLift(widget.appliedAthletes);
    _sanitizeDuplicateOrSoloMatchesForAllCategories(_availableCategoryLabels());
  }

  bool get _isSuperfights {
    final fmt = (widget.tournament['formatCategory'] ?? 'ELIMINATION')
        .toString()
        .toUpperCase();
    return fmt == 'SUPERFIGHTS';
  }

  String get _eliminationSubFormat {
    return (widget.tournament['eliminationSubFormat'] ?? 'DOUBLE_ELIMINATION')
        .toString()
        .toUpperCase();
  }

  int get _maxLossesBeforeElimination {
    if (_isSuperfights) return 999;
    switch (_eliminationSubFormat) {
      case 'SINGLE_ELIMINATION':
        return 1;
      case 'DOUBLE_ELIMINATION':
        return 2;
      case 'THREE_LOSS_ELIMINATION':
        return 3;
      case 'LAST_ONE_STANDING':
        return 1;
      default:
        return 2;
    }
  }

  int get _tableCount {
    return ((widget.tournament['tableCount'] as num?)?.toInt() ?? 1)
        .clamp(1, 12);
  }

  String get _tableAssignmentMode {
    final raw = (widget.tournament['tableAssignmentMode'] ?? '')
        .toString()
        .toUpperCase();
    if (raw.isEmpty) {
      return _tableCount > 1 ? 'DYNAMIC_FREE_TABLE_QUEUE' : 'SINGLE_TABLE_DEFAULT';
    }
    return raw;
  }

  bool get _isDynamicFreeTableMode {
    if (_tableCount <= 1) return false;
    return _tableAssignmentMode == 'DYNAMIC_FREE_TABLE_QUEUE' ||
        _tableAssignmentMode == 'DYNAMIC_FREE_TABLE' ||
        _matchupsState['forceDynamicFreeTableQueue'] == true;
  }

  List<String> get _tableNames {
    final tables = (widget.tournament['tables'] as List?) ?? const [];
    final names = <String>[];
    for (int i = 1; i <= _tableCount; i++) {
      final found = tables
          .whereType<Map>()
          .where((t) => t['tableNumber'] == i)
          .firstOrNull;
      names.add(found?['tableName']?.toString() ?? 'Table $i');
    }
    return names;
  }

  Map<String, dynamic> get _awardsConfig {
    final raw = widget.tournament['awardsConfig'];
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return <String, dynamic>{
      'isConfigured': true,
      'rewardType': 'CASH_AND_AWARDS',
      'winnerStructure': 'PER_CATEGORY_WINNERS',
      'topNCount': 3,
      'tiers': <Map<String, dynamic>>[
        {
          'position': 1,
          'label': '1st Place Winner',
          'cashAmountPkr': 25000,
          'awardTitle': 'Gold Medal & Champion Trophy',
        },
        {
          'position': 2,
          'label': '2nd Place Runner-Up',
          'cashAmountPkr': 15000,
          'awardTitle': 'Silver Medal',
        },
        {
          'position': 3,
          'label': '3rd Place Podium',
          'cashAmountPkr': 7500,
          'awardTitle': 'Bronze Medal',
        },
      ],
    };
  }

  String _formatPrizeForPosition(int position) {
    final cfg = _awardsConfig;
    final rawTiers = (cfg['tiers'] as List?) ?? const [];
    final tier = rawTiers
        .whereType<Map>()
        .where((t) => ((t['position'] as num?)?.toInt() ?? 0) == position)
        .firstOrNull;

    final cashPkr = (tier?['cashAmountPkr'] as num?)?.toInt() ??
        (position == 1 ? 25000 : (position == 2 ? 15000 : 7500));
    return 'PKR $cashPkr';
  }

  String _canonicalAthleteKey(Map<String, dynamic> a) {
    final key = (a['athleteId'] ?? a['userId'] ?? a['id'] ?? '').toString().trim();
    return key;
  }

  String _formatAthleteStatLine(Map<String, dynamic> athlete) {
    final isWalkIn = isWalkInUnratedAthlete(athlete);
    final elo = resolveAthleteElo(athlete);
    final prKg = resolveAthletePrKg(athlete);
    final eloPart = formatAthleteEloLabel(elo, isWalkInUnrated: isWalkIn);
    if (prKg != null) {
      return '$eloPart • PR ${prKg.toStringAsFixed(0)}kg';
    }
    return eloPart;
  }

  List<Map<String, dynamic>> _normalizeAthletesWithPrAndMaxLift(
    List<Map<String, dynamic>> source,
  ) {
    final seen = <String>{};
    final deduped = <Map<String, dynamic>>[];
    for (final a in source) {
      final key = _canonicalAthleteKey(a);
      if (key.isNotEmpty && !seen.add(key)) continue;
      final isWalkIn = isWalkInUnratedAthlete(a);
      final int? elo = resolveAthleteElo(a);
      final double? existingPr = resolveAthletePrKg(a);
      final rawMax = a['maxLiftKg'];
      final double? existingMaxLift = isWalkIn
          ? null
          : (rawMax is num && rawMax.toDouble() > 0
              ? rawMax.toDouble()
              : (double.tryParse(rawMax?.toString() ?? '') != null &&
                      (double.tryParse(rawMax?.toString() ?? '') ?? 0) > 0
                  ? double.tryParse(rawMax?.toString() ?? '')
                  : null));
      deduped.add(<String, dynamic>{
        ...a,
        'isWalkInUnrated': isWalkIn,
        'excludeFromElo': isWalkIn || a['excludeFromElo'] == true,
        'eloRating': elo,
        'elo': elo,
        'clubName': resolveAthleteClub(a),
        'prKg': existingPr,
        'maxLiftKg': existingMaxLift,
        'lossesCount': (a['lossesCount'] as num?)?.toInt() ?? 0,
      });
    }
    return deduped;
  }

  List<String> _availableCategoryLabels() {
    final labels = <String>[];
    final canonicalDivs = widget.separatedDivisions.isNotEmpty
        ? widget.separatedDivisions
        : TournamentOfflineStore.extractRealTournamentDivisions(
            widget.tournament,
          );
    for (final d in canonicalDivs) {
      final l = (d['label'] ?? '').trim();
      if (l.isNotEmpty && !labels.contains(l)) {
        labels.add(l);
      }
    }
    if (labels.isEmpty) {
      for (final a in _athletes) {
        final l = (a['divisionLabel'] ?? a['categoryLabel'] ?? '')
            .toString()
            .trim();
        if (l.isNotEmpty && !labels.contains(l)) {
          labels.add(l);
        }
      }
    }
    return labels;
  }

  List<Map<String, dynamic>> _athletesInCategory(String categoryLabel) {
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];
    for (final a in _athletes) {
      if (a['weighInStatus'] == 'UNMATCHED_OUT') continue;
      final rawCat = (a['divisionLabel'] ?? a['categoryLabel'] ?? '')
          .toString()
          .trim();
      final matches = rawCat == categoryLabel ||
          TournamentOfflineStore.divisionsMatch(
            labelA: categoryLabel,
            weightB:
                (a['weightClass'] ?? a['registeredWeightLabel'] ?? '').toString(),
            armB: (a['armCode'] ?? a['arm'] ?? '').toString(),
            labelB: rawCat,
          );
      if (!matches) continue;
      final key = _canonicalAthleteKey(a);
      if (key.isNotEmpty && !seen.add(key)) continue;
      result.add(a);
    }
    return result;
  }

  double _compositeSmartScore(Map<String, dynamic> athlete) {
    if (isWalkInUnratedAthlete(athlete)) return 0.0;
    final elo = (resolveAthleteElo(athlete) ?? 1000).toDouble();
    final pr = resolveAthletePrKg(athlete) ?? 0.0;
    final rawMax = athlete['maxLiftKg'];
    final maxLift = rawMax is num && rawMax.toDouble() > 0 ? rawMax.toDouble() : 0.0;
    return elo + (pr * 4.5) + (maxLift * 3.5);
  }

  String _pickTableForMatch(String categoryLabel, int matchIdx) {
    final names = _tableNames;
    if (names.isEmpty) return 'Table 1';
    if (names.length == 1) return names.first;

    final mode = _tableAssignmentMode;
    final tables = (widget.tournament['tables'] as List?) ?? const [];
    if (mode == 'CATEGORY_BY_TABLE') {
      for (final raw in tables) {
        if (raw is! Map) continue;
        final assigned = (raw['assignedCategoryDivisionIds'] as List?) ?? const [];
        for (final div in widget.separatedDivisions) {
          if (div['label'] == categoryLabel &&
              assigned.contains(div['divisionId'])) {
            return raw['tableName']?.toString() ?? 'Table 1';
          }
        }
      }
    }
    return names[matchIdx % names.length];
  }

  List<Map<String, dynamic>> _getMatchesForCategory(String categoryLabel) {
    final map = (_matchupsState['matchesByCategory'] is Map)
        ? Map<String, dynamic>.from(_matchupsState['matchesByCategory'] as Map)
        : <String, dynamic>{};
    final rawList = map[categoryLabel];
    if (rawList is List) {
      return rawList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return <Map<String, dynamic>>[];
  }

  void _setMatchesForCategory(
    String categoryLabel,
    List<Map<String, dynamic>> matches,
  ) {
    final byCat = (_matchupsState['matchesByCategory'] is Map)
        ? Map<String, dynamic>.from(_matchupsState['matchesByCategory'] as Map)
        : <String, dynamic>{};
    byCat[categoryLabel] = matches;
    _matchupsState = <String, dynamic>{
      ..._matchupsState,
      'matchesByCategory': byCat,
    };
  }

  bool _isRoundUnlockedByOverride(String categoryLabel, int roundNumber) {
    if (roundNumber <= 1) return true;
    final unlockedMap = (_matchupsState['unlockedRoundsByCategory'] is Map)
        ? Map<String, dynamic>.from(
            _matchupsState['unlockedRoundsByCategory'] as Map)
        : <String, dynamic>{};
    final list = unlockedMap[categoryLabel];
    if (list is List) {
      return list.map((e) => (e as num).toInt()).contains(roundNumber);
    }
    return false;
  }

  void _markRoundUnlockedByOverride(String categoryLabel, int roundNumber) {
    final unlockedMap = (_matchupsState['unlockedRoundsByCategory'] is Map)
        ? Map<String, dynamic>.from(
            _matchupsState['unlockedRoundsByCategory'] as Map)
        : <String, dynamic>{};
    final existing = (unlockedMap[categoryLabel] is List)
        ? (unlockedMap[categoryLabel] as List)
            .map((e) => (e as num).toInt())
            .toSet()
        : <int>{1};
    existing.add(roundNumber);
    unlockedMap[categoryLabel] = existing.toList();
    _matchupsState = <String, dynamic>{
      ..._matchupsState,
      'unlockedRoundsByCategory': unlockedMap,
    };
  }

  /// Dynamically calculates the Elimination Round Tabs for a category based on player count.
  List<Map<String, dynamic>> _buildDynamicRoundTabs(String categoryLabel) {
    if (_isSuperfights) {
      return const [
        {'round': 1, 'label': 'Superfight Bouts'},
      ];
    }
    final count = math.max(2, _athletesInCategory(categoryLabel).length);
    final baseRounds = (math.log(count) / math.ln2).ceil().clamp(2, 6);
    final extraRounds = _maxLossesBeforeElimination > 1 ? 1 : 0;
    final totalRounds = (baseRounds + extraRounds).clamp(2, 6);

    final existingMatches = _getMatchesForCategory(categoryLabel);
    int highestExistingRound = 1;
    for (final m in existingMatches) {
      final r = (m['roundNumber'] as num?)?.toInt() ?? 1;
      if (r > highestExistingRound) highestExistingRound = r;
    }
    final finalRoundCount = math.max(totalRounds, highestExistingRound);

    final tabs = <Map<String, dynamic>>[];
    for (int r = 1; r <= finalRoundCount; r++) {
      String label;
      if (r == 1) {
        label = 'Round 1';
      } else if (r == finalRoundCount) {
        label = 'Final';
      } else if (r == finalRoundCount - 1 && finalRoundCount >= 3) {
        label = 'Round $r • Semi-Final';
      } else {
        label = 'Round $r';
      }
      tabs.add({'round': r, 'label': label});
    }
    return tabs;
  }

  void _ensureInitialMatchupsSeededForCategories(List<String> categories) {
    for (final cat in categories) {
      final catAthletes = _athletesInCategory(cat);
      if (catAthletes.length < 2) {
        // Never seed bouts or BYEs for a division with fewer than 2 athletes.
        continue;
      }
      final existing = _getMatchesForCategory(cat);
      if (existing.isEmpty) {
        final built = _generateSmartRandomMatchupsList(
          categoryLabel: cat,
          roundNumber: 1,
          candidates: catAthletes,
        );
        _setMatchesForCategory(cat, built);
      }
    }
  }

  /// Removes any duplicate bouts/BYEs for the same athlete within the same
  /// `(categoryLabel, roundNumber)` and purges invalid solo-athlete BYEs when
  /// fewer than 2 athletes exist in that division.
  void _sanitizeDuplicateOrSoloMatchesForAllCategories(List<String> categories) {
    for (final cat in categories) {
      final catAthletes = _athletesInCategory(cat);
      final existing = _getMatchesForCategory(cat);
      if (existing.isEmpty) continue;

      if (catAthletes.length < 2) {
        final nonByeMatches =
            existing.where((m) => m['isBye'] != true).toList();
        if (nonByeMatches.length != existing.length) {
          _setMatchesForCategory(cat, nonByeMatches);
        }
        continue;
      }

      final seenByRound = <int, Set<String>>{};
      final cleaned = <Map<String, dynamic>>[];
      for (final m in existing) {
        final r = (m['roundNumber'] as num?)?.toInt() ?? 1;
        final roundSeen = seenByRound.putIfAbsent(r, () => <String>{});
        final aId = (m['athleteAAthleteId'] ?? m['athleteAId'] ?? '')
            .toString()
            .trim();
        final isBye = m['isBye'] == true;
        final bId = isBye
            ? ''
            : (m['athleteBAthleteId'] ?? m['athleteBId'] ?? '')
                .toString()
                .trim();

        // Skip duplicate bout or duplicate BYE for an athlete already paired in this round
        if (aId.isNotEmpty && roundSeen.contains(aId)) continue;
        if (!isBye && bId.isNotEmpty && roundSeen.contains(bId)) continue;

        if (aId.isNotEmpty) roundSeen.add(aId);
        if (!isBye && bId.isNotEmpty) roundSeen.add(bId);
        cleaned.add(m);
      }

      if (cleaned.length != existing.length) {
        _setMatchesForCategory(cat, cleaned);
      }
    }
  }

  /// Ensures each available table in Dynamic Free-Table mode has at most 1 active
  /// on-table match in the current round, while remaining pending matches are queued in order.
  void _synchronizeDynamicFreeTableActiveSlots(String categoryLabel) {
    if (_tableCount <= 1) return;
    final allMatches = _getMatchesForCategory(categoryLabel);
    if (allMatches.isEmpty) return;

    final busyTables = <String>{};
    final updated = <Map<String, dynamic>>[];

    // Sort by roundNumber, then queueOrderRank (or matchIndex)
    final sorted = List<Map<String, dynamic>>.from(allMatches)
      ..sort((a, b) {
        final rA = (a['roundNumber'] as num?)?.toInt() ?? 1;
        final rB = (b['roundNumber'] as num?)?.toInt() ?? 1;
        if (rA != rB) return rA.compareTo(rB);
        final qA = (a['queueOrderRank'] as num?)?.toInt() ??
            ((a['matchIndex'] as num?)?.toInt() ?? 1) * 10;
        final qB = (b['queueOrderRank'] as num?)?.toInt() ??
            ((b['matchIndex'] as num?)?.toInt() ?? 1) * 10;
        return qA.compareTo(qB);
      });

    for (final m in sorted) {
      final st = (m['status'] ?? 'PENDING').toString().toUpperCase();
      final isBye = m['isBye'] == true;
      final r = (m['roundNumber'] as num?)?.toInt() ?? 1;
      final tName = (m['assignedTable'] ?? _tableNames.first).toString();
      if (st == 'PENDING' && !isBye && r == _selectedRound) {
        if (!busyTables.contains(tName)) {
          busyTables.add(tName);
          updated.add({
            ...m,
            'tableQueueStatus': 'ACTIVE_AT_TABLE',
          });
        } else {
          updated.add({
            ...m,
            'tableQueueStatus':
                m['tableQueueStatus'] == 'DEFERRED_PLAYS_NEXT'
                    ? 'DEFERRED_PLAYS_NEXT'
                    : 'QUEUED_FOR_FREE_TABLE',
          });
        }
      } else {
        updated.add({
          ...m,
          'tableQueueStatus': st == 'DONE' ? 'COMPLETED_TABLE_FREED' : 'INACTIVE',
        });
      }
    }

    _setMatchesForCategory(categoryLabel, updated);
  }

  /// Builds smart matchups ordered by composite Elo + PR + Max Lift,
  /// and handles odd numbers of athletes (when >= 3) with a single idempotent
  /// "BYE (Auto-Advance to Next Round)". Never creates bouts or BYEs when < 2 athletes exist.
  List<Map<String, dynamic>> _generateSmartRandomMatchupsList({
    required String categoryLabel,
    required int roundNumber,
    required List<Map<String, dynamic>> candidates,
    String? forcedByeAthleteId,
  }) {
    // Deduplicate candidates strictly by canonical athlete key so one athlete
    // can NEVER receive two bouts or two BYEs in the same round.
    final seenKeys = <String>{};
    final uniqueCandidates = <Map<String, dynamic>>[];
    for (final c in candidates) {
      final key = _canonicalAthleteKey(c);
      if (key.isNotEmpty && !seenKeys.add(key)) continue;
      uniqueCandidates.add(c);
    }

    // Strict guard: require at least 2 distinct athletes to generate any matchups or BYE.
    if (uniqueCandidates.length < 2) return <Map<String, dynamic>>[];

    final sorted = List<Map<String, dynamic>>.from(uniqueCandidates)
      ..sort((a, b) =>
          _compositeSmartScore(b).compareTo(_compositeSmartScore(a)));

    Map<String, dynamic>? byeAthlete;
    final pool = List<Map<String, dynamic>>.from(sorted);

    // Odd Number of Athletes (3, 5, 7, ...): exactly 1 BYE Auto-Advance
    if (pool.length % 2 == 1) {
      if (forcedByeAthleteId != null) {
        final idx =
            pool.indexWhere((a) => a['id']?.toString() == forcedByeAthleteId);
        if (idx != -1) {
          byeAthlete = pool.removeAt(idx);
        }
      }
      if (byeAthlete == null) {
        if (_byeAssignmentPolicy == 'RANDOM') {
          final rndIdx = DateTime.now().millisecondsSinceEpoch % pool.length;
          byeAthlete = pool.removeAt(rndIdx);
        } else {
          // Highest Elo / PR / Max Lift receives automatic BYE
          byeAthlete = pool.removeAt(0);
        }
      }
    }

    final result = <Map<String, dynamic>>[];
    int matchIndex = 1;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    for (int i = 0; i + 1 < pool.length; i += 2) {
      final a = pool[i];
      final b = pool[i + 1];
      final aUnrated = isWalkInUnratedAthlete(a);
      final bUnrated = isWalkInUnratedAthlete(b);
      final matchEloExcluded = aUnrated || bUnrated;
      final table = _pickTableForMatch(categoryLabel, matchIndex - 1);
      final isInitialOnTable = matchIndex <= _tableCount;
      result.add({
        'id': 'm_${categoryLabel.hashCode.abs()}_r${roundNumber}_${matchIndex}_$nowMs',
        'categoryLabel': categoryLabel,
        'roundNumber': roundNumber,
        'matchIndex': matchIndex,
        'queueOrderRank': matchIndex * 10,
        'isBye': false,
        'excludeFromElo': matchEloExcluded,
        'isWalkInUnratedMatch': matchEloExcluded,
        'athleteAId': a['id'].toString(),
        'athleteAAthleteId': _canonicalAthleteKey(a),
        'athleteAName': a['athleteName'].toString(),
        'athleteAIsWalkInUnrated': aUnrated,
        'athleteAElo': resolveAthleteElo(a),
        'athleteAPrKg': resolveAthletePrKg(a),
        'athleteAMaxLiftKg': aUnrated ? null : (a['maxLiftKg'] as num?)?.toDouble(),
        'athleteALosses': (a['lossesCount'] as num?)?.toInt() ?? 0,
        'athleteBId': b['id'].toString(),
        'athleteBAthleteId': _canonicalAthleteKey(b),
        'athleteBName': b['athleteName'].toString(),
        'athleteBIsWalkInUnrated': bUnrated,
        'athleteBElo': resolveAthleteElo(b),
        'athleteBPrKg': resolveAthletePrKg(b),
        'athleteBMaxLiftKg': bUnrated ? null : (b['maxLiftKg'] as num?)?.toDouble(),
        'athleteBLosses': (b['lossesCount'] as num?)?.toInt() ?? 0,
        'assignedTable': table,
        'tableQueueStatus':
            isInitialOnTable ? 'ACTIVE_AT_TABLE' : 'QUEUED_FOR_FREE_TABLE',
        'absentSkippedCount': 0,
        'deferredNote': null,
        'status': 'PENDING', // 'PENDING' | 'DONE' | 'CANCELLED_PENDING'
        'winnerId': null,
        'loserId': null,
        'eloTransferDelta': matchEloExcluded ? 0 : null,
        'scoreLine': null,
      });
      matchIndex++;
    }

    if (byeAthlete != null) {
      final byeUnrated = isWalkInUnratedAthlete(byeAthlete);
      final table = _pickTableForMatch(categoryLabel, matchIndex - 1);
      result.add({
        'id':
            'm_bye_${categoryLabel.hashCode.abs()}_r${roundNumber}_${matchIndex}_$nowMs',
        'categoryLabel': categoryLabel,
        'roundNumber': roundNumber,
        'matchIndex': matchIndex,
        'queueOrderRank': matchIndex * 10,
        'isBye': true,
        'excludeFromElo': true,
        'athleteAId': byeAthlete['id'].toString(),
        'athleteAAthleteId': _canonicalAthleteKey(byeAthlete),
        'athleteAName': byeAthlete['athleteName'].toString(),
        'athleteAIsWalkInUnrated': byeUnrated,
        'athleteAElo': resolveAthleteElo(byeAthlete),
        'athleteAPrKg': resolveAthletePrKg(byeAthlete),
        'athleteAMaxLiftKg':
            byeUnrated ? null : (byeAthlete['maxLiftKg'] as num?)?.toDouble(),
        'athleteALosses': (byeAthlete['lossesCount'] as num?)?.toInt() ?? 0,
        'athleteBId': 'BYE',
        'athleteBName': 'BYE (Auto-Advance to Next Round)',
        'athleteBElo': null,
        'athleteBPrKg': null,
        'athleteBMaxLiftKg': null,
        'athleteBLosses': 0,
        'assignedTable': table,
        'tableQueueStatus': 'COMPLETED_TABLE_FREED',
        'absentSkippedCount': 0,
        'deferredNote': null,
        'status': 'DONE', // BYE automatically advances
        'winnerId': byeAthlete['id'].toString(),
        'loserId': null,
        'eloTransferDelta': 0,
        'scoreLine': 'BYE • AUTO-ADVANCE',
      });
    }

    return result;
  }

  /// Dynamically rebuilds the next round (`roundNumber + 1`) preview/live matchups
  /// whenever results are submitted in `roundNumber` (for Elimination tournaments).
  void _rebuildNextRoundFromSubmittedResults(
    String categoryLabel,
    int completedRound,
  ) {
    if (_isSuperfights) return;
    final allMatches = _getMatchesForCategory(categoryLabel);
    final currentRoundMatches = allMatches
        .where(
            (m) => ((m['roundNumber'] as num?)?.toInt() ?? 1) == completedRound)
        .toList();

    if (currentRoundMatches.isEmpty) return;

    // Collect athletes whose matches in `completedRound` are already DONE
    // and who have not reached the elimination loss threshold.
    final advancingAthleteIds = <String>{};
    for (final m in currentRoundMatches) {
      final st = (m['status'] ?? 'PENDING').toString().toUpperCase();
      if (st != 'DONE') continue;

      if (m['isBye'] == true) {
        final aId = m['athleteAId']?.toString() ?? '';
        if (aId.isNotEmpty) advancingAthleteIds.add(aId);
        continue;
      }

      final aId = m['athleteAId']?.toString() ?? '';
      final bId = m['athleteBId']?.toString() ?? '';
      final aAthlete =
          _athletes.where((x) => x['id']?.toString() == aId).firstOrNull;
      final bAthlete =
          _athletes.where((x) => x['id']?.toString() == bId).firstOrNull;

      final aLosses = (aAthlete?['lossesCount'] as num?)?.toInt() ?? 0;
      final bLosses = (bAthlete?['lossesCount'] as num?)?.toInt() ?? 0;

      if (aId.isNotEmpty && aLosses < _maxLossesBeforeElimination) {
        advancingAthleteIds.add(aId);
      }
      if (bId.isNotEmpty && bLosses < _maxLossesBeforeElimination) {
        advancingAthleteIds.add(bId);
      }
    }

    final advancingAthletes = _athletesInCategory(categoryLabel)
        .where((a) => advancingAthleteIds.contains(a['id']?.toString()))
        .toList();

    final nextRound = completedRound + 1;
    final otherRoundsMatches = allMatches
        .where((m) => ((m['roundNumber'] as num?)?.toInt() ?? 1) != nextRound)
        .toList();

    if (advancingAthletes.length >= 2) {
      final nextRoundBuilt = _generateSmartRandomMatchupsList(
        categoryLabel: categoryLabel,
        roundNumber: nextRound,
        candidates: advancingAthletes,
      );
      _setMatchesForCategory(categoryLabel, [
        ...otherRoundsMatches,
        ...nextRoundBuilt,
      ]);
    } else {
      _setMatchesForCategory(categoryLabel, otherRoundsMatches);
    }
  }

  /// Checks whether submitting results in `roundNumber` is currently allowed.
  bool _canSubmitResultsInRound(String categoryLabel, int roundNumber) {
    if (roundNumber <= 1 || _isSuperfights) return true;
    if (_isRoundUnlockedByOverride(categoryLabel, roundNumber)) return true;

    final allMatches = _getMatchesForCategory(categoryLabel);
    final prevRoundMatches = allMatches
        .where(
            (m) => ((m['roundNumber'] as num?)?.toInt() ?? 1) == roundNumber - 1)
        .toList();
    if (prevRoundMatches.isEmpty) return false;
    return prevRoundMatches.every((m) {
      final st = (m['status'] ?? 'PENDING').toString().toUpperCase();
      return st == 'DONE' || st == 'CANCELLED_PENDING';
    });
  }

  /// MULTI-TABLE MANUAL REASSIGNMENT:
  /// Allows the operator to manually select and change any matchup from one table to another
  /// at any time with instant optimistic UI update and background sync.
  Future<void> _reassignMatchupTable(
    Map<String, dynamic> match,
    String newTable,
  ) async {
    final previousTable = (match['assignedTable'] ?? 'Table 1').toString();
    if (previousTable == newTable) return;

    HapticFeedback.selectionClick();
    final matchId = match['id'].toString();
    final updated = _getMatchesForCategory(_selectedCategory).map((m) {
      if (m['id'].toString() != matchId) return m;
      return <String, dynamic>{
        ...m,
        'assignedTable': newTable,
        'tableQueueStatus': 'ACTIVE_AT_TABLE',
      };
    }).toList();

    setState(() {
      _setMatchesForCategory(_selectedCategory, updated);
      _synchronizeDynamicFreeTableActiveSlots(_selectedCategory);
    });

    await widget.onCommitMatchupsAction(
      updatedMatchupsState: _matchupsState,
      updatedAthletes: _athletes,
      actionType: 'REASSIGN_MATCHUP_TABLE',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'categoryLabel': _selectedCategory,
        'matchId': matchId,
        'previousTable': previousTable,
        'assignedTable': newTable,
      },
      bannerMessage:
          'Saved / Done • Match #${match['matchIndex']} Moved from $previousTable → $newTable',
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: Text(
          'Saved / Done: Match #${match['matchIndex']} (${match['athleteAName']} vs. ${match['athleteBName']}) reassigned to $newTable.',
        ),
        type: CrystalToastType.info,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// DYNAMIC FREE-TABLE QUEUE — ABSENT / NOT PRESENT PLAYERS HANDLING:
  /// "Skip for Now / Play Next Matchup"
  /// Immediately promotes the next ready pending matchup onto `freedOrCurrentTable`
  /// while keeping the absent matchup queued right behind it so it plays right after them.
  Future<void> _handleSkipAbsentAndPlayNextMatchup(
    Map<String, dynamic> absentMatch,
  ) async {
    HapticFeedback.heavyImpact();
    final roundNumber = (absentMatch['roundNumber'] as num?)?.toInt() ?? 1;
    final tableName = (absentMatch['assignedTable'] ?? _tableNames.first).toString();
    final absentMatchId = absentMatch['id'].toString();

    final allMatches = _getMatchesForCategory(_selectedCategory);
    final pendingCandidates = allMatches
        .where((m) =>
            ((m['roundNumber'] as num?)?.toInt() ?? 1) == roundNumber &&
            m['isBye'] != true &&
            (m['status'] ?? 'PENDING').toString().toUpperCase() == 'PENDING' &&
            m['id'].toString() != absentMatchId)
        .toList()
      ..sort((a, b) {
        final qA = (a['queueOrderRank'] as num?)?.toInt() ??
            ((a['matchIndex'] as num?)?.toInt() ?? 1) * 10;
        final qB = (b['queueOrderRank'] as num?)?.toInt() ??
            ((b['matchIndex'] as num?)?.toInt() ?? 1) * 10;
        return qA.compareTo(qB);
      });

    if (pendingCandidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'No other pending matchups are waiting in this round queue to step up.',
          ),
          type: CrystalToastType.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final promotedMatch = pendingCandidates.first;
    final promotedId = promotedMatch['id'].toString();
    final promotedRank = (promotedMatch['queueOrderRank'] as num?)?.toInt() ??
        ((promotedMatch['matchIndex'] as num?)?.toInt() ?? 1) * 10;

    // Place the promoted match first on `tableName`, and queue the absent match right after it!
    final updatedMatches = allMatches.map((m) {
      final id = m['id'].toString();
      if (id == promotedId) {
        return <String, dynamic>{
          ...m,
          'assignedTable': tableName,
          'queueOrderRank': promotedRank - 5,
          'tableQueueStatus': 'ACTIVE_AT_TABLE',
          'deferredNote':
              'Stepped up onto $tableName (replacing absent Match #${absentMatch['matchIndex']})',
        };
      }
      if (id == absentMatchId) {
        final prevSkips = (m['absentSkippedCount'] as num?)?.toInt() ?? 0;
        return <String, dynamic>{
          ...m,
          'assignedTable': tableName,
          'queueOrderRank': promotedRank + 1,
          'tableQueueStatus': 'DEFERRED_PLAYS_NEXT',
          'absentSkippedCount': prevSkips + 1,
          'deferredNote':
              'Skipped for now (Athletes Absent) • Queued to play right after Match #${promotedMatch['matchIndex']} on $tableName',
        };
      }
      return m;
    }).toList();

    _matchupsState['lastFreedTable'] = tableName;
    _matchupsState['lastAutoAssignedSummary'] =
        'Absent Match #${absentMatch['matchIndex']} skipped for now → Promoted Match #${promotedMatch['matchIndex']} (${promotedMatch['athleteAName']} vs. ${promotedMatch['athleteBName']}) onto $tableName. Match #${absentMatch['matchIndex']} stays queued right after!';

    setState(() {
      _setMatchesForCategory(_selectedCategory, updatedMatches);
      _synchronizeDynamicFreeTableActiveSlots(_selectedCategory);
    });

    await widget.onCommitMatchupsAction(
      updatedMatchupsState: _matchupsState,
      updatedAthletes: _athletes,
      actionType: 'SKIP_ABSENT_MATCHUP_PLAY_NEXT',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'categoryLabel': _selectedCategory,
        'roundNumber': roundNumber,
        'tableName': tableName,
        'skippedMatchId': absentMatchId,
        'promotedMatchId': promotedId,
      },
      bannerMessage:
          'Saved / Done • $tableName: Match #${promotedMatch['matchIndex']} Stepped Up • Absent Match #${absentMatch['matchIndex']} Queued Right After',
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: Text(
          'Saved / Done: Match #${promotedMatch['matchIndex']} (${promotedMatch['athleteAName']} vs. ${promotedMatch['athleteBName']}) is now playing on $tableName. Absent Match #${absentMatch['matchIndex']} is queued right after them!',
        ),
        type: CrystalToastType.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleSmartRandomMatchupsForCurrentRound() async {
    HapticFeedback.heavyImpact();
    final allMatches = _getMatchesForCategory(_selectedCategory);
    final otherRounds = allMatches
        .where(
            (m) => ((m['roundNumber'] as num?)?.toInt() ?? 1) != _selectedRound)
        .toList();

    List<Map<String, dynamic>> eligible = _athletesInCategory(_selectedCategory);
    if (!_isSuperfights && _selectedRound > 1) {
      eligible = eligible
          .where((a) =>
              ((a['lossesCount'] as num?)?.toInt() ?? 0) <
              _maxLossesBeforeElimination)
          .toList();
    }

    if (eligible.length < 2) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Add at least 2 verified athletes to generate matchups.',
          ),
          type: CrystalToastType.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final generated = _generateSmartRandomMatchupsList(
      categoryLabel: _selectedCategory,
      roundNumber: _selectedRound,
      candidates: eligible,
    );

    if (generated.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Add at least 2 verified athletes to generate matchups.',
          ),
          type: CrystalToastType.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _setMatchesForCategory(_selectedCategory, [...otherRounds, ...generated]);
      _synchronizeDynamicFreeTableActiveSlots(_selectedCategory);
      _pairingFilter = 'MATCHED_UP';
    });

    await widget.onCommitMatchupsAction(
      updatedMatchupsState: _matchupsState,
      updatedAthletes: _athletes,
      actionType: 'CREATE_CATEGORY_MATCHUPS',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'categoryLabel': _selectedCategory,
        'roundNumber': _selectedRound,
        'matchCount': generated.length,
        'mode': 'SMART_RANDOM_ELO_PR_MAXLIFT',
      },
      bannerMessage:
          'Saved / Done • Smart Random Matchups Built for $_selectedCategory (Round $_selectedRound)',
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: Text(
          'Saved / Done: Created ${generated.length} smart matchups for $_selectedCategory by Elo, PRs & Max Lift.',
        ),
        type: CrystalToastType.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Operator Override: "Next Round Matchups (and Cancel Any Left Pending)"
  Future<void> _handleNextRoundAndCancelPendingOverride() async {
    final catAthletes = _athletesInCategory(_selectedCategory);
    if (catAthletes.length < 2) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Need at least 2 athletes in this division to generate matchups.',
          ),
          type: CrystalToastType.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    HapticFeedback.heavyImpact();
    final currentRound = _selectedRound;
    final nextRound = currentRound + 1;
    final allMatches = _getMatchesForCategory(_selectedCategory);

    int cancelledCount = 0;
    final updatedMatches = allMatches.map((m) {
      final r = (m['roundNumber'] as num?)?.toInt() ?? 1;
      final st = (m['status'] ?? 'PENDING').toString().toUpperCase();
      if (r == currentRound && st == 'PENDING') {
        cancelledCount++;
        return <String, dynamic>{
          ...m,
          'status': 'CANCELLED_PENDING',
          'tableQueueStatus': 'INACTIVE',
          'scoreLine': 'CANCELLED BY OPERATOR OVERRIDE',
        };
      }
      return m;
    }).toList();

    setState(() {
      _setMatchesForCategory(_selectedCategory, updatedMatches);
      _markRoundUnlockedByOverride(_selectedCategory, nextRound);
      _rebuildNextRoundFromSubmittedResults(_selectedCategory, currentRound);
      _selectedRound = nextRound;
      _synchronizeDynamicFreeTableActiveSlots(_selectedCategory);
      _completionFilter = 'ALL';
      _pairingFilter = 'MATCHED_UP';
    });

    await widget.onCommitMatchupsAction(
      updatedMatchupsState: _matchupsState,
      updatedAthletes: _athletes,
      actionType: 'ADVANCE_ROUND_OVERRIDE',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'categoryLabel': _selectedCategory,
        'fromRound': currentRound,
        'toRound': nextRound,
        'cancelledPendingCount': cancelledCount,
      },
      bannerMessage:
          'Saved / Done • Round $nextRound Unlocked & $cancelledCount Pending Cancelled',
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: Text(
          'Saved / Done: Round $nextRound is now active ($cancelledCount pending match(es) cancelled). Next round matchups are unlocked for submission.',
        ),
        type: CrystalToastType.info,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Submits a match result (Referee / Operator submission) with optimistic UI + offline sync.
  /// Also implements the DYNAMIC FREE-TABLE QUEUE rule:
  /// As soon as a match is finished and submitted, marks that table as Freed and automatically
  /// assigns the next queued matchup to that freed table!
  Future<void> _submitMatchWinner({
    required Map<String, dynamic> match,
    required String winnerId,
    String scoreLine = '3-1',
  }) async {
    final roundNumber = (match['roundNumber'] as num?)?.toInt() ?? 1;
    if (!_canSubmitResultsInRound(_selectedCategory, roundNumber)) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            'Round $roundNumber results are locked until Round ${roundNumber - 1} matches are Done, OR tap "Next Round Matchups & Cancel Any Left Pending" to unlock now.',
          ),
          type: CrystalToastType.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    HapticFeedback.heavyImpact();
    final matchId = match['id'].toString();
    final freedTable = (match['assignedTable'] ?? _tableNames.first).toString();
    final aId = match['athleteAId'].toString();
    final bId = match['athleteBId'].toString();
    final loserId = (winnerId == aId) ? bId : aId;

    final eloExcluded = isMatchEloExcluded(match, _athletes);
    final rawAElo = (match['athleteAElo'] as num?)?.toInt();
    final rawBElo = (match['athleteBElo'] as num?)?.toInt();
    final aElo = rawAElo ?? 1000;
    final bElo = rawBElo ?? 1000;
    final winnerElo = (winnerId == aId) ? aElo : bElo;
    final loserElo = (winnerId == aId) ? bElo : aElo;

    // Calculate Elo point transfer delta (standard K=32 Elo formula),
    // strictly zeroed when either competitor is a Walk-In Unrated athlete.
    final int eloDelta;
    if (eloExcluded) {
      eloDelta = 0;
    } else {
      final expectedWin =
          1.0 / (1.0 + math.pow(10.0, (loserElo - winnerElo) / 400.0));
      eloDelta = (32 * (1.0 - expectedWin)).round().clamp(8, 28);
    }

    // Update athlete Elo (verified bouts only) and Loss Counter
    _athletes = _athletes.map((a) {
      final id = a['id']?.toString() ?? '';
      if (id == winnerId) {
        if (eloExcluded || isWalkInUnratedAthlete(a)) {
          return a;
        }
        return <String, dynamic>{
          ...a,
          'eloRating': ((a['eloRating'] as num?)?.toInt() ?? 1000) + eloDelta,
        };
      }
      if (id == loserId) {
        final prevLosses = (a['lossesCount'] as num?)?.toInt() ?? 0;
        final nextLosses = _isSuperfights ? prevLosses : (prevLosses + 1);
        if (eloExcluded || isWalkInUnratedAthlete(a)) {
          return <String, dynamic>{
            ...a,
            'lossesCount': nextLosses,
          };
        }
        return <String, dynamic>{
          ...a,
          'eloRating': math.max(
              1000, ((a['eloRating'] as num?)?.toInt() ?? 1000) - eloDelta),
          'lossesCount': nextLosses,
        };
      }
      return a;
    }).toList();

    final updatedAthleteA =
        _athletes.where((x) => x['id']?.toString() == aId).firstOrNull;
    final updatedAthleteB =
        _athletes.where((x) => x['id']?.toString() == bId).firstOrNull;

    var allMatches = _getMatchesForCategory(_selectedCategory).map((m) {
      if (m['id']?.toString() != matchId) return m;
      return <String, dynamic>{
        ...m,
        'status': 'DONE',
        'tableQueueStatus': 'COMPLETED_TABLE_FREED',
        'winnerId': winnerId,
        'loserId': loserId,
        'eloTransferDelta': eloDelta,
        'excludeFromElo': eloExcluded,
        if (eloExcluded) 'eloExcludedReason': 'WALK_IN_UNRATED_OPPONENT',
        'scoreLine': scoreLine,
        'athleteAElo': (updatedAthleteA != null &&
                isWalkInUnratedAthlete(updatedAthleteA))
            ? null
            : ((updatedAthleteA?['eloRating'] as num?)?.toInt() ?? rawAElo),
        'athleteBElo': (updatedAthleteB != null &&
                isWalkInUnratedAthlete(updatedAthleteB))
            ? null
            : ((updatedAthleteB?['eloRating'] as num?)?.toInt() ?? rawBElo),
        'athleteALosses':
            (updatedAthleteA?['lossesCount'] as num?)?.toInt() ?? 0,
        'athleteBLosses':
            (updatedAthleteB?['lossesCount'] as num?)?.toInt() ?? 0,
      };
    }).toList();

    // DYNAMIC FREE-TABLE QUEUE RULE:
    // As soon as this match is finished, mark `freedTable` as Freed and automatically
    // assign the next queued pending matchup to `freedTable`!
    String? autoAssignedQueueNotice;
    if (_tableCount > 1) {
      final queuedPending = allMatches
          .where((m) =>
              ((m['roundNumber'] as num?)?.toInt() ?? 1) == roundNumber &&
              m['isBye'] != true &&
              (m['status'] ?? 'PENDING').toString().toUpperCase() == 'PENDING')
          .toList()
        ..sort((a, b) {
          // Prefer deferred/ready matches in queueOrderRank order
          final qA = (a['queueOrderRank'] as num?)?.toInt() ??
              ((a['matchIndex'] as num?)?.toInt() ?? 1) * 10;
          final qB = (b['queueOrderRank'] as num?)?.toInt() ??
              ((b['matchIndex'] as num?)?.toInt() ?? 1) * 10;
          return qA.compareTo(qB);
        });

      // Pick the first pending matchup that isn't already actively playing on another table,
      // or the next queued matchup waiting for a free table.
      final nextForFreedTable = queuedPending
              .where((m) =>
                  m['tableQueueStatus'] != 'ACTIVE_AT_TABLE' ||
                  m['assignedTable'] == freedTable)
              .firstOrNull ??
          queuedPending.firstOrNull;

      if (nextForFreedTable != null) {
        final nextId = nextForFreedTable['id'].toString();
        allMatches = allMatches.map((m) {
          if (m['id'].toString() != nextId) return m;
          return <String, dynamic>{
            ...m,
            'assignedTable': freedTable,
            'tableQueueStatus': 'ACTIVE_AT_TABLE',
            'deferredNote':
                'Auto-assigned to freed $freedTable after Match #${match['matchIndex']} finished',
          };
        }).toList();
        autoAssignedQueueNotice =
            '$freedTable Freed → Auto-Assigned Next Queued Match #${nextForFreedTable['matchIndex']} (${nextForFreedTable['athleteAName']} vs. ${nextForFreedTable['athleteBName']}) to $freedTable';
        _matchupsState['lastFreedTable'] = freedTable;
        _matchupsState['lastAutoAssignedSummary'] = autoAssignedQueueNotice;
      } else {
        _matchupsState['lastFreedTable'] = freedTable;
        _matchupsState['lastAutoAssignedSummary'] =
            '$freedTable Freed • All queued bouts in Round $roundNumber have been assigned.';
      }
    }

    setState(() {
      _setMatchesForCategory(_selectedCategory, allMatches);
      // Dynamically update next round matchups smoothly as submissions arrive!
      _rebuildNextRoundFromSubmittedResults(_selectedCategory, roundNumber);
      _synchronizeDynamicFreeTableActiveSlots(_selectedCategory);
    });

    final winnerName =
        (winnerId == aId) ? match['athleteAName'] : match['athleteBName'];

    await widget.onCommitMatchupsAction(
      updatedMatchupsState: _matchupsState,
      updatedAthletes: _athletes,
      actionType: 'SUBMIT_REFEREE_MATCH_RESULT',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'matchId': matchId,
        'categoryLabel': _selectedCategory,
        'roundNumber': roundNumber,
        'freedTable': freedTable,
        'autoAssignedQueueNotice': autoAssignedQueueNotice,
        'winnerId': winnerId,
        'loserId': loserId,
        'eloTransferDelta': eloDelta,
        'excludeFromElo': eloExcluded,
        'scoreLine': scoreLine,
      },
      bannerMessage: autoAssignedQueueNotice != null
          ? 'Saved / Sent / Done • $winnerName Won • $autoAssignedQueueNotice'
          : (eloExcluded
              ? 'Saved / Sent / Done • $winnerName Won (Walk-In • No ELO Change)'
              : 'Saved / Sent / Done • $winnerName Won (+$eloDelta ELO)'),
    );
  }

  // ===========================================================================
  // AUTOMATIC WINNERS / PODIUM SUMMARY (1ST, 2ND, 3RD PLACE & OVERALL WINNERS)
  // ===========================================================================

  /// Determines if the "Final" match of `categoryLabel` is marked `DONE`
  /// (or for Superfights, whether all bouts in `categoryLabel` are `DONE`).
  bool _isCategoryFinalCompleted(String categoryLabel) {
    final allMatches = _getMatchesForCategory(categoryLabel);
    if (allMatches.isEmpty) return false;

    if (_isSuperfights) {
      final nonBye = allMatches.where((m) => m['isBye'] != true).toList();
      return nonBye.isNotEmpty &&
          nonBye.every(
              (m) => (m['status'] ?? 'PENDING').toString().toUpperCase() == 'DONE');
    }

    final roundTabs = _buildDynamicRoundTabs(categoryLabel);
    final finalRoundNumber =
        (roundTabs.last['round'] as num?)?.toInt() ?? roundTabs.length;

    final finalRoundMatches = allMatches
        .where((m) =>
            ((m['roundNumber'] as num?)?.toInt() ?? 1) == finalRoundNumber &&
            m['isBye'] != true)
        .toList();

    if (finalRoundMatches.isNotEmpty &&
        finalRoundMatches.every(
            (m) => (m['status'] ?? 'PENDING').toString().toUpperCase() == 'DONE')) {
      return true;
    }

    // Also check if an explicit Final or Championship match was completed in the highest played round
    // leaving only 1 undefeated/surviving champion in the category.
    final nonByeDone = allMatches
        .where((m) =>
            m['isBye'] != true &&
            (m['status'] ?? 'PENDING').toString().toUpperCase() == 'DONE')
        .toList();
    if (nonByeDone.isEmpty) return false;

    final catAthletes = _athletesInCategory(categoryLabel);
    final surviving = catAthletes
        .where((a) =>
            ((a['lossesCount'] as num?)?.toInt() ?? 0) <
            _maxLossesBeforeElimination)
        .toList();
    return surviving.length == 1 && nonByeDone.length >= 2;
  }

  /// Computes the 1st, 2nd, and 3rd Place Podium for `categoryLabel`, connected
  /// directly to the Awards / Prizes structure configured in Card 1.
  List<Map<String, dynamic>> _computeCategoryPodium(String categoryLabel) {
    final allMatches = _getMatchesForCategory(categoryLabel);
    final catAthletes = _athletesInCategory(categoryLabel);
    if (catAthletes.isEmpty) return const [];

    Map<String, dynamic>? findAthlete(String? id) {
      if (id == null || id.isEmpty) return null;
      return catAthletes.where((a) => a['id']?.toString() == id).firstOrNull ??
          _athletes.where((a) => a['id']?.toString() == id).firstOrNull;
    }

    final doneMatches = allMatches
        .where((m) =>
            m['isBye'] != true &&
            (m['status'] ?? 'PENDING').toString().toUpperCase() == 'DONE')
        .toList()
      ..sort((a, b) {
        final rA = (a['roundNumber'] as num?)?.toInt() ?? 1;
        final rB = (b['roundNumber'] as num?)?.toInt() ?? 1;
        if (rB != rA) return rB.compareTo(rA);
        final iA = (a['matchIndex'] as num?)?.toInt() ?? 1;
        final iB = (b['matchIndex'] as num?)?.toInt() ?? 1;
        return iB.compareTo(iA);
      });

    Map<String, dynamic>? firstPlace;
    Map<String, dynamic>? secondPlace;
    Map<String, dynamic>? thirdPlace;

    if (!_isSuperfights && doneMatches.isNotEmpty) {
      final finalMatch = doneMatches.first;
      firstPlace = findAthlete(finalMatch['winnerId']?.toString());
      secondPlace = findAthlete(finalMatch['loserId']?.toString());
    }

    // Rank remaining athletes by fewest losses, then highest composite Elo + PR + Max Lift
    final rankedRest = List<Map<String, dynamic>>.from(catAthletes)
      ..sort((a, b) {
        final lA = (a['lossesCount'] as num?)?.toInt() ?? 0;
        final lB = (b['lossesCount'] as num?)?.toInt() ?? 0;
        if (lA != lB) return lA.compareTo(lB);
        return _compositeSmartScore(b).compareTo(_compositeSmartScore(a));
      });

    for (final candidate in rankedRest) {
      final cId = candidate['id']?.toString();
      if (firstPlace == null) {
        firstPlace = candidate;
      } else if (secondPlace == null && cId != firstPlace?['id']?.toString()) {
        secondPlace = candidate;
      } else if (thirdPlace == null &&
          cId != firstPlace?['id']?.toString() &&
          cId != secondPlace?['id']?.toString()) {
        thirdPlace = candidate;
        break;
      }
    }

    final podium = <Map<String, dynamic>>[];
    final rawTopN = ((_awardsConfig['topNCount'] as num?)?.toInt() ?? 3).clamp(3, 5);
    final placements = [
      if (firstPlace != null) (1, '1ST PLACE CHAMPION', firstPlace),
      if (secondPlace != null) (2, '2ND PLACE RUNNER-UP', secondPlace),
      if (thirdPlace != null) (3, '3RD PLACE PODIUM', thirdPlace),
    ];

    for (final entry in placements) {
      if (entry.$1 > rawTopN) continue;
      final ath = entry.$3;
      podium.add({
        'position': entry.$1,
        'title': entry.$2,
        'athleteId': ath['id']?.toString() ?? '',
        'athleteName': ath['athleteName']?.toString() ?? 'Athlete',
        'clubName': resolveAthleteClub(ath),
        'eloRating': resolveAthleteElo(ath),
        'prKg': resolveAthletePrKg(ath),
        'maxLiftKg': (ath['maxLiftKg'] as num?)?.toDouble(),
        'lossesCount': (ath['lossesCount'] as num?)?.toInt() ?? 0,
        'prizeDescription': _formatPrizeForPosition(entry.$1),
      });
    }

    return podium;
  }

  /// Fast helper to simulate/complete the Final match of the selected category so the
  /// operator can immediately verify or certify the Final & Podium Summary Card in 1 tap.
  Future<void> _handleCompleteFinalAndCertifyPodiumNow() async {
    HapticFeedback.heavyImpact();
    final roundTabs = _buildDynamicRoundTabs(_selectedCategory);
    final finalRound =
        (roundTabs.last['round'] as num?)?.toInt() ?? roundTabs.length;

    final catAthletes = List<Map<String, dynamic>>.from(
      _athletesInCategory(_selectedCategory),
    )..sort((a, b) =>
        _compositeSmartScore(b).compareTo(_compositeSmartScore(a)));

    if (catAthletes.length < 2) return;

    final finalistA = catAthletes[0];
    final finalistB = catAthletes[1];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final tableName = _tableNames.first;

    final allMatches = _getMatchesForCategory(_selectedCategory);
    final otherMatches = allMatches
        .where((m) => ((m['roundNumber'] as num?)?.toInt() ?? 1) != finalRound)
        .toList();

    final aUnrated = isWalkInUnratedAthlete(finalistA);
    final bUnrated = isWalkInUnratedAthlete(finalistB);
    final finalEloExcluded = aUnrated || bUnrated;
    final aElo = resolveAthleteElo(finalistA);
    final bElo = resolveAthleteElo(finalistB);
    final finalMatch = <String, dynamic>{
      'id': 'm_final_${_selectedCategory.hashCode.abs()}_r${finalRound}_$nowMs',
      'categoryLabel': _selectedCategory,
      'roundNumber': finalRound,
      'matchIndex': 1,
      'queueOrderRank': 10,
      'isBye': false,
      'excludeFromElo': finalEloExcluded,
      'isWalkInUnratedMatch': finalEloExcluded,
      'athleteAId': finalistA['id'].toString(),
      'athleteAAthleteId': _canonicalAthleteKey(finalistA),
      'athleteAName': finalistA['athleteName'].toString(),
      'athleteAIsWalkInUnrated': aUnrated,
      'athleteAElo':
          finalEloExcluded ? aElo : ((aElo ?? 1000) + 18),
      'athleteAPrKg': resolveAthletePrKg(finalistA),
      'athleteAMaxLiftKg':
          aUnrated ? null : (finalistA['maxLiftKg'] as num?)?.toDouble(),
      'athleteALosses': 0,
      'athleteBId': finalistB['id'].toString(),
      'athleteBAthleteId': _canonicalAthleteKey(finalistB),
      'athleteBName': finalistB['athleteName'].toString(),
      'athleteBIsWalkInUnrated': bUnrated,
      'athleteBElo':
          finalEloExcluded ? bElo : math.max(1000, ((bElo ?? 1000) - 18)),
      'athleteBPrKg': resolveAthletePrKg(finalistB),
      'athleteBMaxLiftKg':
          bUnrated ? null : (finalistB['maxLiftKg'] as num?)?.toDouble(),
      'athleteBLosses': _maxLossesBeforeElimination,
      'assignedTable': tableName,
      'tableQueueStatus': 'COMPLETED_TABLE_FREED',
      'status': 'DONE',
      'winnerId': finalistA['id'].toString(),
      'loserId': finalistB['id'].toString(),
      'eloTransferDelta': finalEloExcluded ? 0 : 18,
      'scoreLine': '3-1 • FINAL CHAMPIONSHIP',
    };

    setState(() {
      _setMatchesForCategory(_selectedCategory, [...otherMatches, finalMatch]);
      _markRoundUnlockedByOverride(_selectedCategory, finalRound);
      _selectedRound = finalRound;
      _completionFilter = 'ALL';
      _pairingFilter = 'MATCHED_UP';
    });

    final podium = _computeCategoryPodium(_selectedCategory);
    await widget.onCommitMatchupsAction(
      updatedMatchupsState: _matchupsState,
      updatedAthletes: _athletes,
      actionType: 'CERTIFY_CATEGORY_PODIUM',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'categoryLabel': _selectedCategory,
        'finalMatchId': finalMatch['id'],
        'podium': podium,
      },
      bannerMessage:
          'Saved / Done • $_selectedCategory Final Completed & Podium Summary Generated',
    );
  }

  /// Manual Pairing & BYE Creation Dialog
  Future<void> _openManualPairOrByeDialog({
    String? preselectedAthleteAId,
  }) async {
    final catAthletes = _athletesInCategory(_selectedCategory);
    if (catAthletes.isEmpty) return;

    String selectedA =
        preselectedAthleteAId ?? catAthletes.first['id'].toString();
    String selectedB = catAthletes.length > 1
        ? catAthletes
            .firstWhere((a) => a['id'].toString() != selectedA,
                orElse: () => catAthletes.first)['id']
            .toString()
        : 'BYE';
    String selectedTable = _tableNames.first;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final dTokens = ArmSphereThemeTokens.of(ctx);
          return AlertDialog(
            backgroundColor: dTokens.modalSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
              side: BorderSide(color: dTokens.primaryAccent),
            ),
            title: Text(
              'Manual Matchup / BYE Assignment ($_selectedCategory • R$_selectedRound)',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w900,
                fontSize: 14.5,
                color: dTokens.textPure,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    dropdownColor: dTokens.modalSurface,
                    borderRadius: BorderRadius.circular(12),
                    elevation: 8,
                    initialValue: selectedA,
                    isExpanded: true,
                    style: TextStyle(
                      color: dTokens.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                    items: [
                      for (final a in catAthletes)
                        DropdownMenuItem(
                          value: a['id'].toString(),
                          child: Text(
                            '${a['athleteName']} (${_formatAthleteStatLine(a)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedA = v);
                    },
                    decoration: const InputDecoration(
                      labelText: 'Left Corner Athlete *',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    dropdownColor: dTokens.modalSurface,
                    borderRadius: BorderRadius.circular(12),
                    elevation: 8,
                    initialValue: selectedB,
                    isExpanded: true,
                    style: TextStyle(
                      color: dTokens.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'BYE',
                        child: Text(
                          '★ BYE (Auto-Advance to Next Round)',
                          style: TextStyle(
                            color: dTokens.primaryAccent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      for (final b in catAthletes)
                        if (b['id'].toString() != selectedA)
                          DropdownMenuItem(
                            value: b['id'].toString(),
                            child: Text(
                              '${b['athleteName']} (${_formatAthleteStatLine(b)})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedB = v);
                    },
                    decoration: const InputDecoration(
                      labelText: 'Right Corner Opponent (or BYE) *',
                    ),
                  ),
                  if (_tableCount > 1) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      dropdownColor: dTokens.modalSurface,
                      borderRadius: BorderRadius.circular(12),
                      elevation: 8,
                      initialValue: selectedTable,
                      isExpanded: true,
                      style: TextStyle(
                        color: dTokens.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                      items: [
                        for (final t in _tableNames)
                          DropdownMenuItem(value: t, child: Text(t)),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => selectedTable = v);
                      },
                      decoration: const InputDecoration(
                        labelText: 'Assigned Table',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(
                  'CANCEL',
                  style: TextStyle(color: dTokens.textSecondary),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: dTokens.primaryAccent,
                  foregroundColor: dTokens.isLight ? Colors.white : Colors.black,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text(
                  'SAVE MATCHUP',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;
    HapticFeedback.mediumImpact();

    final athA =
        catAthletes.firstWhere((a) => a['id'].toString() == selectedA);
    final isBye = selectedB == 'BYE' || selectedB == selectedA;
    final athB = isBye
        ? null
        : catAthletes.firstWhere((a) => a['id'].toString() == selectedB);

    final allMatches = _getMatchesForCategory(_selectedCategory);
    final roundMatches = allMatches
        .where(
            (m) => ((m['roundNumber'] as num?)?.toInt() ?? 1) == _selectedRound)
        .toList();
    final nextIdx = roundMatches.length + 1;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    final aUnrated = isWalkInUnratedAthlete(athA);
    final bUnrated = !isBye && isWalkInUnratedAthlete(athB!);
    final eloExcluded = isBye || aUnrated || bUnrated;
    final newMatch = <String, dynamic>{
      'id':
          'm_manual_${_selectedCategory.hashCode.abs()}_r${_selectedRound}_$nowMs',
      'categoryLabel': _selectedCategory,
      'roundNumber': _selectedRound,
      'matchIndex': nextIdx,
      'queueOrderRank': nextIdx * 10,
      'isBye': isBye,
      'excludeFromElo': eloExcluded,
      'isWalkInUnratedMatch': aUnrated || bUnrated,
      'athleteAId': athA['id'].toString(),
      'athleteAAthleteId': _canonicalAthleteKey(athA),
      'athleteAName': athA['athleteName'].toString(),
      'athleteAIsWalkInUnrated': aUnrated,
      'athleteAElo': resolveAthleteElo(athA),
      'athleteAPrKg': resolveAthletePrKg(athA),
      'athleteAMaxLiftKg':
          aUnrated ? null : (athA['maxLiftKg'] as num?)?.toDouble(),
      'athleteALosses': (athA['lossesCount'] as num?)?.toInt() ?? 0,
      'athleteBId': isBye ? 'BYE' : athB!['id'].toString(),
      if (!isBye) 'athleteBAthleteId': _canonicalAthleteKey(athB!),
      'athleteBName': isBye
          ? 'BYE (Auto-Advance to Next Round)'
          : athB!['athleteName'].toString(),
      'athleteBIsWalkInUnrated': bUnrated,
      'athleteBElo': isBye ? null : resolveAthleteElo(athB!),
      'athleteBPrKg': isBye ? null : resolveAthletePrKg(athB!),
      'athleteBMaxLiftKg':
          (isBye || bUnrated) ? null : (athB!['maxLiftKg'] as num?)?.toDouble(),
      'athleteBLosses':
          isBye ? 0 : ((athB!['lossesCount'] as num?)?.toInt() ?? 0),
      'assignedTable': selectedTable,
      'tableQueueStatus':
          isBye ? 'COMPLETED_TABLE_FREED' : 'QUEUED_FOR_FREE_TABLE',
      'status': isBye ? 'DONE' : 'PENDING',
      'winnerId': isBye ? athA['id'].toString() : null,
      'loserId': null,
      'eloTransferDelta': eloExcluded ? 0 : null,
      'scoreLine': isBye ? 'BYE • AUTO-ADVANCE' : null,
    };

    setState(() {
      _setMatchesForCategory(_selectedCategory, [...allMatches, newMatch]);
      if (isBye) {
        _rebuildNextRoundFromSubmittedResults(_selectedCategory, _selectedRound);
      }
      _synchronizeDynamicFreeTableActiveSlots(_selectedCategory);
      _pairingFilter = 'MATCHED_UP';
    });

    await widget.onCommitMatchupsAction(
      updatedMatchupsState: _matchupsState,
      updatedAthletes: _athletes,
      actionType: 'UPDATE_MATCHUP_PAIRING',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'categoryLabel': _selectedCategory,
        'roundNumber': _selectedRound,
        'match': newMatch,
      },
      bannerMessage: isBye
          ? 'Saved / Done • ${athA['athleteName']} assigned BYE (Auto-Advance)'
          : 'Saved / Done • Paired ${athA['athleteName']} vs. ${athB!['athleteName']}',
    );
  }

  /// Edit / Swap / Change Any Existing Matchup Dialog
  Future<void> _openEditOrSwapMatchupDialog(Map<String, dynamic> match) async {
    final catAthletes = _athletesInCategory(_selectedCategory);
    if (catAthletes.isEmpty) return;

    String selectedA = match['athleteAId']?.toString() ??
        catAthletes.first['id'].toString();
    if (!catAthletes.any((a) => a['id'].toString() == selectedA)) {
      selectedA = catAthletes.first['id'].toString();
    }
    String selectedB = (match['isBye'] == true)
        ? 'BYE'
        : (match['athleteBId']?.toString() ?? 'BYE');
    if (selectedB != 'BYE' &&
        !catAthletes.any((a) => a['id'].toString() == selectedB)) {
      selectedB = 'BYE';
    }
    String selectedTable =
        match['assignedTable']?.toString() ?? _tableNames.first;
    if (!_tableNames.contains(selectedTable)) {
      selectedTable = _tableNames.first;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final dTokens = ArmSphereThemeTokens.of(ctx);
          return AlertDialog(
            backgroundColor: dTokens.modalSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
              side: BorderSide(color: dTokens.primaryAccent),
            ),
            title: Text(
              'Edit / Swap Matchup #${match['matchIndex']} (Round ${match['roundNumber']})',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w900,
                fontSize: 14.5,
                color: dTokens.textPure,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    dropdownColor: dTokens.modalSurface,
                    borderRadius: BorderRadius.circular(12),
                    elevation: 8,
                    initialValue: selectedA,
                    isExpanded: true,
                    style: TextStyle(
                      color: dTokens.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                    items: [
                      for (final a in catAthletes)
                        DropdownMenuItem(
                          value: a['id'].toString(),
                          child: Text(
                            '${a['athleteName']} (${_formatAthleteStatLine(a)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedA = v);
                    },
                    decoration: const InputDecoration(
                      labelText: 'Left Corner Athlete',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    dropdownColor: dTokens.modalSurface,
                    borderRadius: BorderRadius.circular(12),
                    elevation: 8,
                    initialValue: selectedB,
                    isExpanded: true,
                    style: TextStyle(
                      color: dTokens.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'BYE',
                        child: Text(
                          '★ BYE (Auto-Advance to Next Round)',
                          style: TextStyle(
                            color: dTokens.primaryAccent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      for (final b in catAthletes)
                        DropdownMenuItem(
                          value: b['id'].toString(),
                          child: Text(
                            '${b['athleteName']} (${_formatAthleteStatLine(b)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedB = v);
                    },
                    decoration: const InputDecoration(
                      labelText: 'Right Corner Opponent (or BYE)',
                    ),
                  ),
                  if (_tableCount > 1) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      dropdownColor: dTokens.modalSurface,
                      borderRadius: BorderRadius.circular(12),
                      elevation: 8,
                      initialValue: selectedTable,
                      isExpanded: true,
                      style: TextStyle(
                        color: dTokens.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                      items: [
                        for (final t in _tableNames)
                          DropdownMenuItem(value: t, child: Text(t)),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => selectedTable = v);
                      },
                      decoration: const InputDecoration(
                        labelText: 'Assigned Table',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(
                  'CANCEL',
                  style: TextStyle(color: dTokens.textSecondary),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: dTokens.primaryAccent,
                  foregroundColor: dTokens.isLight ? Colors.white : Colors.black,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text(
                  'UPDATE MATCHUP',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;
    HapticFeedback.mediumImpact();

    final athA =
        catAthletes.firstWhere((a) => a['id'].toString() == selectedA);
    final isBye = selectedB == 'BYE' || selectedB == selectedA;
    final athB = isBye
        ? null
        : catAthletes.firstWhere((a) => a['id'].toString() == selectedB);

    final aUnrated = isWalkInUnratedAthlete(athA);
    final bUnrated = !isBye && isWalkInUnratedAthlete(athB!);
    final eloExcluded = isBye || aUnrated || bUnrated;
    final matchId = match['id'].toString();
    final updatedMatches = _getMatchesForCategory(_selectedCategory).map((m) {
      if (m['id'].toString() != matchId) return m;
      return <String, dynamic>{
        ...m,
        'isBye': isBye,
        'excludeFromElo': eloExcluded,
        'isWalkInUnratedMatch': aUnrated || bUnrated,
        'athleteAId': athA['id'].toString(),
        'athleteAAthleteId': _canonicalAthleteKey(athA),
        'athleteAName': athA['athleteName'].toString(),
        'athleteAIsWalkInUnrated': aUnrated,
        'athleteAElo': resolveAthleteElo(athA),
        'athleteAPrKg': resolveAthletePrKg(athA),
        'athleteAMaxLiftKg':
            aUnrated ? null : (athA['maxLiftKg'] as num?)?.toDouble(),
        'athleteALosses': (athA['lossesCount'] as num?)?.toInt() ?? 0,
        'athleteBId': isBye ? 'BYE' : athB!['id'].toString(),
        if (!isBye) 'athleteBAthleteId': _canonicalAthleteKey(athB!),
        'athleteBName': isBye
            ? 'BYE (Auto-Advance to Next Round)'
            : athB!['athleteName'].toString(),
        'athleteBIsWalkInUnrated': bUnrated,
        'athleteBElo': isBye ? null : resolveAthleteElo(athB!),
        'athleteBPrKg': isBye ? null : resolveAthletePrKg(athB!),
        'athleteBMaxLiftKg':
            (isBye || bUnrated) ? null : (athB!['maxLiftKg'] as num?)?.toDouble(),
        'athleteBLosses':
            isBye ? 0 : ((athB!['lossesCount'] as num?)?.toInt() ?? 0),
        'assignedTable': selectedTable,
        'status': isBye ? 'DONE' : 'PENDING',
        'winnerId': isBye ? athA['id'].toString() : null,
        'loserId': null,
        'eloTransferDelta': eloExcluded ? 0 : null,
        'scoreLine': isBye ? 'BYE • AUTO-ADVANCE' : null,
      };
    }).toList();

    setState(() {
      _setMatchesForCategory(_selectedCategory, updatedMatches);
      _rebuildNextRoundFromSubmittedResults(
        _selectedCategory,
        (match['roundNumber'] as num?)?.toInt() ?? 1,
      );
      _synchronizeDynamicFreeTableActiveSlots(_selectedCategory);
    });

    await widget.onCommitMatchupsAction(
      updatedMatchupsState: _matchupsState,
      updatedAthletes: _athletes,
      actionType: 'UPDATE_MATCHUP_PAIRING',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'categoryLabel': _selectedCategory,
        'matchId': matchId,
      },
      bannerMessage: 'Saved / Done • Matchup Updated Locally & Queued for Sync',
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final Duration chipAnimDuration =
        disableAnimations ? Duration.zero : const Duration(milliseconds: 150);

    final categories = _availableCategoryLabels();
    if (!categories.contains(_selectedCategory)) {
      _selectedCategory = categories.first;
    }

    final roundTabs = _buildDynamicRoundTabs(_selectedCategory);
    if (_isSuperfights) {
      _selectedRound = 1;
    } else if (!roundTabs.any((t) => t['round'] == _selectedRound)) {
      _selectedRound = 1;
    }

    final allCategoryMatches = _getMatchesForCategory(_selectedCategory);
    final roundMatches = allCategoryMatches
        .where((m) =>
            _isSuperfights ||
            ((m['roundNumber'] as num?)?.toInt() ?? 1) == _selectedRound)
        .toList()
      ..sort((a, b) {
        final qA = (a['queueOrderRank'] as num?)?.toInt() ??
            ((a['matchIndex'] as num?)?.toInt() ?? 1) * 10;
        final qB = (b['queueOrderRank'] as num?)?.toInt() ??
            ((b['matchIndex'] as num?)?.toInt() ?? 1) * 10;
        return qA.compareTo(qB);
      });

    final tableFilteredMatches = roundMatches.where((m) {
      if (_tableCount <= 1 || _selectedTableFilter == 'ALL') return true;
      return (m['assignedTable'] ?? 'Table 1').toString() ==
          _selectedTableFilter;
    }).toList();

    final completionFilteredMatches = tableFilteredMatches.where((m) {
      final st = (m['status'] ?? 'PENDING').toString().toUpperCase();
      if (_completionFilter == 'PENDING') return st == 'PENDING';
      if (_completionFilter == 'DONE') return st == 'DONE';
      return true;
    }).toList();

    // Determine "Non-Matched Up" athletes in this category and round
    final pairedAthleteIdsInRound = <String>{};
    for (final m in roundMatches) {
      final a = m['athleteAId']?.toString() ?? '';
      final b = m['athleteBId']?.toString() ?? '';
      if (a.isNotEmpty) pairedAthleteIdsInRound.add(a);
      if (b.isNotEmpty && b != 'BYE') pairedAthleteIdsInRound.add(b);
    }

    final catAthletes = _athletesInCategory(_selectedCategory);
    final nonMatchedAthletes = catAthletes
        .where((a) => !pairedAthleteIdsInRound.contains(a['id']?.toString()))
        .toList();

    final pendingInRoundCount = roundMatches
        .where((m) =>
            (m['status'] ?? 'PENDING').toString().toUpperCase() == 'PENDING')
        .length;
    final doneInRoundCount = roundMatches
        .where(
            (m) => (m['status'] ?? 'PENDING').toString().toUpperCase() == 'DONE')
        .length;
    final isCurrentRoundSubmissionAllowed =
        _canSubmitResultsInRound(_selectedCategory, _selectedRound);

    final isFinalDoneForSelectedCategory =
        _isCategoryFinalCompleted(_selectedCategory);
    final selectedCategoryPodium = isFinalDoneForSelectedCategory
        ? _computeCategoryPodium(_selectedCategory)
        : const <Map<String, dynamic>>[];

    final formatDisplayLabel = _isSuperfights
        ? 'Superfights'
        : _eliminationSubFormat
            .split('_')
            .where((part) => part.isNotEmpty)
            .map((part) =>
                '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}')
            .join(' ');
    final pullerCountLabel =
        catAthletes.length == 1 ? '1 Puller' : '${catAthletes.length} Pullers';
    final canAdvanceRound = !_isSuperfights &&
        catAthletes.length >= 2 &&
        _selectedRound < roundTabs.length &&
        roundMatches.isNotEmpty &&
        doneInRoundCount > 0;

    String compactDiv(String raw) {
      final w = raw.split('•').first.trim().replaceAll(' ', '');
      final up = raw.toUpperCase();
      if (up.contains('RIGHT')) return '$w R';
      if (up.contains('LEFT')) return '$w L';
      return raw;
    }

    Widget buildHighContrastPill({
      Key? key,
      required String label,
      required bool selected,
      required VoidCallback onTap,
      Color? activeBorderColor,
      Color? activeTextColor,
    }) {
      final effBorder = activeBorderColor ?? tokens.primaryAccent;
      final effText = activeTextColor ?? tokens.textPure;
      return InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: chipAnimDuration,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? effBorder.withValues(alpha: tokens.isLight ? 0.14 : 0.2)
                : tokens.cardSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? effBorder : tokens.cardBorder,
              width: selected ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(
                  Icons.check_rounded,
                  size: 13,
                  color: effText,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: selected ? effText : tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppTheme.space16,
          10,
          AppTheme.space16,
          48,
        ),
        children: [
          // =====================================================================
          // ZONE 1 — DIVISION SELECTOR STRIP (TOP, GENEROUS END PADDING)
          // =====================================================================
          CrystalHorizontalChipStrip(
            key: const ValueKey('card3_weight_category_filter_bar'),
            padding: const EdgeInsets.only(left: 2, right: 20),
            spacing: 8,
            children: [
              for (final cat in categories)
                InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _selectedCategory = cat;
                      _selectedRound = 1;
                      _synchronizeDynamicFreeTableActiveSlots(cat);
                    });
                  },
                  child: AnimatedContainer(
                    duration: chipAnimDuration,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8.5,
                    ),
                    decoration: BoxDecoration(
                      color: _selectedCategory == cat
                          ? tokens.primaryAccent
                              .withValues(alpha: tokens.isLight ? 0.14 : 0.18)
                          : tokens.cardSurface,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: _selectedCategory == cat
                            ? tokens.primaryAccent
                            : tokens.cardBorder,
                        width: _selectedCategory == cat ? 1.35 : 1.0,
                      ),
                    ),
                    child: Text(
                      '${_isCategoryFinalCompleted(cat) ? "🏆 " : ""}${compactDiv(cat)} (${_athletesInCategory(cat).length})',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                        color: _selectedCategory == cat
                            ? tokens.primaryAccent
                            : tokens.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // =====================================================================
          // ZONE 2 — COMPACT DIVISION COMMAND CARD
          // =====================================================================
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: tokens.primaryAccent.withValues(alpha: 0.45),
                width: 1.15,
              ),
              boxShadow: tokens.cardElevationShadows,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Row: Format & Singular/Plural Puller Count + Compact Gold Podium Pill
                Row(
                  children: [
                    Expanded(
                      child: HoldToInspectText(
                        title: 'Division Command Summary',
                        fullText:
                            '$formatDisplayLabel • $pullerCountLabel • $doneInRoundCount Done / $pendingInRoundCount Pending',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$formatDisplayLabel • $pullerCountLabel',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                                color: tokens.textPrimary,
                              ),
                            ),
                            if (roundMatches.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                '$doneInRoundCount Done • $pendingInRoundCount Pending',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.semanticEmerald,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (!isFinalDoneForSelectedCategory) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        key: const ValueKey('card3_complete_final_podium_button'),
                        borderRadius: BorderRadius.circular(9),
                        onTap: _handleCompleteFinalAndCertifyPodiumNow,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6.5,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.primaryAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.65),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.emoji_events_rounded,
                                size: 13,
                                color: tokens.primaryAccent,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Podium',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  color: tokens.primaryAccent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),

                if (catAthletes.length < 2) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8.5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.semanticAmber.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: tokens.semanticAmber.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: tokens.semanticAmber,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Need at least 2 athletes in this division to generate matchups',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 12),

                // Primary Actions Row: Equal-width Smart Pair & + Manual Bout
                Row(
                  children: [
                    Expanded(
                      child: HoldToInspectText(
                        title: 'Smart Pair',
                        fullText: catAthletes.length < 2
                            ? 'Need at least 2 athletes in this division to generate matchups.'
                            : 'Automatically pair athletes in $_selectedCategory by ELO and PR.',
                        child: Opacity(
                          opacity: catAthletes.length < 2 ? 0.42 : 1.0,
                          child: GestureDetector(
                            key: const ValueKey(
                                'card3_smart_random_matchups_button'),
                            onTap: catAthletes.length < 2
                                ? null
                                : _handleSmartRandomMatchupsForCurrentRound,
                            child: Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    tokens.combatCrimson.withValues(
                                        alpha: tokens.isLight ? 0.14 : 0.24),
                                    tokens.denseCardSurface,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: catAthletes.length < 2
                                      ? tokens.cardBorder
                                      : tokens.combatCrimson,
                                  width: 1.25,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.bolt_rounded,
                                    size: 17,
                                    color: tokens.primaryAccent,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      'Smart Pair',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w900,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: HoldToInspectText(
                        title: 'Manual Bout',
                        fullText: catAthletes.length < 2
                            ? 'Need at least 2 athletes in this division to create a bout.'
                            : 'Manually pair two athletes or assign a BYE advancement.',
                        child: Opacity(
                          opacity: catAthletes.length < 2 ? 0.42 : 1.0,
                          child: GestureDetector(
                            key: const ValueKey('card3_manual_pair_button'),
                            onTap: catAthletes.length < 2
                                ? null
                                : () => _openManualPairOrByeDialog(),
                            child: Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    tokens.primaryAccent.withValues(
                                        alpha: tokens.isLight ? 0.14 : 0.22),
                                    tokens.denseCardSurface,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: catAthletes.length < 2
                                      ? tokens.cardBorder
                                      : tokens.primaryAccent,
                                  width: 1.2,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.add_rounded,
                                    size: 17,
                                    color: tokens.primaryAccent,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Manual Bout',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w900,
                                        color: tokens.primaryAccent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // BYE Rule Segmented Control (Strictly Constrained, Zero Overflow)
                if (catAthletes.length >= 3 && catAthletes.length % 2 == 1) ...[
                  const SizedBox(height: 11),
                  Row(
                    children: [
                      Icon(
                        Icons.fast_forward_rounded,
                        size: 14,
                        color: tokens.primaryAccent,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'BYE Rule',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: tokens.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: tokens.recessedSurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: tokens.cardBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _byeAssignmentPolicy =
                                        'HIGHEST_ELO_PR');
                                  },
                                  child: AnimatedContainer(
                                    duration: chipAnimDuration,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _byeAssignmentPolicy ==
                                              'HIGHEST_ELO_PR'
                                          ? tokens.primaryAccent.withValues(
                                              alpha: tokens.isLight
                                                  ? 0.16
                                                  : 0.22)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: _byeAssignmentPolicy ==
                                                'HIGHEST_ELO_PR'
                                            ? tokens.primaryAccent
                                            : Colors.transparent,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        if (_byeAssignmentPolicy ==
                                            'HIGHEST_ELO_PR') ...[
                                          Icon(
                                            Icons.check_rounded,
                                            size: 13,
                                            color: tokens.primaryAccent,
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Flexible(
                                          child: Text(
                                            'Top ELO',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: _byeAssignmentPolicy ==
                                                      'HIGHEST_ELO_PR'
                                                  ? tokens.textPure
                                                  : tokens.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() =>
                                        _byeAssignmentPolicy = 'RANDOM');
                                  },
                                  child: AnimatedContainer(
                                    duration: chipAnimDuration,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _byeAssignmentPolicy == 'RANDOM'
                                          ? tokens.primaryAccent.withValues(
                                              alpha: tokens.isLight
                                                  ? 0.16
                                                  : 0.22)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: _byeAssignmentPolicy == 'RANDOM'
                                            ? tokens.primaryAccent
                                            : Colors.transparent,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        if (_byeAssignmentPolicy ==
                                            'RANDOM') ...[
                                          Icon(
                                            Icons.check_rounded,
                                            size: 13,
                                            color: tokens.primaryAccent,
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Flexible(
                                          child: Text(
                                            'Random',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: _byeAssignmentPolicy ==
                                                      'RANDOM'
                                                  ? tokens.textPure
                                                  : tokens.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                // Advance Round CTA — ONLY shown when current round has completed valid matchups
                if (canAdvanceRound) ...[
                  const SizedBox(height: 11),
                  GestureDetector(
                    key: const ValueKey(
                        'card3_next_round_cancel_pending_override_button'),
                    onTap: _handleNextRoundAndCancelPendingOverride,
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            tokens.jadeBadgeSurface,
                            tokens.denseCardSurface,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: tokens.semanticEmerald,
                          width: 1.2,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          pendingInRoundCount > 0
                              ? 'Advance to Round ${_selectedRound + 1} (Override $pendingInRoundCount Pending) →'
                              : 'Advance to Round ${_selectedRound + 1} →',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: tokens.semanticEmerald,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // =====================================================================
          // AUTOMATIC 1ST, 2ND & 3RD PLACE CATEGORY PODIUM BANNER
          // =====================================================================
          if (isFinalDoneForSelectedCategory &&
              selectedCategoryPodium.isNotEmpty) ...[
            _buildCategoryPodiumSummaryCard(
              categoryLabel: _selectedCategory,
              podium: selectedCategoryPodium,
            ),
            const SizedBox(height: 12),
            if ((_awardsConfig['winnerStructure'] ?? '')
                    .toString()
                    .toUpperCase() ==
                'OVERALL_WINNERS') ...[
              _buildOverallTournamentWinnersCard(categories),
              const SizedBox(height: 12),
            ],
          ],

          // =====================================================================
          // CLEAN, NON-CLIPPING ROUND & STATUS FILTER STRIPS
          // =====================================================================
          if (!_isSuperfights) ...[
            CrystalHorizontalChipStrip(
              key: const ValueKey('card3_elimination_round_filter_bar'),
              padding: const EdgeInsets.only(left: 2, right: 20),
              spacing: 0,
              children: [
                for (int i = 0; i < roundTabs.length; i++) ...[
                  if (i > 0)
                    Container(
                      width: 14,
                      height: 2,
                      color: tokens.primaryAccent.withValues(alpha: 0.4),
                    ),
                  Builder(
                    builder: (_) {
                      final rt = roundTabs[i];
                      final rNum = rt['round'] as int;
                      final isSel = _selectedRound == rNum;
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _selectedRound = rNum;
                            _synchronizeDynamicFreeTableActiveSlots(
                                _selectedCategory);
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7.5,
                          ),
                          decoration: BoxDecoration(
                            color: isSel
                                ? tokens.primaryAccent.withValues(alpha: 0.14)
                                : tokens.cardSurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSel
                                  ? tokens.primaryAccent
                                  : tokens.cardBorder,
                              width: isSel ? 1.3 : 1.0,
                            ),
                          ),
                          child: Text(
                            rt['label'].toString(),
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w900,
                              fontSize: 11.5,
                              color: isSel
                                  ? tokens.primaryAccent
                                  : tokens.textSecondary,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
          ],

          // Status Filter Strip (Generous end padding so "Pending" / "Completed" never clip!)
          CrystalHorizontalChipStrip(
            padding: const EdgeInsets.only(left: 2, right: 20),
            spacing: 7,
            children: [
              buildHighContrastPill(
                key: const ValueKey('card3_completion_filter_ALL'),
                label: 'All (${roundMatches.length})',
                selected:
                    _pairingFilter == 'MATCHED_UP' && _completionFilter == 'ALL',
                activeBorderColor: tokens.primaryAccent,
                activeTextColor: tokens.textPure,
                onTap: () => setState(() {
                  _pairingFilter = 'MATCHED_UP';
                  _completionFilter = 'ALL';
                }),
              ),
              buildHighContrastPill(
                key: const ValueKey('card3_filter_non_matched_up'),
                label: 'Unmatched (${nonMatchedAthletes.length})',
                selected: _pairingFilter == 'NON_MATCHED_UP',
                activeBorderColor: tokens.semanticAmber,
                activeTextColor: tokens.semanticAmber,
                onTap: () => setState(() => _pairingFilter = 'NON_MATCHED_UP'),
              ),
              buildHighContrastPill(
                key: const ValueKey('card3_completion_filter_PENDING'),
                label: 'Pending ($pendingInRoundCount)',
                selected: _pairingFilter == 'MATCHED_UP' &&
                    _completionFilter == 'PENDING',
                activeBorderColor: tokens.primaryAccent,
                activeTextColor: tokens.primaryAccent,
                onTap: () => setState(() {
                  _pairingFilter = 'MATCHED_UP';
                  _completionFilter = 'PENDING';
                }),
              ),
              buildHighContrastPill(
                key: const ValueKey('card3_completion_filter_DONE'),
                label: 'Completed ($doneInRoundCount)',
                selected: _pairingFilter == 'MATCHED_UP' &&
                    _completionFilter == 'DONE',
                activeBorderColor: tokens.semanticEmerald,
                activeTextColor: tokens.semanticEmerald,
                onTap: () => setState(() {
                  _pairingFilter = 'MATCHED_UP';
                  _completionFilter = 'DONE';
                }),
              ),
            ],
          ),

          // Multi-Table Filter Strip (Shown ONLY when Tables > 1)
          if (_tableCount > 1) ...[
            const SizedBox(height: 8),
            CrystalHorizontalChipStrip(
              key: const ValueKey('card3_table_filter_bar'),
              padding: const EdgeInsets.only(left: 2, right: 20),
              spacing: 7,
              children: [
                buildHighContrastPill(
                  label: 'All Tables',
                  selected: _selectedTableFilter == 'ALL',
                  onTap: () => setState(() => _selectedTableFilter = 'ALL'),
                ),
                for (final tName in _tableNames)
                  buildHighContrastPill(
                    label: tName,
                    selected: _selectedTableFilter == tName,
                    onTap: () => setState(() => _selectedTableFilter = tName),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _buildDynamicFreeTableQueuePanel(roundMatches),
          ],
          const SizedBox(height: 12),

          // Unlock Override Pill if viewing a locked future round
          if (!_isSuperfights && !isCurrentRoundSubmissionAllowed) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: tokens.semanticAmber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: tokens.semanticAmber),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.lock_clock_rounded,
                    size: 16,
                    color: tokens.semanticAmber,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Round $_selectedRound awaiting Round ${_selectedRound - 1} completion',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: tokens.semanticAmber,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      setState(() {
                        _markRoundUnlockedByOverride(
                            _selectedCategory, _selectedRound);
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: tokens.primaryAccent),
                      ),
                      child: Text(
                        'UNLOCK NOW',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: tokens.primaryAccent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // =====================================================================
          // 3. BOUT PLATES OR UNMATCHED ATHLETE LIST
          // =====================================================================
          if (_pairingFilter == 'NON_MATCHED_UP')
            _buildNonMatchedUpAthletesList(nonMatchedAthletes)
          else if (completionFilteredMatches.isEmpty)
            Builder(
              builder: (context) {
                final eligibleCount =
                    _athletesInCategory(_selectedCategory).length;
                final canSmartPair = eligibleCount >= 2;
                return Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: tokens.cardSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: canSmartPair
                          ? tokens.cardBorder
                          : tokens.primaryAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              canSmartPair
                                  ? 'No bouts in this filter view.'
                                  : 'Add at least 2 verified athletes to generate matchups.',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: canSmartPair
                                    ? FontWeight.w500
                                    : FontWeight.w600,
                                color: canSmartPair
                                    ? tokens.textSecondary
                                    : tokens.semanticAmber,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: canSmartPair
                            ? _handleSmartRandomMatchupsForCurrentRound
                            : null,
                        icon: const Icon(Icons.bolt_rounded, size: 16),
                        label: const Text('SMART PAIR'),
                      ),
                    ],
                  ),
                );
              },
            )
          else
            for (final match in completionFilteredMatches) ...[
              _buildMatchupCard(
                match: match,
                isSubmissionAllowed: isCurrentRoundSubmissionAllowed,
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }

  /// COMPACT MULTI-TABLE LIVE DECK & FREE-TABLE QUEUE STRIP (When Tables > 1)
  Widget _buildDynamicFreeTableQueuePanel(
    List<Map<String, dynamic>> roundMatches,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final pendingMatches = roundMatches
        .where((m) =>
            m['isBye'] != true &&
            (m['status'] ?? 'PENDING').toString().toUpperCase() == 'PENDING')
        .toList();

    final lastSummary = _matchupsState['lastAutoAssignedSummary']?.toString();

    return Container(
      key: const ValueKey('card3_dynamic_free_table_queue_panel'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.combatSteelBlue.withValues(alpha: 0.45),
        ),
        boxShadow: tokens.cardElevationShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.table_restaurant_rounded,
                size: 15,
                color: tokens.combatSteelBlue,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'LIVE MULTI-TABLE QUEUE ($_tableCount TABLES)',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: tokens.combatSteelBlue,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              StatusChip(
                label: _isDynamicFreeTableMode
                    ? 'FREE-TABLE AUTO QUEUE'
                    : _tableAssignmentMode.replaceAll('_', ' '),
                type: StatusType.info,
              ),
            ],
          ),
          if (lastSummary != null && lastSummary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              lastSummary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontMono,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: tokens.semanticEmerald,
              ),
            ),
          ],
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tName in _tableNames)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _buildSingleTableQueueStatusCard(
                      tableName: tName,
                      pendingMatches: pendingMatches,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSingleTableQueueStatusCard({
    required String tableName,
    required List<Map<String, dynamic>> pendingMatches,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final tablePending = pendingMatches
        .where((m) => (m['assignedTable'] ?? 'Table 1').toString() == tableName)
        .toList();

    final activeMatch = tablePending.firstOrNull;

    return Container(
      width: 235,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.recessedSurface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: activeMatch != null
              ? tokens.combatSteelBlue.withValues(alpha: 0.55)
              : tokens.semanticEmerald.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                tableName.toUpperCase(),
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: tokens.primaryAccent,
                ),
              ),
              Text(
                activeMatch != null
                    ? 'BOUT #${activeMatch['matchIndex']}'
                    : 'TABLE FREE ✓',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  color: activeMatch != null
                      ? tokens.combatSteelBlue
                      : tokens.semanticEmerald,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          if (activeMatch != null) ...[
            Text(
              '${activeMatch['athleteAName']} vs ${activeMatch['athleteBName']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            InkWell(
              key: ValueKey(
                  'card3_table_skip_absent_${tableName.replaceAll(' ', '_')}'),
              borderRadius: BorderRadius.circular(7),
              onTap: () => _handleSkipAbsentAndPlayNextMatchup(activeMatch),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: tokens.semanticAmber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: tokens.semanticAmber.withValues(alpha: 0.65),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.skip_next_rounded,
                      size: 13,
                      color: tokens.semanticAmber,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '⏭ SKIP (ABSENT)',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        color: tokens.semanticAmber,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else
            Text(
              'Ready for next queued bout',
              style: TextStyle(fontSize: 10.5, color: tokens.semanticEmerald),
            ),
        ],
      ),
    );
  }

  /// PRESTIGIOUS CHAMPIONSHIP PODIUM BANNER (1st Gold, 2nd Silver, 3rd Bronze + PKR Purse)
  Widget _buildCategoryPodiumSummaryCard({
    required String categoryLabel,
    required List<Map<String, dynamic>> podium,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      key: ValueKey('card3_category_podium_summary_$categoryLabel'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tokens.primaryAccent.withValues(alpha: tokens.isLight ? 0.14 : 0.20),
            tokens.cardSurface,
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.primaryAccent, width: 1.5),
        boxShadow: tokens.cardElevationShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: tokens.primaryAccent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: tokens.primaryAccent),
                ),
                child: Icon(
                  Icons.emoji_events_rounded,
                  size: 20,
                  color: tokens.primaryAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CHAMPIONSHIP PODIUM STANDINGS',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        color: tokens.semanticEmerald,
                        letterSpacing: 0.7,
                      ),
                    ),
                    Text(
                      categoryLabel.toUpperCase(),
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ],
                ),
              ),
              const StatusChip(
                label: 'FINAL CERTIFIED ✓',
                type: StatusType.success,
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final p in podium) ...[
            Builder(
              builder: (_) {
                final pos = (p['position'] as num?)?.toInt() ?? 1;
                final Color medalColor = pos == 1
                    ? tokens.primaryAccent // 1st Gold
                    : pos == 2
                        ? (tokens.isLight
                            ? const Color(0xFF475569)
                            : const Color(0xFFE2E8F0)) // 2nd Silver
                        : (tokens.isLight
                            ? const Color(0xFF9A5016)
                            : const Color(0xFFCD7F32)); // 3rd Bronze
                final String medalTitle = pos == 1
                    ? '1ST GOLD'
                    : pos == 2
                        ? '2ND SILVER'
                        : '3RD BRONZE';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: tokens.recessedSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: medalColor.withValues(alpha: pos == 1 ? 0.85 : 0.45),
                      width: pos == 1 ? 1.4 : 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: medalColor.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: medalColor),
                        ),
                        child: Text(
                          medalTitle,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: medalColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (p['athleteName'] ?? 'Champion').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                color: tokens.textPrimary,
                              ),
                            ),
                            Text(
                              _formatAthleteStatLine(p),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.jadeBadgeSurface,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: tokens.jadeBadgeBorder,
                          ),
                        ),
                        child: Text(
                          p['prizeDescription'].toString(),
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: tokens.semanticEmerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  /// OVERALL TOURNAMENT WINNERS SUMMARY CARD
  Widget _buildOverallTournamentWinnersCard(List<String> categories) {
    final tokens = ArmSphereThemeTokens.of(context);
    final championsPool = <Map<String, dynamic>>[];
    for (final cat in categories) {
      final podium = _computeCategoryPodium(cat);
      if (podium.isNotEmpty) {
        championsPool.add({
          ...podium.first,
          'categoryLabel': cat,
        });
      }
    }
    championsPool.sort((a, b) =>
        ((b['eloRating'] as num?)?.toInt() ?? 0)
            .compareTo((a['eloRating'] as num?)?.toInt() ?? 0));

    final topOverall = championsPool.take(3).toList();
    if (topOverall.isEmpty) return const SizedBox.shrink();

    return ElevatedActionCard(
      key: const ValueKey('card3_overall_tournament_winners_card'),
      padding: const EdgeInsets.all(14),
      borderColor: tokens.semanticEmerald,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.workspace_premium_rounded,
                size: 20,
                color: tokens.semanticEmerald,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'OVERALL TOURNAMENT CHAMPIONS',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                    color: tokens.semanticEmerald,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < topOverall.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '#${i + 1} ${topOverall[i]['athleteName']} (${topOverall[i]['categoryLabel']})',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    _formatPrizeForPosition(i + 1),
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: tokens.primaryAccent,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNonMatchedUpAthletesList(
    List<Map<String, dynamic>> nonMatchedAthletes,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    if (nonMatchedAthletes.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: tokens.semanticEmerald.withValues(alpha: 0.45),
          ),
          boxShadow: tokens.cardElevationShadows,
        ),
        child: Text(
          'All athletes in this division and round are paired.',
          style: TextStyle(fontSize: 12, color: tokens.semanticEmerald),
        ),
      );
    }

    return Column(
      children: [
        for (final a in nonMatchedAthletes) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.primaryAccent.withValues(alpha: 0.45),
              ),
              boxShadow: tokens.cardElevationShadows,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a['athleteName']?.toString() ?? 'Athlete',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatAthleteStatLine(a),
                        style: TextStyle(
                          fontSize: 11,
                          color: tokens.primaryAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => _openManualPairOrByeDialog(
                    preselectedAthleteAId: a['id'].toString(),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          tokens.primaryAccent
                              .withValues(alpha: tokens.isLight ? 0.14 : 0.22),
                          tokens.denseCardSurface,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: tokens.primaryAccent),
                    ),
                    child: Text(
                      '+ PAIR / BYE',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  /// CHAMPIONSHIP "RED CORNER VS. GOLD/BLUE CORNER" MATCHUP CARD UI (BOUT PLATE)
  Widget _buildMatchupCard({
    required Map<String, dynamic> match,
    required bool isSubmissionAllowed,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final isBye = match['isBye'] == true;
    final eloExcluded = isMatchEloExcluded(match, _athletes);
    final aUnrated = match['athleteAIsWalkInUnrated'] == true;
    final bUnrated = match['athleteBIsWalkInUnrated'] == true;
    final status = (match['status'] ?? 'PENDING').toString().toUpperCase();
    final isDone = status == 'DONE';
    final isCancelled = status == 'CANCELLED_PENDING';
    final winnerId = match['winnerId']?.toString();
    final eloDelta =
        eloExcluded ? 0 : ((match['eloTransferDelta'] as num?)?.toInt() ?? 16);
    final tableBadge = (match['assignedTable'] ?? 'Table 1').toString();
    final tableQueueStatus =
        (match['tableQueueStatus'] ?? 'ACTIVE_AT_TABLE').toString();
    final deferredNote = match['deferredNote']?.toString();
    final roundNumber = (match['roundNumber'] as num?)?.toInt() ?? 1;
    final matchIndex = (match['matchIndex'] as num?)?.toInt() ?? 1;

    final aId = match['athleteAId']?.toString() ?? '';
    final bId = match['athleteBId']?.toString() ?? '';
    final aIsWinner = isDone && winnerId == aId;
    final bIsWinner = isDone && winnerId == bId;

    final String statusLabel = isBye
        ? 'BYE ADVANCE'
        : isDone
            ? 'COMPLETED ✓'
            : isCancelled
                ? 'OVERRIDDEN'
                : (tableQueueStatus == 'ACTIVE_AT_TABLE' && _tableCount > 1
                    ? 'ON TABLE'
                    : 'PENDING');

    final Color statusColor = isBye
        ? tokens.primaryAccent
        : isDone
            ? tokens.semanticEmerald
            : isCancelled
                ? tokens.combatCrimson
                : (tableQueueStatus == 'ACTIVE_AT_TABLE'
                    ? tokens.combatSteelBlue
                    : tokens.semanticAmber);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDone
              ? tokens.semanticEmerald.withValues(alpha: 0.55)
              : isBye
                  ? tokens.primaryAccent.withValues(alpha: 0.65)
                  : tokens.cardBorder,
          width: 1.0,
        ),
        boxShadow: tokens.cardElevationShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. TOP STRIP: Bout # & Round tag on left, Assigned Table pill in center, Match Status pill on right
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: tokens.recessedSurface,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  _isSuperfights
                      ? 'BOUT #$matchIndex • SUPERFIGHT'
                      : 'BOUT #$matchIndex • ROUND $roundNumber',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: tokens.primaryAccent,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              // Center Assigned Table Pill
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: tokens.combatSteelBlue.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: tokens.combatSteelBlue.withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.table_bar_rounded,
                      size: 11,
                      color: tokens.combatSteelBlue,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      tableBadge.toUpperCase(),
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        color: tokens.combatSteelBlue,
                      ),
                    ),
                  ],
                ),
              ),
              // Right Match Status Pill
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: statusColor.withValues(alpha: 0.7),
                  ),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),

          // Multi-Table Reassignment Strip (When Tables > 1)
          if (_tableCount > 1) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tName in _tableNames)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: ValueKey(
                            'card3_reassign_${match['id']}_${tName.replaceAll(' ', '_')}'),
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          tName,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10,
                            fontWeight: tableBadge == tName
                                ? FontWeight.w900
                                : FontWeight.w600,
                          ),
                        ),
                        selected: tableBadge == tName,
                        onSelected: (_) => _reassignMatchupTable(match, tName),
                      ),
                    ),
                ],
              ),
            ),
          ],

          if (deferredNote != null && deferredNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              deferredNote,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: tokens.semanticAmber,
              ),
            ),
          ],

          const SizedBox(height: 10),

          // 2. FULL-WIDTH STACKED FACE-OFF: Red Corner → Compact VS Divider → Gold Corner / BYE
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildCornerColumn(
                isLeftCorner: true,
                name: (match['athleteAName'] ?? 'Athlete A').toString(),
                elo: (match['athleteAElo'] as num?)?.toInt(),
                prKg: (match['athleteAPrKg'] as num?)?.toDouble(),
                maxLiftKg: (match['athleteAMaxLiftKg'] as num?)?.toDouble(),
                losses: (match['athleteALosses'] as num?)?.toInt() ?? 0,
                isDone: isDone,
                isWinner: aIsWinner,
                isBye: isBye,
                isWalkInUnrated: aUnrated,
                eloDelta: eloDelta,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Divider(color: tokens.cardBorder, height: 1),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.recessedSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.7),
                          width: 1.0,
                        ),
                      ),
                      child: Text(
                        isBye
                            ? 'BYE'
                            : (eloExcluded
                                ? (isDone
                                    ? 'VS  •  NON-ELO (UNRATED)'
                                    : 'VS  •  NON-ELO')
                                : (isDone
                                    ? 'VS  •  +$eloDelta / -$eloDelta ELO'
                                    : 'VS')),
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: tokens.primaryAccent,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Divider(color: tokens.cardBorder, height: 1),
                    ),
                  ],
                ),
              ),
              isBye
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border(
                          left: BorderSide(
                            color: tokens.primaryAccent,
                            width: 3.0,
                          ),
                          top: BorderSide(
                            color: tokens.primaryAccent.withValues(alpha: 0.35),
                            width: 1.0,
                          ),
                          bottom: BorderSide(
                            color: tokens.primaryAccent.withValues(alpha: 0.35),
                            width: 1.0,
                          ),
                          right: BorderSide(
                            color: tokens.primaryAccent.withValues(alpha: 0.35),
                            width: 1.0,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.fast_forward_rounded,
                            size: 16,
                            color: tokens.primaryAccent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'BYE • Auto-advances to next round',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: tokens.primaryAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : _buildCornerColumn(
                      isLeftCorner: false,
                      name: (match['athleteBName'] ?? 'Athlete B').toString(),
                      elo: (match['athleteBElo'] as num?)?.toInt(),
                      prKg: (match['athleteBPrKg'] as num?)?.toDouble(),
                      maxLiftKg:
                          (match['athleteBMaxLiftKg'] as num?)?.toDouble(),
                      losses:
                          (match['athleteBLosses'] as num?)?.toInt() ?? 0,
                      isDone: isDone,
                      isWinner: bIsWinner,
                      isBye: false,
                      isWalkInUnrated: bUnrated,
                      eloDelta: eloDelta,
                    ),
            ],
          ),

          // 3. BOTTOM QUICK-ACTION STRIP: [ ✓ Record Winner ], [ ⇄ Swap / Edit ], [ ⏭ Skip (Absent) ]
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: tokens.cardBorder, width: 1),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!isBye)
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () =>
                              _submitMatchWinner(match: match, winnerId: aId),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: aIsWinner
                                  ? tokens.jadeBadgeSurface
                                  : tokens.denseCardSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: aIsWinner
                                    ? tokens.semanticEmerald
                                    : tokens.cardBorder,
                              ),
                            ),
                            child: Text(
                              aIsWinner
                                  ? '✓ WINNER: ${match['athleteAName']}'
                                  : '✓ Win: ${match['athleteAName']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                color: aIsWinner
                                    ? tokens.semanticEmerald
                                    : tokens.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () =>
                              _submitMatchWinner(match: match, winnerId: bId),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: bIsWinner
                                  ? tokens.jadeBadgeSurface
                                  : tokens.denseCardSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: bIsWinner
                                    ? tokens.semanticEmerald
                                    : tokens.cardBorder,
                              ),
                            ),
                            child: Text(
                              bIsWinner
                                  ? '✓ WINNER: ${match['athleteBName']}'
                                  : '✓ Win: ${match['athleteBName']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                color: bIsWinner
                                    ? tokens.semanticEmerald
                                    : tokens.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _openEditOrSwapMatchupDialog(match),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.recessedSurface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Center(
                            child: Text(
                              '⇄ Swap / Edit',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                color: tokens.primaryAccent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!isBye && !isDone && !isCancelled) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: InkWell(
                          key: ValueKey(
                              'card3_skip_absent_play_next_${match['id']}'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: () =>
                              _handleSkipAbsentAndPlayNextMatchup(match),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  tokens.semanticAmber.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: tokens.semanticAmber
                                    .withValues(alpha: 0.65),
                              ),
                            ),
                            child: Center(
                              child: Text(
                                '⏭ Skip (Absent)',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: tokens.semanticAmber,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCornerColumn({
    required bool isLeftCorner,
    required String name,
    required int? elo,
    required double? prKg,
    required double? maxLiftKg,
    required int losses,
    required bool isDone,
    required bool isWinner,
    required bool isBye,
    bool isWalkInUnrated = false,
    required int eloDelta,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final isEliminated =
        !_isSuperfights && losses >= _maxLossesBeforeElimination;

    final Color cornerEdgeColor = isLeftCorner
        ? tokens.combatCrimson
        : tokens.primaryAccent;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: isDone
            ? (isWinner
                ? tokens.jadeBadgeSurface
                : tokens.combatCrimson.withValues(alpha: 0.08))
            : tokens.recessedSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border(
          left: BorderSide(
            color: cornerEdgeColor,
            width: 3.0,
          ),
          right: BorderSide(
            color: isDone && isWinner
                ? tokens.semanticEmerald
                : tokens.cardBorder,
            width: 1.0,
          ),
          top: BorderSide(
            color: isDone && isWinner
                ? tokens.semanticEmerald
                : tokens.cardBorder,
            width: 1.0,
          ),
          bottom: BorderSide(
            color: isDone && isWinner
                ? tokens.semanticEmerald
                : tokens.cardBorder,
            width: 1.0,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                isLeftCorner ? 'RED CORNER' : 'GOLD CORNER',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  color: cornerEdgeColor,
                  letterSpacing: 0.7,
                ),
              ),
              if (isDone) ...[
                const SizedBox(width: 6),
                Text(
                  isWinner ? '• WIN ✓' : '• LOSS',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    color: isWinner
                        ? tokens.semanticEmerald
                        : tokens.combatCrimson,
                  ),
                ),
              ],
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: isWalkInUnrated
                      ? tokens.semanticAmber.withValues(alpha: 0.14)
                      : tokens.denseCardSurface,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isWalkInUnrated
                        ? tokens.semanticAmber.withValues(alpha: 0.6)
                        : tokens.primaryAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  formatAthleteEloLabel(elo, isWalkInUnrated: isWalkInUnrated),
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color: isWalkInUnrated
                        ? tokens.semanticAmber
                        : tokens.primaryAccent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 15.5,
              height: 1.25,
              fontWeight: FontWeight.w800,
              color: tokens.textPrimary,
            ),
          ),
          if ((prKg != null && prKg > 0) || (!_isSuperfights && losses > 0)) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (prKg != null && prKg > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.denseCardSurface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: tokens.combatSteelBlue.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      'PR ${prKg.toStringAsFixed(0)}kg',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: tokens.combatSteelBlue,
                      ),
                    ),
                  ),
                if (!_isSuperfights && losses > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: isEliminated
                          ? tokens.combatCrimson.withValues(alpha: 0.18)
                          : tokens.semanticAmber.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: isEliminated
                            ? tokens.combatCrimson
                            : tokens.semanticAmber,
                      ),
                    ),
                    child: Text(
                      isEliminated
                          ? '$losses ${losses == 1 ? "Loss" : "Losses"} • Eliminated'
                          : '$losses ${losses == 1 ? "Loss" : "Losses"}',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: isEliminated
                            ? tokens.combatCrimson
                            : tokens.semanticAmber,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

