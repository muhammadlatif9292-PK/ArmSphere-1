import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/config/map_config.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/storage/hive_storage.dart';
import '../../../core/providers/organization_session_provider.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/armsphere_location_picker.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/event_status_badge.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/providers/auth_provider.dart';
import '../services/tournament_offline_store.dart';
import '../widgets/pkr_payment_widgets.dart';
import 'tournament_operator_card3_matchups_view.dart';
import 'tournament_operator_hub_cards_views.dart';

const List<String> _kPakistanProvinces = [
  'Punjab',
  'Sindh',
  'KPK',
  'Balochistan',
  'Islamabad',
  'Gilgit-Baltistan',
  'Azad Kashmir',
];

bool _isEmptyStage1Val(dynamic val) {
  if (val == null) return true;
  if (val is String) return val.trim().isEmpty;
  if (val is List) return val.isEmpty;
  if (val is Map) return val.isEmpty;
  return false;
}

bool _tablesHaveReferees(dynamic rawTables) {
  if (rawTables is! List) return false;
  for (final t in rawTables) {
    if (t is Map &&
        t['assignedRefereeIds'] is List &&
        (t['assignedRefereeIds'] as List).isNotEmpty) {
      return true;
    }
  }
  return false;
}

Map<String, dynamic> _buildDefaultScheduleMilestones(DateTime eventStart) {
  final now = DateTime.now();
  final compStart = DateTime(
    eventStart.year,
    eventStart.month,
    eventStart.day,
    eventStart.hour == 0 && eventStart.minute == 0 ? 10 : eventStart.hour,
    eventStart.hour == 0 && eventStart.minute == 0 ? 30 : eventStart.minute,
  );
  final dayBefore = DateTime(
    eventStart.year,
    eventStart.month,
    eventStart.day,
  ).subtract(const Duration(days: 1));
  final regCloses = DateTime(
    dayBefore.year,
    dayBefore.month,
    dayBefore.day,
    23,
    59,
  );
  final todayMorning = DateTime(now.year, now.month, now.day, 9, 0);
  final regOpens = todayMorning.isBefore(regCloses)
      ? todayMorning
      : regCloses.subtract(const Duration(days: 7));
  final weighInDate = DateTime(
    eventStart.year,
    eventStart.month,
    eventStart.day,
  );
  final finalsAt = DateTime(
    eventStart.year,
    eventStart.month,
    eventStart.day,
    18,
    0,
  ).isAfter(compStart)
      ? DateTime(eventStart.year, eventStart.month, eventStart.day, 18, 0)
      : compStart.add(const Duration(hours: 6));

  return <String, dynamic>{
    'registrationOpensAt': regOpens.toIso8601String(),
    'registrationClosesAt': regCloses.toIso8601String(),
    'weighInDate': weighInDate.toIso8601String(),
    'weighInStartTime': '08:00',
    'weighInEndTime': '10:00',
    'competitionStartAt': compStart.toIso8601String(),
    'finalsAwardsAt': finalsAt.toIso8601String(),
  };
}

Map<String, dynamic> _normalizeScheduleMilestones(
  Map<String, dynamic> source,
  DateTime fallbackEventStart,
) {
  final defaults = _buildDefaultScheduleMilestones(fallbackEventStart);
  final step1 = source['step1Config'] is Map
      ? Map<String, dynamic>.from(source['step1Config'] as Map)
      : const <String, dynamic>{};
  final rawMs = source['scheduleMilestones'] is Map
      ? Map<String, dynamic>.from(source['scheduleMilestones'] as Map)
      : (step1['scheduleMilestones'] is Map
          ? Map<String, dynamic>.from(step1['scheduleMilestones'] as Map)
          : const <String, dynamic>{});

  String pickIso(String key, List<String> fallbacks) {
    final v = rawMs[key]?.toString().trim() ?? '';
    if (v.isNotEmpty && DateTime.tryParse(v) != null) return v;
    for (final fb in fallbacks) {
      final candidate = (source[fb] ?? step1[fb])?.toString().trim() ?? '';
      if (candidate.isNotEmpty && DateTime.tryParse(candidate) != null) {
        return candidate;
      }
    }
    return defaults[key].toString();
  }

  String pickTime(String key, String fallbackKey) {
    final v = (rawMs[key] ?? source[key] ?? step1[key])?.toString().trim() ?? '';
    if (v.isNotEmpty) return v;
    return defaults[fallbackKey].toString();
  }

  return <String, dynamic>{
    'registrationOpensAt': pickIso(
      'registrationOpensAt',
      const ['registrationOpensAt', 'registrationStart'],
    ),
    'registrationClosesAt': pickIso(
      'registrationClosesAt',
      const ['registrationClosesAt', 'registrationEnd'],
    ),
    'weighInDate': pickIso(
      'weighInDate',
      const ['weighInDate', 'startDate'],
    ),
    'weighInStartTime': pickTime('weighInStartTime', 'weighInStartTime'),
    'weighInEndTime': pickTime('weighInEndTime', 'weighInEndTime'),
    'competitionStartAt': pickIso(
      'competitionStartAt',
      const ['competitionStartAt', 'startDate'],
    ),
    'finalsAwardsAt': pickIso(
      'finalsAwardsAt',
      const ['finalsAwardsAt', 'endDate'],
    ),
  };
}

enum _OperatorSubView {
  mainList,
  tournamentHub,
  card1BasicDetails,
  awardsPrizesSubScreen,
  card2AppliedAthletes,
  card3MatchupsBrackets,
  card4WeighInVerification,
  spectatorEntranceQrGate,
}

/// Tournament Operator System — Step 1 Complete Implementation
///
/// 1. Operator Main Screen:
///    - Prominent "Create Tournament" button.
///    - Top List (Upcoming / Active + Unreleased Operator Drafts).
///    - Bottom List (Previous Completed Tournaments).
/// 2. Tournament Hub Screen & Strict Draft / Release Locking Flow:
///    - 4 Bold Dashboard Card Buttons with live status badges:
///      * Card 1: Basic & Mandatory Details
///      * Card 2: Applied / Registered Athletes (LOCKED until Card 1 is 100% complete AND "Release / Schedule" is clicked)
///      * Card 3: Matchups & Brackets (LOCKED until Card 1 is 100% complete AND "Release / Schedule" is clicked)
///      * Card 4: Weigh-In Verification (LOCKED until Card 1 is 100% complete AND "Release / Schedule" is clicked)
/// 3. Card 1 — Basic & Mandatory Details Screen (with instant offline-first auto-saving draft protection):
///    - Basic Info (Event Name, Schedule/Date & Time, Organization, Venue Location, Max Athletes)
///    - Weight Categories & Arm/Hand Support (70 kg, 80 kg, 90 kg, Open + custom, with Right Arm / Left Arm / Both separation)
///    - Mandatory Tournament / Match Format Type (Superfights vs Elimination: Single, Double, Three-Loss, Last-One-Standing)
///    - Number of Tables & Mandatory Table Assignment Mode (> 1 tables: Category-by-Table, Random by App, Dynamic Free-Table Queue)
///    - Mandatory Referee Selection (min 2 referees per table)
///    - Mandatory Entry / Application Fee in PKR (0 for free or any PKR amount)
///    - Separate Awards & Prizes Sub-Screen with checkmark (✓) once configured
///    - "Release / Schedule" button
class TournamentOperatorDashboardScreen extends ConsumerStatefulWidget {
  final String? organizationId;
  final String? organizationName;
  final bool embeddedInOrganizationDeck;
  final ValueChanged<bool>? onSubViewChanged;

  const TournamentOperatorDashboardScreen({
    super.key,
    this.organizationId,
    this.organizationName,
    this.embeddedInOrganizationDeck = false,
    this.onSubViewChanged,
  });

  @override
  ConsumerState<TournamentOperatorDashboardScreen> createState() =>
      _TournamentOperatorDashboardScreenState();
}

class _TournamentOperatorDashboardScreenState
    extends ConsumerState<TournamentOperatorDashboardScreen> {
  _OperatorSubView _internalActiveView = _OperatorSubView.mainList;
  final Set<String> _releasingEventIds = <String>{};
  _OperatorSubView get _activeView => _internalActiveView;
  set _activeView(_OperatorSubView view) {
    if (_internalActiveView == view) return;
    _internalActiveView = view;
    _notifySubViewChanged(view != _OperatorSubView.mainList);
  }

  void _notifySubViewChanged(bool isSub) {
    if (widget.onSubViewChanged == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onSubViewChanged?.call(isSub);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.onSubViewChanged != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onSubViewChanged?.call(_internalActiveView != _OperatorSubView.mainList);
        }
      });
    }
  }

  @override
  void didUpdateWidget(TournamentOperatorDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onSubViewChanged != widget.onSubViewChanged &&
        widget.onSubViewChanged != null) {
      widget.onSubViewChanged?.call(_internalActiveView != _OperatorSubView.mainList);
    }
  }

  String? _selectedTournamentId;
  String? _selectedAthleteIdForWeighIn;
  String? _lastUserId;
  String _autoSaveBannerText = 'Saved locally • Offline-Ready';

  // Local Offline-First Drafts & Tournaments Cache (scoped per operator ID)
  final Map<String, Map<String, Map<String, dynamic>>> _operatorDraftStore = {};

  String? _effectiveOrgId(OrganizationSessionState orgSession) {
    final explicit = widget.organizationId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    if (orgSession.isAuthenticated &&
        orgSession.orgId != null &&
        orgSession.orgId!.trim().isNotEmpty) {
      return orgSession.orgId!.trim();
    }
    return null;
  }

  String? _effectiveOrgName(OrganizationSessionState orgSession) {
    final explicit = widget.organizationName?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return ArmSphereFormatters.formatOrganizationName(explicit);
    }
    if (orgSession.isAuthenticated &&
        orgSession.orgName != null &&
        orgSession.orgName!.trim().isNotEmpty) {
      return ArmSphereFormatters.formatOrganizationName(orgSession.orgName);
    }
    return null;
  }

  String _resolveOperatorId(
    Map<String, dynamic> profile, [
    OrganizationSessionState? orgSession,
  ]) {
    final orgId = orgSession != null ? _effectiveOrgId(orgSession) : widget.organizationId;
    if (orgId != null && orgId.trim().isNotEmpty) {
      return orgId.trim();
    }
    return (profile['id'] ?? profile['userId'] ?? 'operator_default')
        .toString()
        .trim();
  }

  String _hiveDraftsKey(String operatorId) =>
      'operator_step1_tournaments_$operatorId';

  Map<String, Map<String, dynamic>> _loadOperatorLocalMap(String operatorId) {
    if (_operatorDraftStore.containsKey(operatorId)) {
      return _operatorDraftStore[operatorId]!;
    }
    final map = <String, Map<String, dynamic>>{};
    try {
      final hive = ref.read(hiveStorageProvider);
      final raw = hive.getCachedData(_hiveDraftsKey(operatorId));
      if (raw is List) {
        for (final item in raw) {
          if (item is Map) {
            final m = Map<String, dynamic>.from(item);
            final id = m['id']?.toString();
            if (id != null && id.isNotEmpty) {
              map[id] = m;
            }
          }
        }
      }
    } catch (_) {
      // Hive may not be initialized in unit/widget tests; memory map fallback works seamlessly
    }
    _operatorDraftStore[operatorId] = map;
    return map;
  }

  Future<void> _persistOperatorLocalMap(String operatorId) async {
    final map = _loadOperatorLocalMap(operatorId);
    try {
      final hive = ref.read(hiveStorageProvider);
      await hive.cacheData(
        _hiveDraftsKey(operatorId),
        map.values.toList(),
      );
    } catch (_) {}
  }

  Map<String, dynamic> _createFreshDraft(
    String operatorId,
    Map<String, dynamic> profile, {
    String initialName = '',
    String initialFormatCategory = '',
    String initialEliminationSubFormat = '',
  }) {
    final orgSession = ref.read(organizationSessionProvider);
    final orgId = _effectiveOrgId(orgSession);
    final orgName = _effectiveOrgName(orgSession);
    final now = DateTime.now();
    final startBase = now.add(const Duration(days: 14));
    final start = DateTime(startBase.year, startBase.month, startBase.day, 10, 30);
    final scheduleMilestones = _buildDefaultScheduleMilestones(start);
    final id = 'draft_${now.millisecondsSinceEpoch}';
    return <String, dynamic>{
      'id': id,
      'organizerId': orgId ?? operatorId,
      if (orgId != null) 'organizationId': orgId,
      'name': initialName.trim(),
      'organizationName': (orgName ??
              profile['organizationName'] ??
              profile['displayName'] ??
              profile['name'] ??
              '')
          .toString(),
      'venue': '',
      'city': '',
      'province': '',
      'registrationStart': scheduleMilestones['registrationOpensAt'],
      'registrationEnd': scheduleMilestones['registrationClosesAt'],
      'startDate': scheduleMilestones['competitionStartAt'],
      'endDate': scheduleMilestones['finalsAwardsAt'],
      'scheduleMilestones': scheduleMilestones,
      'capacity': 64,
      'weightCategories': <Map<String, dynamic>>[
        {'id': 'wc-70', 'label': '70 KG', 'enabled': true, 'arm': 'BOTH'},
        {'id': 'wc-80', 'label': '80 KG', 'enabled': true, 'arm': 'BOTH'},
        {'id': 'wc-90', 'label': '90 KG', 'enabled': true, 'arm': 'RIGHT'},
        {'id': 'wc-open', 'label': 'Open', 'enabled': true, 'arm': 'RIGHT'},
      ],
      'formatCategory': initialFormatCategory, // 'SUPERFIGHTS' | 'ELIMINATION'
      'eliminationSubFormat': initialEliminationSubFormat, // 'SINGLE_ELIMINATION' | 'DOUBLE_ELIMINATION' | 'THREE_LOSS_ELIMINATION' | 'LAST_ONE_STANDING'
      'tableCount': 1,
      'tableAssignmentMode': 'SINGLE_TABLE_DEFAULT',
      'tables': <Map<String, dynamic>>[
        {
          'tableNumber': 1,
          'tableName': 'Table 1',
          'assignedCategoryDivisionIds': <String>[],
          'assignedRefereeIds': <String>[],
        },
      ],
      'entryFeePkr': null,
      'entryFeeConfigured': false,
      'awardsConfig': <String, dynamic>{
        'isConfigured': true,
        'rewardType': 'CASH_PKR',
        'winnerStructure': 'PER_CATEGORY_WINNERS', // 'OVERALL_WINNERS' | 'PER_CATEGORY_WINNERS'
        'topNCount': 3,
        'tiers': <Map<String, dynamic>>[
          {
            'position': 1,
            'label': '1st Place Winner',
            'cashAmountPkr': 25000,
            'awardTitle': 'Cash Prize',
          },
          {
            'position': 2,
            'label': '2nd Place Runner-Up',
            'cashAmountPkr': 15000,
            'awardTitle': 'Cash Prize',
          },
          {
            'position': 3,
            'label': '3rd Place Podium',
            'cashAmountPkr': 7500,
            'awardTitle': 'Cash Prize',
          },
        ],
      },
      'status': 'DRAFT',
      'isReleased': false,
      'syncState': 'SAVED_LOCAL',
      'updatedAt': now.toIso8601String(),
    };
  }

  /// Normalizes a server or local tournament map into a full Step 1 record.
  Map<String, dynamic> _normalizeTournamentRecord(
    Map<String, dynamic> raw,
    String operatorId,
  ) {
    final step1 = raw['step1Config'] is Map
        ? Map<String, dynamic>.from(raw['step1Config'] as Map)
        : <String, dynamic>{};
    final merged = <String, dynamic>{...step1};
    const protectedKeys = <String>{
      'tables',
      'assignedRefereeIds',
      'assignedReferees',
      'weightCategories',
      'awardsConfig',
      'scheduleMilestones',
      'organizationName',
      'entryFeePkr',
      'entryFeeConfigured',
    };
    raw.forEach((key, value) {
      if (key == 'tables') {
        if (_tablesHaveReferees(value) ||
            (!_tablesHaveReferees(merged['tables']) && !_isEmptyStage1Val(value))) {
          merged[key] = value;
        }
        return;
      }
      if (protectedKeys.contains(key) &&
          _isEmptyStage1Val(value) &&
          !_isEmptyStage1Val(merged[key])) {
        return;
      }
      if (value != null || !merged.containsKey(key)) {
        merged[key] = value;
      }
    });

    final statusUpper = (merged['status'] ?? 'DRAFT').toString().toUpperCase();
    final isReleased = merged['isReleased'] == true ||
        (statusUpper != 'DRAFT' && statusUpper != 'UNRELEASED');

    final weightCategories = (merged['weightCategories'] is List &&
            (merged['weightCategories'] as List).isNotEmpty)
        ? (merged['weightCategories'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[
            {'id': 'wc-70', 'label': '70 KG', 'enabled': true, 'arm': 'BOTH'},
            {'id': 'wc-80', 'label': '80 KG', 'enabled': true, 'arm': 'BOTH'},
            {'id': 'wc-90', 'label': '90 KG', 'enabled': true, 'arm': 'RIGHT'},
            {'id': 'wc-open', 'label': 'Open', 'enabled': true, 'arm': 'RIGHT'},
          ];

    final int tableCount = ((merged['tableCount'] as num?)?.toInt() ?? 1).clamp(1, 12);
    final rawTables = _tablesHaveReferees(raw['tables'])
        ? (raw['tables'] as List)
        : (_tablesHaveReferees(step1['tables'])
            ? (step1['tables'] as List)
            : ((raw['tables'] is List && (raw['tables'] as List).isNotEmpty)
                ? (raw['tables'] as List)
                : (step1['tables'] is List ? (step1['tables'] as List) : const [])));
    final existingTables = rawTables
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final topLevelRefMap = <String, Map<String, dynamic>>{};
    for (final src in [raw['assignedReferees'], step1['assignedReferees']]) {
      if (src is List) {
        for (final item in src.whereType<Map>()) {
          final m = Map<String, dynamic>.from(item);
          final rid = (m['id'] ?? '').toString().trim();
          if (rid.isNotEmpty) topLevelRefMap[rid] = m;
        }
      }
    }

    final topLevelRefIds = <String>[];
    for (final src in [raw['assignedRefereeIds'], step1['assignedRefereeIds']]) {
      if (src is List) {
        for (final item in src) {
          final rid = item?.toString().trim() ?? '';
          if (rid.isNotEmpty && !topLevelRefIds.contains(rid)) {
            topLevelRefIds.add(rid);
          }
        }
      }
    }

    final normalizedTables = <Map<String, dynamic>>[];
    final aggregatedRefIds = <String>[];
    final aggregatedRefsById = <String, Map<String, dynamic>>{...topLevelRefMap};

    for (int i = 1; i <= tableCount; i++) {
      final found = existingTables
              .where((t) => (t['tableNumber'] as num?)?.toInt() == i)
              .firstOrNull ??
          (i - 1 < existingTables.length ? existingTables[i - 1] : null);
      var refIds = found?['assignedRefereeIds'] is List
          ? List<String>.from(found!['assignedRefereeIds'] as List)
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toSet()
              .toList()
          : <String>[];
      // Hydrate table 1 from top-level assignedRefereeIds if table array lost IDs
      if (refIds.isEmpty && i == 1 && existingTables.every((t) {
        final ids = t['assignedRefereeIds'];
        return ids is! List || ids.isEmpty;
      }) && topLevelRefIds.isNotEmpty) {
        refIds = List<String>.from(topLevelRefIds);
      }
      final refObjs = <Map<String, dynamic>>[];
      if (found?['assignedReferees'] is List) {
        for (final item in (found!['assignedReferees'] as List).whereType<Map>()) {
          final m = Map<String, dynamic>.from(item);
          final rid = (m['id'] ?? '').toString().trim();
          if (rid.isNotEmpty) {
            aggregatedRefsById[rid] = m;
          }
        }
      }
      final existingNames = found?['assignedRefereeNames'] is List
          ? List<String>.from(found!['assignedRefereeNames'] as List)
          : <String>[];
      final refNames = <String>[];
      for (int idx = 0; idx < refIds.length; idx++) {
        final rid = refIds[idx];
        if (!aggregatedRefIds.contains(rid)) aggregatedRefIds.add(rid);
        final hydrated = aggregatedRefsById[rid];
        final nameFromHydrated =
            (hydrated?['fullName'] ?? hydrated?['name'] ?? '').toString().trim();
        final nameFromList = idx < existingNames.length ? existingNames[idx].trim() : '';
        final resolvedName = nameFromHydrated.isNotEmpty
            ? nameFromHydrated
            : (nameFromList.isNotEmpty ? nameFromList : rid);
        refNames.add(resolvedName);
        if (hydrated != null) {
          refObjs.add(hydrated);
        } else if (nameFromList.isNotEmpty && nameFromList != rid) {
          final obj = <String, dynamic>{'id': rid, 'fullName': nameFromList, 'name': nameFromList};
          aggregatedRefsById[rid] = obj;
          refObjs.add(obj);
        }
      }
      normalizedTables.add({
        'tableNumber': i,
        'tableName': found?['tableName']?.toString() ?? 'Table $i',
        'assignedCategoryDivisionIds': found?['assignedCategoryDivisionIds'] is List
            ? List<String>.from(found!['assignedCategoryDivisionIds'] as List)
            : <String>[],
        'assignedRefereeIds': refIds,
        'assignedRefereeNames': refNames,
        if (refObjs.isNotEmpty) 'assignedReferees': refObjs,
      });
    }
    if (aggregatedRefIds.isNotEmpty) {
      merged['assignedRefereeIds'] = aggregatedRefIds;
    }
    if (aggregatedRefsById.isNotEmpty) {
      merged['assignedReferees'] = aggregatedRefsById.values.toList();
    }

    final feeCents = (merged['registrationFeeCents'] as num?)?.toInt();
    final entryFeePkr = merged['entryFeePkr'] ??
        (feeCents != null ? (feeCents / 100).round() : (isReleased ? 0 : null));
    final entryFeeConfigured =
        merged['entryFeeConfigured'] == true || isReleased || entryFeePkr != null;

    final awardsConfig = merged['awardsConfig'] is Map
        ? Map<String, dynamic>.from(merged['awardsConfig'] as Map)
        : <String, dynamic>{
            'isConfigured': isReleased,
            'rewardType': 'CASH_PKR',
            'winnerStructure': 'PER_CATEGORY_WINNERS',
            'topNCount': 3,
            'tiers': <Map<String, dynamic>>[
              {
                'position': 1,
                'label': '1st Place Winner',
                'cashAmountPkr': 25000,
                'awardTitle': 'Cash Prize',
              },
              {
                'position': 2,
                'label': '2nd Place Runner-Up',
                'cashAmountPkr': 15000,
                'awardTitle': 'Cash Prize',
              },
              {
                'position': 3,
                'label': '3rd Place Podium',
                'cashAmountPkr': 7500,
                'awardTitle': 'Cash Prize',
              },
            ],
          };

    final spectatorGateConfig = merged['spectatorGateConfig'] is Map
        ? Map<String, dynamic>.from(merged['spectatorGateConfig'] as Map)
        : <String, dynamic>{
            'spectatorAccessMode': 'FREE', // 'FREE' | 'PAID'
            'spectatorFeePkr': 0,
            'allowedGuestsPerAthlete': 2, // 0, 2, 3, 4
            'entranceCheckInLog': <Map<String, dynamic>>[],
          };

    final orgSession = ref.read(organizationSessionProvider);
    final activeOrgId = _effectiveOrgId(orgSession);
    final activeOrgName = _effectiveOrgName(orgSession);
    final fallbackStartDt =
        DateTime.tryParse(merged['startDate']?.toString() ?? '') ??
            DateTime.now().add(const Duration(days: 14));
    final normalizedMilestones =
        _normalizeScheduleMilestones(merged, fallbackStartDt);

    final normalizedBase = <String, dynamic>{
      ...merged,
      'id': (merged['id'] ?? 'draft_unknown').toString(),
      'organizerId': (merged['organizerId'] ?? activeOrgId ?? operatorId).toString(),
      if ((merged['organizationId'] ?? activeOrgId) != null)
        'organizationId': (merged['organizationId'] ?? activeOrgId).toString(),
      'name': (merged['name'] ?? '').toString(),
      'organizationName': (merged['organizationName'] != null &&
              merged['organizationName'].toString().trim().isNotEmpty)
          ? merged['organizationName'].toString()
          : (activeOrgName ??
              (isReleased ? 'Sanctioned Federation Promotion' : '')),
      'venue': (merged['venue'] ?? '').toString(),
      'city': (merged['city'] ?? '').toString(),
      'province': (merged['province'] ?? '').toString(),
      'registrationStart': normalizedMilestones['registrationOpensAt'],
      'registrationEnd': normalizedMilestones['registrationClosesAt'],
      'startDate': (merged['startDate']?.toString().trim().isNotEmpty == true)
          ? merged['startDate'].toString()
          : normalizedMilestones['competitionStartAt'],
      'endDate': (merged['endDate']?.toString().trim().isNotEmpty == true)
          ? merged['endDate'].toString()
          : normalizedMilestones['finalsAwardsAt'],
      'scheduleMilestones': normalizedMilestones,
      'capacity': (merged['capacity'] as num?)?.toInt() ?? 64,
      'weightCategories': weightCategories,
      'formatCategory': (merged['formatCategory'] ??
              (isReleased ? 'ELIMINATION' : ''))
          .toString(),
      'eliminationSubFormat': (merged['eliminationSubFormat'] ??
              (isReleased ? 'DOUBLE_ELIMINATION' : ''))
          .toString(),
      'tableCount': tableCount,
      'tableAssignmentMode': (merged['tableAssignmentMode'] ??
              (tableCount == 1
                  ? 'SINGLE_TABLE_DEFAULT'
                  : (isReleased ? 'DYNAMIC_FREE_TABLE_QUEUE' : '')))
          .toString(),
      'tables': normalizedTables,
      'entryFeePkr': entryFeePkr,
      'entryFeeConfigured': entryFeeConfigured,
      'awardsConfig': awardsConfig,
      'spectatorGateConfig': spectatorGateConfig,
      'status': statusUpper,
      'isReleased': isReleased,
    };

    final existingAthletes = (merged['appliedAthletes'] is List)
        ? (merged['appliedAthletes'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    normalizedBase['appliedAthletes'] = existingAthletes;

    return normalizedBase;
  }

  List<Map<String, dynamic>> _seedDefaultAppliedAthletes(
    Map<String, dynamic> tournament,
  ) {
    return <Map<String, dynamic>>[];
  }

  Future<void> _enqueueAndPersistHubAction({
    required Map<String, dynamic> updatedTournament,
    required String operatorId,
    required String actionType,
    required String endpoint,
    required Map<String, dynamic> syncPayload,
    required String bannerMessage,
  }) async {
    await _autoSaveTournamentRecord(
      updatedTournament,
      operatorId,
      customBanner: bannerMessage,
      skipDefaultQueue: true,
    );
    try {
      final hive = ref.read(hiveStorageProvider);
      await hive.enqueueAction(
        actionType: actionType,
        endpoint: '/sync/queue',
        payload: {
          ...syncPayload,
          'targetEndpoint': endpoint,
        },
        method: 'POST',
      );
      ref.read(offlineSyncManagerProvider).syncQueue();
    } catch (_) {
      // Offline queue or memory store already holds the state with zero data loss
    }
  }

  static String _normalizeWeightUnitLabel(String raw) {
    final clean = raw.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
    if (clean.isEmpty) return '';
    if (RegExp(r'^\d+(?:\.\d+)?\+?$').hasMatch(clean)) {
      return '$clean KG';
    }
    if (RegExp(r'^\d+(?:\.\d+)?\+?\s*KG$').hasMatch(clean)) {
      return clean.replaceAll(RegExp(r'\s*KG$'), ' KG');
    }
    return clean;
  }

  List<Map<String, String>> _expandSeparatedDivisions(Map<String, dynamic> record) {
    final cats = (record['weightCategories'] as List?) ?? const [];
    final result = <Map<String, String>>[];
    for (final raw in cats) {
      if (raw is! Map) continue;
      if (raw['enabled'] != true) continue;
      final id = raw['id']?.toString() ?? 'wc';
      final label = _normalizeWeightUnitLabel(raw['label']?.toString() ?? '');
      if (label.isEmpty) continue;
      final arm = (raw['arm']?.toString() ?? 'RIGHT').toUpperCase();
      if (arm == 'RIGHT' || arm == 'BOTH') {
        result.add({
          'divisionId': '${id}_RIGHT',
          'label': '$label • Right Arm',
        });
      }
      if (arm == 'LEFT' || arm == 'BOTH') {
        result.add({
          'divisionId': '${id}_LEFT',
          'label': '$label • Left Arm',
        });
      }
    }
    return result;
  }

  /// Validates all 8 mandatory sections in Card 1.
  Map<String, dynamic> _validateCard1(Map<String, dynamic> record) {
    final missing = <String>[];
    final missingShort = <String>[];

    // 1. Basic Info
    final name = (record['name'] ?? '').toString().trim();
    final org = (record['organizationName'] ?? '').toString().trim();
    final province = (record['province'] ?? '').toString().trim();
    final city = (record['city'] ?? '').toString().trim();
    final venue = (record['venue'] ?? '').toString().trim();
    final startDate = (record['startDate'] ?? '').toString().trim();
    final maxAthletes = (record['capacity'] as num?)?.toInt() ?? 0;
    final basicValid = name.length >= 3 &&
        org.length >= 2 &&
        province.length >= 2 &&
        city.length >= 2 &&
        venue.length >= 2 &&
        startDate.isNotEmpty &&
        maxAthletes >= 2;
    if (!basicValid) {
      missing.add('Basic Info (Event Name, Schedule, Organization, Province, City, Venue, Max Athletes)');
      missingShort.add('Event Info');
    }

    // 2. Weight Categories & Arm/Hand Support
    final separatedDivisions = _expandSeparatedDivisions(record);
    final weightsValid = separatedDivisions.isNotEmpty;
    if (!weightsValid) {
      missing.add('At least 1 Weight Category with Right Arm, Left Arm, or Both');
      missingShort.add('Weight Divisions');
    }

    // 3. Mandatory Tournament / Match Format Type
    final formatCat = (record['formatCategory'] ?? '').toString();
    final elimSub = (record['eliminationSubFormat'] ?? '').toString();
    final formatValid = formatCat == 'SUPERFIGHTS' ||
        (formatCat == 'ELIMINATION' &&
            const {
              'SINGLE_ELIMINATION',
              'DOUBLE_ELIMINATION',
              'THREE_LOSS_ELIMINATION',
              'LAST_ONE_STANDING',
            }.contains(elimSub));
    if (!formatValid) {
      missing.add('Tournament / Match Format Type (Superfights or Elimination)');
      missingShort.add('Match Format');
    }

    // 4. Number of Tables & Mandatory Table Assignment Mode
    final tableCount = ((record['tableCount'] as num?)?.toInt() ?? 1).clamp(1, 12);
    final assignMode = (record['tableAssignmentMode'] ?? '').toString();
    final tables = (record['tables'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        <Map<String, dynamic>>[];

    bool tablesValid = tableCount >= 1;
    if (tableCount > 1) {
      if (!const {
        'CATEGORY_BY_TABLE',
        'RANDOM_BY_APP',
        'DYNAMIC_FREE_TABLE_QUEUE',
      }.contains(assignMode)) {
        tablesValid = false;
        missing.add('Table Assignment Mode for $tableCount tables');
        missingShort.add('Table Mode');
      } else if (assignMode == 'CATEGORY_BY_TABLE') {
        for (final t in tables) {
          final cats = (t['assignedCategoryDivisionIds'] as List?) ?? const [];
          if (cats.isEmpty) {
            tablesValid = false;
            missing.add('Assign weight categories to ${t['tableName']}');
            missingShort.add('Table Categories');
            break;
          }
        }
      }
    }

    // 5. Mandatory Referee Selection (min 2 referees per table)
    bool refereesValid = tables.isNotEmpty;
    for (final t in tables) {
      final refs = (t['assignedRefereeIds'] as List?) ?? const [];
      if (refs.length < 2) {
        refereesValid = false;
        missing.add('Select at least 2 referees for ${t['tableName']}');
        missingShort.add('Min 2 Referees');
        break;
      }
    }

    // 6. Mandatory Entry / Application Fee in PKR
    final entryFeeConfigured = record['entryFeeConfigured'] == true &&
        record['entryFeePkr'] != null &&
        ((record['entryFeePkr'] as num?)?.toDouble() ?? -1) >= 0;
    if (!entryFeeConfigured) {
      missing.add('Entry / Application Fee in PKR (0 for free or PKR amount)');
      missingShort.add('Entry Fee (PKR)');
    }

    // 7. Awards & Prizes (auto-ready when valid defaults or custom tiers are populated)
    final awardsConfig = record['awardsConfig'] is Map
        ? Map<String, dynamic>.from(record['awardsConfig'] as Map)
        : <String, dynamic>{};
    final rawAwardTiers = (awardsConfig['tiers'] is List)
        ? (awardsConfig['tiers'] as List).whereType<Map>().toList()
        : const <Map>[];
    final hasPopulatedAwardTiers = rawAwardTiers.any((tier) {
      final cash = (tier['cashAmountPkr'] as num?)?.toInt() ?? 0;
      final title = (tier['awardTitle'] ?? '').toString().trim();
      return cash > 0 || title.isNotEmpty;
    });
    final awardsValid =
        awardsConfig['isConfigured'] == true || hasPopulatedAwardTiers;
    if (!awardsValid) {
      missing.add('Awards & Prizes configuration in Stage 01');
      missingShort.add('Cash Prizes');
    }

    // 2. Event Schedule & Milestones (auto-populated from Event Date, always synced)
    final msMap = record['scheduleMilestones'] is Map
        ? Map<String, dynamic>.from(record['scheduleMilestones'] as Map)
        : const <String, dynamic>{};
    final scheduleValid =
        DateTime.tryParse((msMap['registrationOpensAt'] ?? record['registrationStart'] ?? '').toString()) != null &&
            DateTime.tryParse((msMap['registrationClosesAt'] ?? record['registrationEnd'] ?? '').toString()) != null &&
            DateTime.tryParse((msMap['weighInDate'] ?? record['startDate'] ?? '').toString()) != null &&
            DateTime.tryParse((msMap['competitionStartAt'] ?? record['startDate'] ?? '').toString()) != null &&
            DateTime.tryParse((msMap['finalsAwardsAt'] ?? record['endDate'] ?? '').toString()) != null;
    if (!scheduleValid) {
      missing.add('Event Schedule & Milestones (5 Dates)');
      missingShort.add('Schedule Dates');
    }

    final flags = [
      basicValid,
      scheduleValid,
      weightsValid,
      formatValid,
      tablesValid,
      refereesValid,
      entryFeeConfigured,
      awardsValid,
    ];
    final doneCount = flags.where((f) => f).length;

    return {
      'isComplete': doneCount == flags.length,
      'doneCount': doneCount,
      'totalCount': flags.length,
      'basicValid': basicValid,
      'scheduleValid': scheduleValid,
      'weightsValid': weightsValid,
      'formatValid': formatValid,
      'tablesValid': tablesValid,
      'refereesValid': refereesValid,
      'entryFeeValid': entryFeeConfigured,
      'awardsValid': awardsValid,
      'missing': missing,
      'missingShort': missingShort,
    };
  }

  String _formatSummaryLabel(Map<String, dynamic> record) {
    final cat = (record['formatCategory'] ?? '').toString();
    final sub = (record['eliminationSubFormat'] ?? '').toString();
    if (cat == 'SUPERFIGHTS') return 'Superfights';
    if (cat == 'ELIMINATION') {
      switch (sub) {
        case 'SINGLE_ELIMINATION':
          return 'Single Elim';
        case 'DOUBLE_ELIMINATION':
          return 'Double Elim';
        case 'THREE_LOSS_ELIMINATION':
          return 'Triple Elim';
        case 'LAST_ONE_STANDING':
          return 'Last Standing';
      }
    }
    return 'Double Elim';
  }

  /// Auto-saves any change to a tournament draft locally (and queues background sync without blocking).
  Future<void> _autoSaveTournamentRecord(
    Map<String, dynamic> updated,
    String operatorId, {
    String? customBanner,
    bool skipDefaultQueue = false,
    bool skipGlobalStoreUpsert = false,
  }) async {
    final map = _loadOperatorLocalMap(operatorId);
    final int tableCount = ((updated['tableCount'] as num?)?.toInt() ?? 1).clamp(1, 12);
    final existingTables = (updated['tables'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        <Map<String, dynamic>>[];

    final topLevelRefMap = <String, Map<String, dynamic>>{};
    if (updated['assignedReferees'] is List) {
      for (final item in (updated['assignedReferees'] as List).whereType<Map>()) {
        final m = Map<String, dynamic>.from(item);
        final rid = (m['id'] ?? '').toString().trim();
        if (rid.isNotEmpty) topLevelRefMap[rid] = m;
      }
    }

    final syncedTables = <Map<String, dynamic>>[];
    final aggregatedRefIds = <String>[];
    final aggregatedRefsById = <String, Map<String, dynamic>>{...topLevelRefMap};

    for (int i = 1; i <= tableCount; i++) {
      final found = existingTables.where((t) => t['tableNumber'] == i).firstOrNull;
      final refIds = found?['assignedRefereeIds'] is List
          ? List<String>.from(found!['assignedRefereeIds'] as List)
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toSet()
              .toList()
          : <String>[];
      final existingNames = found?['assignedRefereeNames'] is List
          ? List<String>.from(found!['assignedRefereeNames'] as List)
          : <String>[];
      if (found?['assignedReferees'] is List) {
        for (final item in (found!['assignedReferees'] as List).whereType<Map>()) {
          final m = Map<String, dynamic>.from(item);
          final rid = (m['id'] ?? '').toString().trim();
          if (rid.isNotEmpty) aggregatedRefsById[rid] = m;
        }
      }
      final appliedAthletes = (updated['appliedAthletes'] is List)
          ? (updated['appliedAthletes'] as List).whereType<Map>()
          : const <Map>[];
      final refNames = <String>[];
      final refObjs = <Map<String, dynamic>>[];
      for (int idx = 0; idx < refIds.length; idx++) {
        final rid = refIds[idx];
        if (!aggregatedRefIds.contains(rid)) aggregatedRefIds.add(rid);
        final existingObj = aggregatedRefsById[rid];
        String resolvedName =
            (existingObj?['fullName'] ?? existingObj?['name'] ?? '').toString().trim();
        if (resolvedName.isEmpty &&
            idx < existingNames.length &&
            existingNames[idx].trim().isNotEmpty) {
          resolvedName = existingNames[idx].trim();
        }
        if (resolvedName.isEmpty) {
          final match = appliedAthletes
              .where((a) => (a['athleteId'] ?? a['id'] ?? '').toString() == rid)
              .firstOrNull;
          if (match != null) {
            final n = (match['athleteName'] ?? match['name'] ?? '').toString().trim();
            if (n.isNotEmpty) resolvedName = n;
          }
        }
        if (resolvedName.isEmpty) resolvedName = rid;
        refNames.add(resolvedName);
        final obj = <String, dynamic>{
          if (existingObj != null) ...existingObj,
          'id': rid,
          'fullName': resolvedName,
          'name': resolvedName,
        };
        aggregatedRefsById[rid] = obj;
        refObjs.add(obj);
      }
      syncedTables.add({
        'tableNumber': i,
        'tableName': found?['tableName']?.toString() ?? 'Table $i',
        'assignedCategoryDivisionIds': found?['assignedCategoryDivisionIds'] is List
            ? List<String>.from(found!['assignedCategoryDivisionIds'] as List)
            : <String>[],
        'assignedRefereeIds': refIds,
        'assignedRefereeNames': refNames,
        'assignedReferees': refObjs,
      });
    }

    final recordToSave = <String, dynamic>{
      ...updated,
      'organizerId': operatorId,
      'tableCount': tableCount,
      'tableAssignmentMode': tableCount == 1
          ? 'SINGLE_TABLE_DEFAULT'
          : (updated['tableAssignmentMode'] ?? '').toString(),
      'tables': syncedTables,
      'assignedRefereeIds': aggregatedRefIds,
      'assignedReferees': aggregatedRefsById.values.toList(),
      // Strict Rule: Auto-saving Card 1 NEVER releases automatically
      'isReleased': updated['isReleased'] == true,
      'status': updated['isReleased'] == true
          ? ((updated['status']?.toString().toUpperCase() == 'DRAFT')
              ? 'REGISTRATION_OPEN'
              : (updated['status'] ?? 'REGISTRATION_OPEN'))
          : 'DRAFT',
      'syncState': 'SAVED_LOCAL',
      'updatedAt': DateTime.now().toIso8601String(),
    };

    final eventId = recordToSave['id'].toString();
    map[eventId] = recordToSave;
    await _persistOperatorLocalMap(operatorId);
    try {
      final hive = ref.read(hiveStorageProvider);
      if (recordToSave['isReleased'] == true && !skipGlobalStoreUpsert) {
        await TournamentOfflineStore.upsertReleasedTournament(hive, recordToSave);
      }
      if (!skipDefaultQueue) {
        final actionType = recordToSave['isReleased'] == true
            ? 'UPDATE_RELEASED_TOURNAMENT'
            : 'SAVE_TOURNAMENT_DRAFT';
        await hive.enqueueAction(
          actionType: actionType,
          endpoint: '/sync/queue',
          payload: {
            'eventId': eventId,
            'organizerId': operatorId,
            'name': recordToSave['name'],
            'venue': recordToSave['venue'],
            'city': recordToSave['city'],
            'province': recordToSave['province'],
            'capacity': recordToSave['capacity'],
            'entryFeePkr': recordToSave['entryFeePkr'],
            'formatCategory': recordToSave['formatCategory'],
            'eliminationSubFormat': recordToSave['eliminationSubFormat'],
            'tableCount': recordToSave['tableCount'],
            'tableAssignmentMode': recordToSave['tableAssignmentMode'],
            'tables': syncedTables,
            'assignedRefereeIds': aggregatedRefIds,
            'assignedReferees': aggregatedRefsById.values.toList(),
          },
          method: 'POST',
          idempotencyKey: 'idem_${actionType.toLowerCase()}_$eventId',
        );
        ref.read(offlineSyncManagerProvider).syncQueue();

        // Persist Stage 01 edits (including tables, referees & schedule milestones) directly to PostgreSQL
        // for any event that already has a server UUID so re-entering never resets referees.
        if (!eventId.startsWith('draft_') && eventId.trim().isNotEmpty) {
          final feePkr = (recordToSave['entryFeePkr'] as num?)?.toInt() ?? 0;
          final fallbackStart =
              DateTime.tryParse(recordToSave['startDate']?.toString() ?? '') ??
                  DateTime.now().add(const Duration(days: 14));
          final normalizedMs =
              _normalizeScheduleMilestones(recordToSave, fallbackStart);
          final patchData = <String, dynamic>{
            if ((recordToSave['name'] ?? '').toString().trim().isNotEmpty)
              'name': recordToSave['name'],
            if ((recordToSave['province'] ?? '').toString().trim().isNotEmpty)
              'province': recordToSave['province'],
            if ((recordToSave['city'] ?? '').toString().trim().isNotEmpty)
              'city': recordToSave['city'],
            if ((recordToSave['venue'] ?? '').toString().trim().isNotEmpty)
              'venue': recordToSave['venue'],
            if (recordToSave['capacity'] is num)
              'capacity': (recordToSave['capacity'] as num).toInt(),
            'entryFeePkr': feePkr,
            'registrationFeeCents': feePkr * 100,
            'registrationStart': normalizedMs['registrationOpensAt'],
            'registrationEnd': normalizedMs['registrationClosesAt'],
            'startDate': normalizedMs['competitionStartAt'],
            'endDate': normalizedMs['finalsAwardsAt'],
            'scheduleMilestones': normalizedMs,
            'weightCategories': recordToSave['weightCategories'],
            'formatCategory': recordToSave['formatCategory'],
            'eliminationSubFormat': recordToSave['eliminationSubFormat'],
            'tableCount': tableCount,
            'tableAssignmentMode': recordToSave['tableAssignmentMode'],
            'tables': syncedTables,
            'assignedRefereeIds': aggregatedRefIds,
            'assignedReferees': aggregatedRefsById.values.toList(),
            'awardsConfig': recordToSave['awardsConfig'],
            'spectatorGateConfig': recordToSave['spectatorGateConfig'],
            'step1Config': <String, dynamic>{
              ...recordToSave,
              'scheduleMilestones': normalizedMs,
            },
          };
          unawaited(
            ref
                .read(tournamentProvider.notifier)
                .patchEvent(eventId: eventId, data: patchData),
          );
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _autoSaveBannerText =
            customBanner ?? 'Saved / Done • Local Draft Protected';
      });
    }
  }

  /// Explicitly releases / schedules the tournament when Card 1 is 100% complete AND the operator clicks "Release / Schedule"
  /// (or saves permitted edits if the tournament is already released).
  Future<void> _handleReleaseTournament(
    Map<String, dynamic> record,
    String operatorId,
  ) async {
    final sourceEventId = (record['id'] ?? '').toString().trim();
    if (sourceEventId.isNotEmpty && _releasingEventIds.contains(sourceEventId)) {
      return;
    }

    final validation = _validateCard1(record);
    if (validation['isComplete'] != true) {
      final firstMissing = ((validation['missing'] as List?)?.firstOrNull ??
              'Please complete all mandatory fields in Stage 01.')
          .toString();
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Complete Stage 01 before releasing: $firstMissing'),
          type: CrystalToastType.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (sourceEventId.isNotEmpty) {
      _releasingEventIds.add(sourceEventId);
    }

    try {
      HapticFeedback.heavyImpact();
      final wasAlreadyReleased = record['isReleased'] == true;
      final isLocalDraftId = sourceEventId.startsWith('draft_') ||
          sourceEventId.startsWith('local_evt_');
      final now = DateTime.now();
      final existingApplied = (record['appliedAthletes'] is List)
          ? (record['appliedAthletes'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];

      final releasedRecord = <String, dynamic>{
        ...record,
        'appliedAthletes': existingApplied,
        'isReleased': true,
        'status': wasAlreadyReleased
            ? ((record['status']?.toString().toUpperCase() == 'DRAFT')
                ? 'REGISTRATION_OPEN'
                : (record['status'] ?? 'REGISTRATION_OPEN'))
            : 'REGISTRATION_OPEN',
        'releasedAt': record['releasedAt'] ?? now.toIso8601String(),
        'syncState': 'SYNCED',
        'updatedAt': now.toIso8601String(),
      };

      // When releasing a brand-new local draft_* ID, defer global store upsert
      // until either the server returns its canonical UUID (replaced atomically)
      // or the offline catch persists the temporary local entry.
      await _autoSaveTournamentRecord(
        releasedRecord,
        operatorId,
        customBanner: wasAlreadyReleased
            ? 'Permitted Edits Saved & Synced • Released Tournament Updated!'
            : 'Released & Scheduled • Stages 02, 03 & 04 Unlocked!',
        skipDefaultQueue: true,
        skipGlobalStoreUpsert: !wasAlreadyReleased && isLocalDraftId,
      );

      final eventId = releasedRecord['id'].toString();
      try {
        final hive = ref.read(hiveStorageProvider);
        final actionType =
            wasAlreadyReleased ? 'UPDATE_RELEASED_TOURNAMENT' : 'RELEASE_TOURNAMENT';
        await hive.enqueueAction(
          actionType: actionType,
          endpoint: '/sync/queue',
          payload: {
            'eventId': eventId,
            'organizerId': operatorId,
            'name': releasedRecord['name'],
            'organizationName': releasedRecord['organizationName'],
            'venue': releasedRecord['venue'],
            'city': releasedRecord['city'],
            'province': releasedRecord['province'],
            'capacity': releasedRecord['capacity'] ?? 64,
            'entryFeePkr': releasedRecord['entryFeePkr'] ?? 0,
            'status': releasedRecord['status'],
            'releasedAt': now.toUtc().toIso8601String(),
          },
          method: 'POST',
          idempotencyKey: 'idem_${actionType.toLowerCase()}_$eventId',
        );
        ref.read(offlineSyncManagerProvider).syncQueue();
      } catch (_) {}

      if (mounted) {
        setState(() {
          _activeView = _OperatorSubView.tournamentHub;
        });
      }

      // Queue/execute server sync in the background without ever blocking UI
      try {
        final feePkr = (releasedRecord['entryFeePkr'] as num?)?.toInt() ?? 0;
        final savedLocalRecord =
            _loadOperatorLocalMap(operatorId)[eventId] ?? releasedRecord;
        final fallbackStart =
            DateTime.tryParse(savedLocalRecord['startDate']?.toString() ?? '') ??
                now.add(const Duration(days: 14));
        final normalizedMs =
            _normalizeScheduleMilestones(savedLocalRecord, fallbackStart);
        final startDt =
            DateTime.tryParse(normalizedMs['competitionStartAt']?.toString() ?? '') ??
                fallbackStart;
        final endDt =
            DateTime.tryParse(normalizedMs['finalsAwardsAt']?.toString() ?? '') ??
                startDt.add(const Duration(hours: 8));
        final regStart =
            DateTime.tryParse(normalizedMs['registrationOpensAt']?.toString() ?? '') ??
                now.subtract(const Duration(minutes: 5));
        final regEnd =
            DateTime.tryParse(normalizedMs['registrationClosesAt']?.toString() ?? '') ??
                startDt.subtract(const Duration(hours: 2));

        final savedTables = savedLocalRecord['tables'] ?? releasedRecord['tables'];
        final savedRefIds =
            savedLocalRecord['assignedRefereeIds'] ?? releasedRecord['assignedRefereeIds'];
        final savedRefObjs =
            savedLocalRecord['assignedReferees'] ?? releasedRecord['assignedReferees'];
        final orgSession = ref.read(organizationSessionProvider);
        final resolvedOrgId =
            (savedLocalRecord['organizationId'] ?? _effectiveOrgId(orgSession) ?? '')
                .toString()
                .trim();

        final step1Payload = <String, dynamic>{
          ...savedLocalRecord,
          'clientDraftId': eventId,
          'idempotencyKey': 'release_$eventId',
          'scheduleMilestones': normalizedMs,
        };

        if (wasAlreadyReleased) {
          await ref.read(tournamentProvider.notifier).patchEvent(
                eventId: eventId,
                data: {
                  'name': savedLocalRecord['name'],
                  if (resolvedOrgId.isNotEmpty) 'organizationId': resolvedOrgId,
                  'province': savedLocalRecord['province'],
                  'city': savedLocalRecord['city'],
                  'venue': savedLocalRecord['venue'],
                  if (savedLocalRecord['latitude'] is num)
                    'latitude': (savedLocalRecord['latitude'] as num).toDouble(),
                  if (savedLocalRecord['longitude'] is num)
                    'longitude': (savedLocalRecord['longitude'] as num).toDouble(),
                  'capacity': savedLocalRecord['capacity'] ?? 64,
                  'registrationFeeCents': feePkr * 100,
                  'registrationStart': regStart.toUtc().toIso8601String(),
                  'registrationEnd': regEnd.toUtc().toIso8601String(),
                  'startDate': startDt.toUtc().toIso8601String(),
                  'endDate': endDt.toUtc().toIso8601String(),
                  'scheduleMilestones': normalizedMs,
                  'weightCategories': savedLocalRecord['weightCategories'],
                  'formatCategory': savedLocalRecord['formatCategory'],
                  'eliminationSubFormat': savedLocalRecord['eliminationSubFormat'],
                  'tableCount': savedLocalRecord['tableCount'] ?? 1,
                  'tableAssignmentMode': savedLocalRecord['tableAssignmentMode'],
                  'tables': savedTables,
                  if (savedRefIds != null) 'assignedRefereeIds': savedRefIds,
                  if (savedRefObjs != null) 'assignedReferees': savedRefObjs,
                  'entryFeePkr': feePkr,
                  'awardsConfig': savedLocalRecord['awardsConfig'],
                  'spectatorGateConfig': savedLocalRecord['spectatorGateConfig'],
                  'step1Config': step1Payload,
                },
              );
        } else {
          final created = await ref.read(tournamentProvider.notifier).createEvent(
                data: {
                  'name': savedLocalRecord['name'],
                  if (resolvedOrgId.isNotEmpty) 'organizationId': resolvedOrgId,
                  'organizationName': savedLocalRecord['organizationName'],
                  'organizerId': operatorId,
                  'idempotencyKey': 'release_$eventId',
                  'province': savedLocalRecord['province'],
                  'city': savedLocalRecord['city'],
                  'venue': savedLocalRecord['venue'],
                  if (savedLocalRecord['latitude'] is num)
                    'latitude': (savedLocalRecord['latitude'] as num).toDouble(),
                  if (savedLocalRecord['longitude'] is num)
                    'longitude': (savedLocalRecord['longitude'] as num).toDouble(),
                  'capacity': savedLocalRecord['capacity'] ?? 64,
                  'registrationFeeCents': feePkr * 100,
                  'registrationStart': regStart.toUtc().toIso8601String(),
                  'registrationEnd': regEnd.toUtc().toIso8601String(),
                  'startDate': startDt.toUtc().toIso8601String(),
                  'endDate': endDt.toUtc().toIso8601String(),
                  'scheduleMilestones': normalizedMs,
                  'status': 'REGISTRATION_OPEN',
                  'weightCategories': savedLocalRecord['weightCategories'],
                  'formatCategory': savedLocalRecord['formatCategory'],
                  'eliminationSubFormat': savedLocalRecord['eliminationSubFormat'],
                  'tableCount': savedLocalRecord['tableCount'] ?? 1,
                  'tableAssignmentMode': savedLocalRecord['tableAssignmentMode'],
                  'tables': savedTables,
                  if (savedRefIds != null) 'assignedRefereeIds': savedRefIds,
                  if (savedRefObjs != null) 'assignedReferees': savedRefObjs,
                  'entryFeePkr': feePkr,
                  'awardsConfig': savedLocalRecord['awardsConfig'],
                  'spectatorGateConfig': savedLocalRecord['spectatorGateConfig'],
                  'step1Config': step1Payload,
                },
                publishImmediately: true,
              );
          final serverId = created['id']?.toString().trim() ?? '';
          if (serverId.isNotEmpty) {
            final mergedWithServer = <String, dynamic>{
              ...savedLocalRecord,
              ...created,
              'id': serverId,
              'scheduleMilestones': created['scheduleMilestones'] is Map
                  ? created['scheduleMilestones']
                  : normalizedMs,
              'tables': _tablesHaveReferees(created['tables'])
                  ? created['tables']
                  : savedTables,
              if (savedRefIds != null)
                'assignedRefereeIds': (created['assignedRefereeIds'] is List &&
                        (created['assignedRefereeIds'] as List).isNotEmpty)
                    ? created['assignedRefereeIds']
                    : savedRefIds,
              if (savedRefObjs != null)
                'assignedReferees': (created['assignedReferees'] is List &&
                        (created['assignedReferees'] as List).isNotEmpty)
                    ? created['assignedReferees']
                    : savedRefObjs,
              'weightCategories': savedLocalRecord['weightCategories'],
              'step1Config': <String, dynamic>{
                ...step1Payload,
                'id': serverId,
              },
            };
            final localMap = _loadOperatorLocalMap(operatorId);
            if (eventId != serverId) {
              localMap.remove(eventId);
            }
            localMap[serverId] = mergedWithServer;
            await _persistOperatorLocalMap(operatorId);
            final hive = ref.read(hiveStorageProvider);
            await TournamentOfflineStore.replaceReleasedTournamentId(
              hive,
              oldId: eventId,
              serverTournament: mergedWithServer,
            );
            if (mounted && _selectedTournamentId == eventId) {
              setState(() {
                _selectedTournamentId = serverId;
              });
            }
          }
        }
      } catch (_) {
        // Offline fallback: persist released record locally so operator retains visibility
        if (!wasAlreadyReleased && isLocalDraftId) {
          try {
            final hive = ref.read(hiveStorageProvider);
            await TournamentOfflineStore.upsertReleasedTournament(
              hive,
              releasedRecord,
            );
          } catch (_) {}
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            duration: const Duration(milliseconds: 1800),
            content: Text(
              wasAlreadyReleased
                  ? 'Tournament updates saved & synced.'
                  : 'Tournament released & live!',
            ),
            type: CrystalToastType.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (sourceEventId.isNotEmpty) {
        _releasingEventIds.remove(sourceEventId);
      }
    }
  }

  Future<void> _confirmDeleteTournament(
    Map<String, dynamic> tournament,
    String operatorId,
  ) async {
    final rawName = (tournament['name'] ?? '').toString().trim();
    final tourneyName = rawName.isEmpty ? 'Untitled Tournament' : rawName;
    final tournamentId = (tournament['id'] ?? '').toString().trim();
    if (tournamentId.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (ctx) {
        final dTokens = ArmSphereThemeTokens.of(ctx);
        return AlertDialog(
          backgroundColor: dTokens.modalSurface,
          elevation: 16,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: dTokens.cardBorder, width: 1.0),
          ),
          title: Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: dTokens.combatCrimson,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Delete Tournament?',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                    color: dTokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Are you sure you want to permanently delete "$tourneyName"?\n\nThis will remove the tournament, its divisions, and bracket records from the system. It will never appear in Discover, Events, or Athlete schedules again. This cannot be undone.',
            style: TextStyle(
              fontSize: 13,
              color: dTokens.textSecondary,
              height: 1.4,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'Cancel',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w700,
                  color: dTokens.textSecondary,
                ),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: dTokens.combatCrimson,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'DELETE PERMANENTLY',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    HapticFeedback.heavyImpact();

    // 1. Remove from all operator local maps in memory and persist
    for (final key in _operatorDraftStore.keys.toList()) {
      _operatorDraftStore[key]?.remove(tournamentId);
      await _persistOperatorLocalMap(key);
    }
    final opMap = _loadOperatorLocalMap(operatorId);
    opMap.remove(tournamentId);
    await _persistOperatorLocalMap(operatorId);

    // 2. Remove from global released store, Hive, and persistent tombstones
    final hive = ref.read(hiveStorageProvider);
    await TournamentOfflineStore.deleteTournament(
      hive: hive,
      tournamentId: tournamentId,
      operatorId: operatorId,
    );

    // 3. Immediately send DELETE to backend repository (with offline fallback)
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      await repo.deleteEvent(eventId: tournamentId);
    } catch (_) {
      try {
        await hive.enqueueAction(
          actionType: 'DELETE_TOURNAMENT',
          endpoint: '/tournaments/events/$tournamentId',
          payload: {
            'id': tournamentId,
            'organizerId': operatorId,
            'deletedAt': DateTime.now().toUtc().toIso8601String(),
          },
          method: 'DELETE',
          idempotencyKey: 'idem_del_tourney_$tournamentId',
        );
        ref.read(offlineSyncManagerProvider).syncQueue();
      } catch (_) {}
    }

    // 4. Invalidate relevant providers
    ref.invalidate(tournamentProvider);

    // 5. Update state and notify operator
    if (mounted) {
      setState(() {
        if (_selectedTournamentId == tournamentId) {
          _selectedTournamentId = null;
          _activeView = _OperatorSubView.mainList;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Tournament "$tourneyName" has been permanently deleted.'),
          type: CrystalToastType.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _formatDateReadable(dynamic dateVal) {
    if (dateVal == null) return 'Schedule TBD';
    try {
      final dt = DateTime.parse(dateVal.toString());
      final months = const [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return '${dt.day} ${months[dt.month - 1]} ${dt.year} • $h:$m';
    } catch (_) {
      return dateVal.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tournamentsAsync = ref.watch(tournamentProvider);
    final authState = ref.watch(authProvider);
    final orgSession = ref.watch(organizationSessionProvider);
    final profile = authState.userProfile ?? {};
    final operatorId = _resolveOperatorId(profile, orgSession);

    if (_lastUserId != operatorId) {
      _lastUserId = operatorId;
      _selectedTournamentId = null;
      _internalActiveView = _OperatorSubView.mainList;
    }

    final operatorName = (_effectiveOrgName(orgSession) ??
            profile['displayName'] ??
            profile['name'] ??
            'Tournament Operator')
        .toString();

    final mergedForHeader = _mergeServerAndLocalTournaments(
      tournamentsAsync.valueOrNull ?? const [],
      operatorId,
      authState,
      profile,
      orgSession,
    );
    final currentTournament = mergedForHeader
            .where((t) => t['id']?.toString() == _selectedTournamentId)
            .firstOrNull ??
        (mergedForHeader.isNotEmpty ? mergedForHeader.first : null);

    final hideMainListAppBar = widget.embeddedInOrganizationDeck &&
        _activeView == _OperatorSubView.mainList;

    return PopScope(
      canPop: _activeView == _OperatorSubView.mainList,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        FocusManager.instance.primaryFocus?.unfocus();
        setState(() {
          if (_activeView == _OperatorSubView.awardsPrizesSubScreen) {
            _activeView = _OperatorSubView.card1BasicDetails;
          } else if (_activeView == _OperatorSubView.card1BasicDetails ||
              _activeView == _OperatorSubView.card2AppliedAthletes ||
              _activeView == _OperatorSubView.card3MatchupsBrackets ||
              _activeView == _OperatorSubView.card4WeighInVerification ||
              _activeView == _OperatorSubView.spectatorEntranceQrGate) {
            _activeView = _OperatorSubView.tournamentHub;
          } else if (_activeView == _OperatorSubView.tournamentHub) {
            _activeView = _OperatorSubView.mainList;
          }
        });
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: MythicBackdropScaffold(
          visualSlot: ArmSphereVisualSlot.organizationArena,
          backdropMode: MythicBackdropMode.ambient,
          enableEmberVignette: true,
          resizeToAvoidBottomInset: true,
          extendBodyBehindAppBar: false,
          safeAreaTop: !hideMainListAppBar,
          safeAreaBottom: false,
          appBar: hideMainListAppBar
              ? null
              : _buildAppBar(
                  context,
                  operatorName,
                  operatorId,
                  profile,
                  currentTournament,
                ),
          body: CrystalVaporDissolve(
            bottomMargin: _activeView == _OperatorSubView.mainList
                ? MainShellScope.dockTopBoundary(context)
                : 0.0,
            child: tournamentsAsync.when(
              loading: () => ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.space16,
                  16,
                  AppTheme.space16,
                  72,
                ),
                itemCount: 3,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: AppTheme.space16),
                itemBuilder: (_, __) => const SkeletonPlaceholder(
                  height: 120,
                  borderRadius: AppTheme.radiusMedium,
                ),
              ),
              error: (error, _) {
                // Offline-first fallback: even if server errors, show local operator tournaments
                final mergedList = _mergeServerAndLocalTournaments(
                  const [],
                  operatorId,
                  authState,
                  profile,
                  orgSession,
                );
                return _buildActiveSubView(
                  context,
                  mergedList,
                  operatorId,
                  profile,
                );
              },
              data: (serverTournaments) {
                final mergedList = _mergeServerAndLocalTournaments(
                  serverTournaments,
                  operatorId,
                  authState,
                  profile,
                  orgSession,
                );
                return _buildActiveSubView(
                  context,
                  mergedList,
                  operatorId,
                  profile,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _mergeServerAndLocalTournaments(
    List<Map<String, dynamic>> serverEvents,
    String operatorId,
    AuthState authState,
    Map<String, dynamic> profile, [
    OrganizationSessionState? orgSession,
  ]) {
    final activeOrgId = orgSession != null
        ? _effectiveOrgId(orgSession)
        : widget.organizationId;
    final activeOrgName = orgSession != null
        ? _effectiveOrgName(orgSession)
        : widget.organizationName;
    final effectiveRole =
        authState.activeRole ?? profile['role']?.toString() ?? 'TOURNAMENT_OPERATOR';

    final permittedServer = serverEvents
        .where((t) {
          final id = (t['id'] ?? '').toString();
          if (TournamentOfflineStore.isTournamentDeleted(id)) return false;
          final status = (t['status'] ?? '').toString().toUpperCase();
          if (status == 'CANCELLED' || status == 'DELETED') return false;
          if (activeOrgId != null && activeOrgId.isNotEmpty) {
            final eventOrgId = (t['organizationId'] ?? '').toString().trim();
            final eventOrganizerId = (t['organizerId'] ?? '').toString().trim();
            final step1Map =
                t['step1Config'] is Map ? t['step1Config'] as Map : null;
            final eventOrgName =
                (t['organizationName'] ?? step1Map?['organizationName'] ?? '')
                    .toString()
                    .trim()
                    .toLowerCase();
            final eventOrgSlug =
                (t['organizationSlug'] ?? '').toString().trim().toLowerCase();
            final sessionSlug =
                (orgSession?.orgSlug ?? '').trim().toLowerCase();
            final currentUserId =
                (profile['id'] ?? profile['userId'] ?? '').toString().trim();
            if (eventOrgId == activeOrgId || eventOrganizerId == activeOrgId) {
              return true;
            }
            if (sessionSlug.isNotEmpty && eventOrgSlug == sessionSlug) {
              return true;
            }
            if (currentUserId.isNotEmpty &&
                eventOrganizerId == currentUserId &&
                eventOrgId.isEmpty) {
              return true;
            }
            if (activeOrgName != null &&
                activeOrgName.isNotEmpty &&
                eventOrgName.isNotEmpty) {
              final normActive = activeOrgName.trim().toLowerCase();
              if (eventOrgName.contains(normActive) ||
                  normActive.contains(eventOrgName)) {
                return true;
              }
            }
            return false;
          }
          return AdminPermissions.canOperateEvent(
            activeRole: effectiveRole,
            userProfile: profile,
            event: t,
          );
        })
        .toList();

    final localMap = _loadOperatorLocalMap(operatorId);
    final combinedById = <String, Map<String, dynamic>>{};

    bool hasAssignedReferees(Map<String, dynamic>? rec) {
      if (rec == null) return false;
      final tables = rec['tables'];
      if (tables is List) {
        for (final t in tables) {
          if (t is Map &&
              t['assignedRefereeIds'] is List &&
              (t['assignedRefereeIds'] as List).isNotEmpty) {
            return true;
          }
        }
      }
      final topIds = rec['assignedRefereeIds'];
      return topIds is List && topIds.isNotEmpty;
    }

    for (final s in permittedServer) {
      final norm = _normalizeTournamentRecord(s, operatorId);
      final id = norm['id'].toString();
      if (!TournamentOfflineStore.isTournamentDeleted(id)) {
        combinedById[id] = norm;
      }
    }

    // Overlay local offline drafts & edits so zero input is ever lost,
    // and sync latest referee match results from TournamentOfflineStore for released events.
    HiveStorage? hive;
    try {
      hive = ref.read(hiveStorageProvider);
    } catch (_) {}

    // Also hydrate any server event from TournamentOfflineStore if server lacked tables/referees/milestones
    for (final entry in combinedById.entries.toList()) {
      final storeCopy = TournamentOfflineStore.getReleasedTournamentById(
        hive: hive,
        tournamentId: entry.key,
      );
      if (storeCopy != null) {
        final needsRefs =
            !hasAssignedReferees(entry.value) && hasAssignedReferees(storeCopy);
        final needsMilestones = entry.value['scheduleMilestones'] is! Map &&
            storeCopy['scheduleMilestones'] is Map;
        if (needsRefs || needsMilestones) {
          combinedById[entry.key] = _normalizeTournamentRecord(
            <String, dynamic>{
              ...entry.value,
              if (needsRefs) ...{
                'tables': storeCopy['tables'],
                if (storeCopy['assignedRefereeIds'] != null)
                  'assignedRefereeIds': storeCopy['assignedRefereeIds'],
                if (storeCopy['assignedReferees'] != null)
                  'assignedReferees': storeCopy['assignedReferees'],
              },
              if (needsMilestones)
                'scheduleMilestones': storeCopy['scheduleMilestones'],
            },
            operatorId,
          );
        }
      }
    }

    final shadowedLocalIds = <String>{};
    final realServerRecords = combinedById.values
        .where((s) {
          final id = (s['id'] ?? '').toString().trim();
          return id.isNotEmpty &&
              !id.startsWith('draft_') &&
              !id.startsWith('local_evt_');
        })
        .toList();

    for (final entry in localMap.entries) {
      if (TournamentOfflineStore.isTournamentDeleted(entry.key)) continue;
      final isTempLocal = entry.key.startsWith('draft_') ||
          entry.key.startsWith('local_evt_');
      var norm = _normalizeTournamentRecord(entry.value, operatorId);
      final id = norm['id']?.toString() ?? entry.key;
      if (TournamentOfflineStore.isTournamentDeleted(id)) continue;
      final status = (norm['status'] ?? '').toString().toUpperCase();
      if (status == 'CANCELLED' || status == 'DELETED') continue;

      if (isTempLocal) {
        final localName = (norm['name'] ?? '').toString().trim().toLowerCase();
        final localOrg = (norm['organizationId'] ?? norm['organizationName'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        final shadowedByServer = realServerRecords.any((srv) {
          final step1 = srv['step1Config'];
          if (step1 is Map &&
              (step1['clientDraftId'] ?? '').toString().trim() == entry.key) {
            return true;
          }
          if (localName.isEmpty) return false;
          final srvName = (srv['name'] ?? '').toString().trim().toLowerCase();
          if (srvName != localName) return false;
          final srvOrg = (srv['organizationId'] ?? srv['organizationName'] ?? '')
              .toString()
              .trim()
              .toLowerCase();
          return localOrg.isEmpty || srvOrg.isEmpty || localOrg == srvOrg;
        });
        if (shadowedByServer) {
          shadowedLocalIds.add(entry.key);
          continue;
        }
      }

      final serverVersion = combinedById[entry.key];
      if (serverVersion != null) {
        final keepLocalRefs = hasAssignedReferees(norm);
        final takeServerRefs = !keepLocalRefs && hasAssignedReferees(serverVersion);
        norm = _normalizeTournamentRecord(
          <String, dynamic>{
            ...serverVersion,
            ...norm,
            if (takeServerRefs) ...{
              'tables': serverVersion['tables'],
              if (serverVersion['assignedRefereeIds'] != null)
                'assignedRefereeIds': serverVersion['assignedRefereeIds'],
              if (serverVersion['assignedReferees'] != null)
                'assignedReferees': serverVersion['assignedReferees'],
            },
            if (serverVersion['appliedAthletes'] is List &&
                (serverVersion['appliedAthletes'] as List).isNotEmpty &&
                (norm['appliedAthletes'] is! List ||
                    (norm['appliedAthletes'] as List).isEmpty))
              'appliedAthletes': serverVersion['appliedAthletes'],
          },
          operatorId,
        );
      }

      if (norm['isReleased'] == true) {
        final storeCopy = TournamentOfflineStore.getReleasedTournamentById(
          hive: hive,
          tournamentId: entry.key,
        );
        if (storeCopy != null) {
          norm = <String, dynamic>{
            ...norm,
            if (storeCopy['card3MatchupsState'] != null)
              'card3MatchupsState': storeCopy['card3MatchupsState'],
            if (storeCopy['appliedAthletes'] != null)
              'appliedAthletes': storeCopy['appliedAthletes'],
            if (storeCopy['matchups'] != null)
              'matchups': storeCopy['matchups'],
            if (!hasAssignedReferees(norm) && hasAssignedReferees(storeCopy)) ...{
              'tables': storeCopy['tables'],
              if (storeCopy['assignedRefereeIds'] != null)
                'assignedRefereeIds': storeCopy['assignedRefereeIds'],
              if (storeCopy['assignedReferees'] != null)
                'assignedReferees': storeCopy['assignedReferees'],
            },
          };
          localMap[entry.key] = norm;
        }
      }
      combinedById[entry.key] = norm;
    }

    if (shadowedLocalIds.isNotEmpty) {
      for (final staleId in shadowedLocalIds) {
        localMap.remove(staleId);
      }
    }

    return combinedById.values
        .where((t) => !TournamentOfflineStore.isTournamentDeleted(t['id']?.toString()))
        .toList();
  }

  Widget _buildSingleBackNavButton(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return IconButton(
      key: const ValueKey('operator_step1_back_button'),
      icon: Icon(
        Icons.arrow_back_ios_new_rounded,
        color: tokens.primaryAccent,
        size: 18,
      ),
      tooltip: 'Back',
      onPressed: () {
        FocusManager.instance.primaryFocus?.unfocus();
        HapticFeedback.selectionClick();
        setState(() {
          if (_activeView == _OperatorSubView.awardsPrizesSubScreen) {
            _activeView = _OperatorSubView.card1BasicDetails;
          } else if (_activeView == _OperatorSubView.card1BasicDetails ||
              _activeView == _OperatorSubView.card2AppliedAthletes ||
              _activeView == _OperatorSubView.card3MatchupsBrackets ||
              _activeView == _OperatorSubView.card4WeighInVerification ||
              _activeView == _OperatorSubView.spectatorEntranceQrGate) {
            _activeView = _OperatorSubView.tournamentHub;
          } else {
            _activeView = _OperatorSubView.mainList;
          }
        });
      },
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    String operatorName,
    String operatorId,
    Map<String, dynamic> profile,
    Map<String, dynamic>? currentTournament,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);

    // Stage 1: ONLY show the back navigation button and the text "Event & Division Setup"
    if (_activeView == _OperatorSubView.card1BasicDetails) {
      return MythicAppBar(
        leading: _buildSingleBackNavButton(context),
        title: HoldToInspectText(
          title: 'Stage 01 Header',
          fullText: 'Event & Division Setup',
          child: Text(
            'Event & Division Setup',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: tokens.textPrimary,
            ),
          ),
        ),
        actions: const [],
      );
    }

    // Stage 1 Awards Sub-Screen: ONLY show back button and "Cash Prize Setup"
    if (_activeView == _OperatorSubView.awardsPrizesSubScreen) {
      return MythicAppBar(
        leading: _buildSingleBackNavButton(context),
        title: HoldToInspectText(
          title: 'Cash Prize Setup',
          fullText: 'Cash Prize Setup (PKR)',
          child: Text(
            'Cash Prize Setup',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: tokens.textPrimary,
            ),
          ),
        ),
        actions: const [],
      );
    }

    // Stage 2: Standard ArmSphere chrome — < (left), crisp title, compact + Add pill (far right)
    if (_activeView == _OperatorSubView.card2AppliedAthletes) {
      return MythicAppBar(
        leading: _buildSingleBackNavButton(context),
        title: HoldToInspectText(
          title: 'Stage 02 Header',
          fullText: 'Athlete Registry',
          child: Text(
            'Athlete Registry',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: tokens.textPrimary,
            ),
          ),
        ),
        actions: [
          if (currentTournament != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: HoldToInspectText(
                  title: 'Add Athlete',
                  fullText: 'Register a new athlete into this tournament',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const ValueKey('card2_register_athlete_button'),
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        HapticFeedback.selectionClick();
                        final currentAthletes =
                            (currentTournament['appliedAthletes'] is List)
                                ? (currentTournament['appliedAthletes'] as List)
                                    .whereType<Map>()
                                    .map((e) => Map<String, dynamic>.from(e))
                                    .toList()
                                : _seedDefaultAppliedAthletes(currentTournament);
                        Card2AppliedAthletesView.showRegisterAthleteModal(
                          context: context,
                          ref: ref,
                          tournament: currentTournament,
                          separatedDivisions:
                              _expandSeparatedDivisions(currentTournament),
                          appliedAthletes: currentAthletes,
                          onUpdateAthletes: (updatedAthletes) async {
                            final updatedTournament = <String, dynamic>{
                              ...currentTournament,
                              'appliedAthletes': updatedAthletes,
                            };
                            await _enqueueAndPersistHubAction(
                              updatedTournament: updatedTournament,
                              operatorId: operatorId,
                              actionType: 'SUBMIT_ATHLETE_APPLICATION',
                              endpoint: '/tournaments/registrations',
                              syncPayload: {
                                'eventId': currentTournament['id'],
                                'athleteCount': updatedAthletes.length,
                              },
                              bannerMessage:
                                  'Saved / Done • Applied Athletes Roster Cached',
                            );
                          },
                        );
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6.5,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              tokens.primaryAccent.withValues(alpha: 0.22),
                              tokens.denseCardSurface,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: tokens.primaryAccent,
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.add_rounded,
                              size: 15,
                              color: tokens.primaryAccent,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Add',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: tokens.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    // Stage 4: ONLY show one back button and the text "Weigh-In Verification"
    if (_activeView == _OperatorSubView.card4WeighInVerification) {
      return MythicAppBar(
        leading: _buildSingleBackNavButton(context),
        title: HoldToInspectText(
          title: 'Stage 04 Header',
          fullText: 'Weigh-In Verification',
          child: Text(
            'Weigh-In Verification',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: tokens.textPrimary,
            ),
          ),
        ),
        actions: const [],
      );
    }

    // Stage 3 & Spectator Gate: Clean single back button + title
    if (_activeView == _OperatorSubView.card3MatchupsBrackets ||
        _activeView == _OperatorSubView.spectatorEntranceQrGate) {
      final titleText = _activeView == _OperatorSubView.card3MatchupsBrackets
          ? 'Matchups & Brackets'
          : 'Spectator & Venue Gate';
      return MythicAppBar(
        leading: _buildSingleBackNavButton(context),
        title: HoldToInspectText(
          title: titleText,
          fullText: titleText,
          child: Text(
            titleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: tokens.textPrimary,
            ),
          ),
        ),
        actions: const [],
      );
    }

    final cleanOperatorName = ArmSphereFormatters.formatOrganizationName(
      operatorName,
      fallback: 'Tournament Operator',
    );
    final isTournamentHub = _activeView == _OperatorSubView.tournamentHub;
    final subtitle = 'ARENA OPERATIONS';
    final tournamentTitle = (currentTournament?['name'] ?? '').toString().trim();
    final headerTitle = (isTournamentHub && tournamentTitle.isNotEmpty)
        ? tournamentTitle
        : cleanOperatorName;

    return MythicAppBar(
      leading: _activeView != _OperatorSubView.mainList
          ? _buildSingleBackNavButton(context)
          : CrystalBackButton.maybeForInnerScreen(context),
      title: HoldToInspectText(
        title: isTournamentHub ? headerTitle : subtitle,
        fullText: isTournamentHub ? headerTitle : '$subtitle\n$headerTitle',
        child: isTournamentHub
            ? Text(
                headerTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: tokens.textPrimary,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tokens.primaryAccent,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10,
                            letterSpacing: 0.9,
                            fontWeight: FontWeight.w800,
                            color: tokens.primaryAccent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    headerTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w900,
                      color: tokens.textPrimary,
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        CrystalIconPillButton(
          icon: Icons.sync_rounded,
          iconColor: tokens.semanticEmerald,
          tooltip: 'Sync Offline Outbox & Refresh',
          onPressed: () {
            try {
              ref.read(offlineSyncManagerProvider).syncQueue();
            } catch (_) {}
            ref.invalidate(tournamentProvider);
          },
        ),
        CrystalIconPillButton(
          icon: Icons.shield_outlined,
          iconColor: tokens.textSecondary,
          tooltip: 'Account Roles',
          onPressed: () => context.push('/settings/roles'),
        ),
        const SizedBox(width: 6),
      ],
    );
  }

  Future<void> _startNewTournamentDraft(
    String operatorId,
    Map<String, dynamic> profile,
  ) async {
    HapticFeedback.mediumImpact();

    final result = await showDialog<Map<String, String>>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (dialogContext) {
        return const _NewTournamentDraftDialog();
      },
    );

    if (result == null || !mounted) return;

    final chosenName = result['name'] ?? '';
    final draft = _createFreshDraft(
      operatorId,
      profile,
      initialName: chosenName,
      initialFormatCategory: '',
      initialEliminationSubFormat: '',
    );
    await _autoSaveTournamentRecord(
      draft,
      operatorId,
      customBanner: 'New Unreleased Draft Created Locally',
    );
    if (!mounted) return;
    setState(() {
      _selectedTournamentId = draft['id'].toString();
      _activeView = _OperatorSubView.tournamentHub;
    });
  }

  Widget _buildActiveSubView(
    BuildContext context,
    List<Map<String, dynamic>> tournaments,
    String operatorId,
    Map<String, dynamic> profile,
  ) {
    if (_activeView == _OperatorSubView.mainList) {
      return _buildOperatorMainScreen(context, tournaments, operatorId, profile);
    }

    final current = tournaments
            .where((t) => t['id']?.toString() == _selectedTournamentId)
            .firstOrNull ??
        (tournaments.isNotEmpty ? tournaments.first : null);

    if (current == null) {
      return _buildOperatorMainScreen(context, tournaments, operatorId, profile);
    }

    if (_activeView == _OperatorSubView.tournamentHub) {
      return _buildTournamentHubScreen(context, current, operatorId);
    }
    if (_activeView == _OperatorSubView.card1BasicDetails) {
      return _Card1BasicDetailsView(
        key: ValueKey('card1_${current['id']}'),
        tournament: current,
        autoSaveBannerText: _autoSaveBannerText,
        validation: _validateCard1(current),
        separatedDivisions: _expandSeparatedDivisions(current),
        onChanged: (updated) => _autoSaveTournamentRecord(updated, operatorId),
        onOpenAwardsSubScreen: () {
          HapticFeedback.selectionClick();
          setState(() => _activeView = _OperatorSubView.awardsPrizesSubScreen);
        },
        onReleaseTournament: () => _handleReleaseTournament(current, operatorId),
        onBackToHub: () {
          HapticFeedback.selectionClick();
          setState(() => _activeView = _OperatorSubView.tournamentHub);
        },
      );
    }
    if (_activeView == _OperatorSubView.awardsPrizesSubScreen) {
      return _AwardsPrizesSubScreenView(
        key: ValueKey('awards_${current['id']}'),
        tournament: current,
        onSaveAwards: (updatedAwards) async {
          final updatedTournament = <String, dynamic>{
            ...current,
            'awardsConfig': {
              ...updatedAwards,
              'isConfigured': true,
            },
          };
          await _autoSaveTournamentRecord(
            updatedTournament,
            operatorId,
            customBanner: 'Cash Prizes Saved (✓) • Draft Protected',
          );
          if (mounted) {
            setState(() => _activeView = _OperatorSubView.card1BasicDetails);
          }
        },
        onCancel: () {
          setState(() => _activeView = _OperatorSubView.card1BasicDetails);
        },
      );
    }

    final currentAthletes = (current['appliedAthletes'] is List)
        ? (current['appliedAthletes'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : _seedDefaultAppliedAthletes(current);

    if (_activeView == _OperatorSubView.card2AppliedAthletes) {
      return Card2AppliedAthletesView(
        key: ValueKey('card2_${current['id']}'),
        tournament: current,
        separatedDivisions: _expandSeparatedDivisions(current),
        appliedAthletes: currentAthletes,
        autoSaveBannerText: _autoSaveBannerText,
        onUpdateAthletes: (updatedAthletes) async {
          final updatedTournament = <String, dynamic>{
            ...current,
            'appliedAthletes': updatedAthletes,
          };
          await _enqueueAndPersistHubAction(
            updatedTournament: updatedTournament,
            operatorId: operatorId,
            actionType: 'SUBMIT_ATHLETE_APPLICATION',
            endpoint: '/tournaments/registrations',
            syncPayload: {
              'eventId': current['id'],
              'athleteCount': updatedAthletes.length,
            },
            bannerMessage: 'Saved / Done • Applied Athletes Roster Cached',
          );
        },
        onOpenWeighInForAthlete: (athleteId) {
          HapticFeedback.selectionClick();
          setState(() {
            _selectedAthleteIdForWeighIn = athleteId;
            _activeView = _OperatorSubView.card4WeighInVerification;
          });
        },
        onBackToHub: () {
          HapticFeedback.selectionClick();
          setState(() => _activeView = _OperatorSubView.tournamentHub);
        },
      );
    }

    if (_activeView == _OperatorSubView.card3MatchupsBrackets) {
      return Card3MatchupsBracketsView(
        key: ValueKey('card3_${current['id']}'),
        tournament: current,
        separatedDivisions: _expandSeparatedDivisions(current),
        appliedAthletes: currentAthletes,
        autoSaveBannerText: _autoSaveBannerText,
        onCommitMatchupsAction: ({
          required updatedMatchupsState,
          required updatedAthletes,
          required actionType,
          required syncPayload,
          required bannerMessage,
        }) async {
          final updatedTournament = <String, dynamic>{
            ...current,
            'card3MatchupsState': updatedMatchupsState,
            'appliedAthletes': updatedAthletes,
          };
          await _enqueueAndPersistHubAction(
            updatedTournament: updatedTournament,
            operatorId: operatorId,
            actionType: actionType,
            endpoint: '/tournaments/matches/result',
            syncPayload: syncPayload,
            bannerMessage: bannerMessage,
          );
        },
        onBackToHub: () {
          HapticFeedback.selectionClick();
          setState(() => _activeView = _OperatorSubView.tournamentHub);
        },
      );
    }

    if (_activeView == _OperatorSubView.card4WeighInVerification) {
      final uuidPattern = RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      );
      return Card4WeighInVerificationView(
        key: ValueKey('card4_${current['id']}_${_selectedAthleteIdForWeighIn ?? "all"}'),
        tournament: current,
        separatedDivisions: _expandSeparatedDivisions(current),
        appliedAthletes: currentAthletes,
        initialSelectedAthleteId: _selectedAthleteIdForWeighIn,
        autoSaveBannerText: _autoSaveBannerText,
        onUpdateAthletes: (updatedAthletes) async {
          final updatedTournament = <String, dynamic>{
            ...current,
            'appliedAthletes': updatedAthletes,
          };
          await _enqueueAndPersistHubAction(
            updatedTournament: updatedTournament,
            operatorId: operatorId,
            actionType: 'VERIFY_WEIGH_IN',
            endpoint: '/tournaments/weighins',
            syncPayload: {
              'eventId': current['id'],
              'verifiedCount': updatedAthletes
                  .where((a) => a['weighInStatus'] == 'VERIFIED')
                  .length,
            },
            bannerMessage: 'Saved / Done • Weigh-In Verified & Saved',
          );
          // Also persist any newly weighed-in registration directly to PostgreSQL
          try {
            final repo = ref.read(tournamentRepositoryProvider);
            for (final updated in updatedAthletes) {
              final regId = (updated['registrationId'] ?? updated['id'] ?? '').toString().trim();
              final wKg = (updated['measuredWeightKg'] as num?)?.toDouble();
              final status = (updated['weighInStatus'] ?? '').toString().toUpperCase();
              if (wKg != null &&
                  wKg > 0 &&
                  (status == 'VERIFIED' || status == 'OVERWEIGHT') &&
                  uuidPattern.hasMatch(regId)) {
                final prev = currentAthletes
                    .where((a) => (a['registrationId'] ?? a['id'] ?? '').toString().trim() == regId)
                    .firstOrNull;
                final prevKg = (prev?['measuredWeightKg'] as num?)?.toDouble();
                final prevStatus = (prev?['weighInStatus'] ?? '').toString().toUpperCase();
                if (prevKg != wKg || prevStatus != status) {
                  unawaited(
                    repo.recordWeighIn(registrationId: regId, weightKg: wKg),
                  );
                }
              }
            }
          } catch (_) {}
        },
        onSwitchCategoryAndPairInMatchups: ({
          required athlete,
          required newWeightLabel,
          required newArm,
          required newCategoryLabel,
          required autoPairInNewCategory,
        }) async {
          final id = athlete['id']?.toString();
          final regId = (athlete['registrationId'] ?? athlete['id'] ?? '').toString().trim();
          final measuredWeight = (athlete['measuredWeightKg'] as num?)?.toDouble();
          final armUpper = newArm.toUpperCase().contains('LEFT') ? 'LEFT' : 'RIGHT';
          final updatedList = currentAthletes.map((a) {
            if (a['id']?.toString() != id) return a;
            return <String, dynamic>{
              ...a,
              'weightClass': newWeightLabel,
              'registeredWeightLabel': newWeightLabel,
              'arm': armUpper,
              'armCode': armUpper,
              'registeredArm': newArm,
              'categoryLabel': newCategoryLabel,
              if (measuredWeight != null) 'measuredWeightKg': measuredWeight,
              'weighInStatus': 'VERIFIED',
              'weighedInAt': DateTime.now().toUtc().toIso8601String(),
              'reassignedFromUnmatch': true,
            };
          }).toList();
          final updatedTournament = <String, dynamic>{
            ...current,
            'appliedAthletes': updatedList,
          };
          await _enqueueAndPersistHubAction(
            updatedTournament: updatedTournament,
            operatorId: operatorId,
            actionType: 'RECLASSIFY_ATHLETE_CATEGORY',
            endpoint: '/tournaments/registrations/reassign',
            syncPayload: {
              'eventId': current['id'],
              'registrationId': regId,
              'newWeightClass': newWeightLabel,
              'newArm': armUpper,
              'newCategoryLabel': newCategoryLabel,
              if (measuredWeight != null) 'measuredWeightKg': measuredWeight,
              'autoPair': autoPairInNewCategory,
            },
            bannerMessage: 'Saved / Done • Division Moved & Weigh-In Verified',
          );
          if (uuidPattern.hasMatch(regId)) {
            try {
              final repo = ref.read(tournamentRepositoryProvider);
              final div = (athlete['division'] ?? 'SENIOR').toString().toUpperCase();
              await repo.reassignRegistration(
                registrationId: regId,
                newDivision: div.isEmpty ? 'SENIOR' : div,
                newWeightClass: newWeightLabel,
                newArm: armUpper,
              );
              if (measuredWeight != null && measuredWeight > 0) {
                await repo.recordWeighIn(
                  registrationId: regId,
                  weightKg: measuredWeight,
                );
              }
            } catch (_) {}
          }
        },
        onBackToHub: () {
          HapticFeedback.selectionClick();
          setState(() => _activeView = _OperatorSubView.tournamentHub);
        },
      );
    }

    if (_activeView == _OperatorSubView.spectatorEntranceQrGate) {
      final spectatorPasses = (current['spectatorPasses'] is List)
          ? (current['spectatorPasses'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];

      return SpectatorEntranceQrGateView(
        key: ValueKey('spectator_gate_${current['id']}'),
        tournament: current,
        appliedAthletes: currentAthletes,
        spectatorPasses: spectatorPasses,
        autoSaveBannerText: _autoSaveBannerText,
        onUpdateSpectatorConfig: ({
          required bool spectatorEnabled,
          required String spectatorMode,
          required int spectatorTicketPricePkr,
          required int athleteGuestPassAllowance,
        }) async {
          final clampedGuests = athleteGuestPassAllowance.clamp(0, 3);
          final existingGate = current['spectatorGateConfig'] is Map
              ? Map<String, dynamic>.from(current['spectatorGateConfig'] as Map)
              : <String, dynamic>{};
          final nextGate = <String, dynamic>{
            ...existingGate,
            'spectatorEnabled': spectatorEnabled,
            'spectatorAccessMode': spectatorMode,
            'spectatorFeePkr': spectatorTicketPricePkr,
            'allowedGuestsPerAthlete': clampedGuests,
          };
          final existingStep1 = current['step1Config'] is Map
              ? Map<String, dynamic>.from(current['step1Config'] as Map)
              : <String, dynamic>{};
          final nextStep1 = <String, dynamic>{
            ...existingStep1,
            'spectatorGateConfig': nextGate,
            'maxGuestsPerAthlete': clampedGuests,
            'athleteGuestPassAllowance': clampedGuests,
            'spectatorEnabled': spectatorEnabled,
            'spectatorMode': spectatorMode,
            'spectatorTicketPricePkr': spectatorTicketPricePkr,
          };
          final updatedTournament = <String, dynamic>{
            ...current,
            'spectatorEnabled': spectatorEnabled,
            'spectatorMode': spectatorMode,
            'spectatorTicketPricePkr': spectatorTicketPricePkr,
            'athleteGuestPassAllowance': clampedGuests,
            'maxGuestsPerAthlete': clampedGuests,
            'spectatorGateConfig': nextGate,
            'step1Config': nextStep1,
          };
          await _enqueueAndPersistHubAction(
            updatedTournament: updatedTournament,
            operatorId: operatorId,
            actionType: 'UPDATE_SPECTATOR_CONFIG',
            endpoint: '/tournaments/spectator-config',
            syncPayload: {
              'eventId': current['id'],
              'spectatorEnabled': spectatorEnabled,
              'spectatorMode': spectatorMode,
              'spectatorAccessMode': spectatorMode,
              'spectatorTicketPricePkr': spectatorTicketPricePkr,
              'spectatorFeePkr': spectatorTicketPricePkr,
              'athleteGuestPassAllowance': clampedGuests,
              'allowedGuestsPerAthlete': clampedGuests,
              'maxGuestsPerAthlete': clampedGuests,
            },
            bannerMessage: 'Saved / Done • Spectator Gate Rules Synced',
          );
          final serverEventId =
              (current['serverId'] ?? current['id'] ?? '').toString().trim();
          final isUuid = RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
          ).hasMatch(serverEventId);
          if (isUuid) {
            unawaited(() async {
              await ref.read(tournamentProvider.notifier).patchEvent(
                eventId: serverEventId,
                data: {
                  'spectatorGateConfig': nextGate,
                  'maxGuestsPerAthlete': clampedGuests,
                  'athleteGuestPassAllowance': clampedGuests,
                  'spectatorEnabled': spectatorEnabled,
                  'spectatorMode': spectatorMode,
                  'spectatorTicketPricePkr': spectatorTicketPricePkr,
                  'step1Config': nextStep1,
                },
              );
              ref.invalidate(eventDetailProvider(serverEventId));
            }());
          }
        },
        onUpdateSpectatorPasses: (updatedPasses) async {
          final updatedTournament = <String, dynamic>{
            ...current,
            'spectatorPasses': updatedPasses,
          };
          await _enqueueAndPersistHubAction(
            updatedTournament: updatedTournament,
            operatorId: operatorId,
            actionType: 'UPDATE_SPECTATOR_PASSES',
            endpoint: '/tournaments/spectator-passes',
            syncPayload: {
              'eventId': current['id'],
              'passCount': updatedPasses.length,
            },
            bannerMessage: 'Saved / Done • Spectator Pass Recorded',
          );
        },
        onUpdateAthletes: (updatedAthletes) async {
          final updatedTournament = <String, dynamic>{
            ...current,
            'appliedAthletes': updatedAthletes,
          };
          await _enqueueAndPersistHubAction(
            updatedTournament: updatedTournament,
            operatorId: operatorId,
            actionType: 'UPDATE_ATHLETES_GUEST_COUNT',
            endpoint: '/tournaments/registrations',
            syncPayload: {
              'eventId': current['id'],
              'athleteCount': updatedAthletes.length,
            },
            bannerMessage: 'Saved / Done • Guest Entitlement Updated',
          );
        },
        onBackToHub: () {
          HapticFeedback.selectionClick();
          setState(() => _activeView = _OperatorSubView.tournamentHub);
        },
      );
    }

    return _buildOperatorMainScreen(context, tournaments, operatorId, profile);
  }

  // ===========================================================================
  // 1. OPERATOR MAIN SCREEN (Forged Crystal Event Banners & Zero Clutter)
  // ===========================================================================
  Widget _buildOperatorMainScreen(
    BuildContext context,
    List<Map<String, dynamic>> tournaments,
    String operatorId,
    Map<String, dynamic> profile,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final upcomingAndDrafts = <Map<String, dynamic>>[];
    final completedList = <Map<String, dynamic>>[];

    for (final t in tournaments) {
      final status = (t['status'] ?? 'DRAFT').toString().toUpperCase();
      if (status == 'COMPLETED') {
        completedList.add(t);
      } else {
        upcomingAndDrafts.add(t);
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.space16,
        10,
        AppTheme.space16,
        74,
      ),
      children: [
        // Prominent Forged 24k Gold & Crimson-Obsidian Crystal Button
        _ForgedGoldCrystalButton(
          key: const ValueKey('operator_create_tournament_button'),
          label: 'CREATE TOURNAMENT',
          icon: Icons.add_circle_outline_rounded,
          height: 54,
          onTap: () => _startNewTournamentDraft(operatorId, profile),
        ),
        const SizedBox(height: 22),

        if (tournaments.isEmpty) ...[
          AppEmptyState(
            icon: Icons.emoji_events_outlined,
            title: 'No Tournaments Created Yet',
            subtitle: 'Tap "Create Tournament" above to initialize an event deck.',
            bannerAsset: ArmSphereAssets.cardStandbyTable,
            bannerAlignment: Alignment.centerRight,
            ctaLabel: 'Create Tournament',
            onCtaTap: () => _startNewTournamentDraft(operatorId, profile),
          ),
          const SizedBox(height: 20),
        ],

        // TOP LIST: UPCOMING & ACTIVE
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'UPCOMING & ACTIVE',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.0,
                color: tokens.primaryAccent,
              ),
            ),
            StatusChip(
              label: '${upcomingAndDrafts.length}',
              type: StatusType.warning,
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (upcomingAndDrafts.isEmpty)
          ElevatedActionCard(
            padding: const EdgeInsets.all(AppTheme.space16),
            child: Text(
              'No active tournaments. Tap "Create Tournament" above.',
              style: TextStyle(fontSize: 12.5, color: tokens.textSecondary),
            ),
          )
        else
          for (final item in upcomingAndDrafts) ...[
            _buildTournamentListCard(context, item, isCompleted: false),
            const SizedBox(height: 12),
          ],

        const SizedBox(height: 20),

        // BOTTOM LIST: COMPLETED ARCHIVE
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'COMPLETED ARCHIVE',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.0,
                color: tokens.textSecondary,
              ),
            ),
            StatusChip(
              label: '${completedList.length}',
              type: StatusType.neutral,
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (completedList.isEmpty)
          ElevatedActionCard(
            padding: const EdgeInsets.all(AppTheme.space16),
            child: Text(
              'No completed tournaments in archive.',
              style: TextStyle(fontSize: 12.5, color: tokens.textMuted),
            ),
          )
        else
          for (final item in completedList) ...[
            _buildTournamentListCard(context, item, isCompleted: true),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _buildTournamentListCard(
    BuildContext context,
    Map<String, dynamic> t, {
    required bool isCompleted,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final operatorId = (t['organizerId'] ?? '').toString().trim().isNotEmpty
        ? t['organizerId'].toString().trim()
        : _resolveOperatorId(ref.read(authProvider).userProfile ?? const {});
    final isReleased = t['isReleased'] == true;
    final validation = _validateCard1(t);
    final isCard1Complete = validation['isComplete'] == true;
    final doneCount = validation['doneCount'] as int;
    final totalCount = validation['totalCount'] as int;
    final displayName = (t['name']?.toString().trim().isNotEmpty == true)
        ? t['name'].toString()
        : 'Untitled Tournament Draft';

    final appliedCount = (t['appliedAthletes'] is List)
        ? (t['appliedAthletes'] as List).length
        : 0;
    final cityText = (t['city'] ?? '').toString().trim();
    final provinceText = (t['province'] ?? '').toString().trim();
    final locationSummary = [cityText, provinceText]
        .where((s) => s.isNotEmpty)
        .join(', ');
    final locationLabel =
        locationSummary.isNotEmpty ? locationSummary : 'Venue & City Pending';
    final dateText = _formatDateReadable(t['startDate']).split(' • ').first;

    final String rawStatus = (t['status'] ?? '').toString().trim().toUpperCase();
    final String canonicalStatus = isCompleted
        ? 'COMPLETED'
        : (isReleased
            ? ((rawStatus.isEmpty ||
                    rawStatus == 'DRAFT' ||
                    rawStatus == 'UNRELEASED')
                ? 'PUBLISHED'
                : rawStatus)
            : 'DRAFT');
    final String badgeLabel = resolveEventStatusStyle(
      canonicalStatus,
      registrationOpen: t['registrationOpen'] as bool?,
      tokens: tokens,
    ).label;
    final String stagesText = (isReleased && isCard1Complete)
        ? '4/4 Stages Unlocked'
        : '1/4 Stages Unlocked • $doneCount/$totalCount Ready';

    return HoldToInspectText(
      title: displayName,
      fullText:
          '$displayName\nStatus: $badgeLabel\nLocation: $locationLabel\nDate: $dateText\nAthletes: $appliedCount\nProgress: $stagesText',
      child: ElevatedActionCard(
        padding: const EdgeInsets.all(AppTheme.space16),
        borderColor: isCompleted
            ? tokens.cardBorder
            : (isReleased
                ? tokens.semanticEmerald.withValues(alpha: 0.65)
                : tokens.primaryAccent.withValues(alpha: 0.65)),
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          HapticFeedback.selectionClick();
          setState(() {
            _selectedTournamentId = t['id'].toString();
            _activeView = _OperatorSubView.tournamentHub;
          });
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Status pill + delete action
            Row(
              children: [
                Flexible(
                  child: EventStatusBadge(
                    status: canonicalStatus,
                    registrationOpen: t['registrationOpen'] as bool?,
                    compact: true,
                  ),
                ),
                const Spacer(),
                IconButton(
                  key: ValueKey('delete_tournament_${t['id']}'),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 19,
                    color: tokens.combatCrimson,
                  ),
                  tooltip: 'Delete Tournament',
                  onPressed: () => _confirmDeleteTournament(t, operatorId),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Row 2: Full untruncated 2-line event title
            Text(
              displayName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 18,
                fontWeight: FontWeight.w900,
                height: 1.18,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 10),

            // Row 3: Compact metadata pills
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _buildTelemetryMiniPill(
                  icon: Icons.location_on_outlined,
                  label: locationLabel,
                  color: tokens.textSecondary,
                ),
                _buildTelemetryMiniPill(
                  icon: Icons.calendar_today_outlined,
                  label: dateText,
                  color: tokens.textSecondary,
                ),
                _buildTelemetryMiniPill(
                  icon: Icons.groups_2_outlined,
                  label: '$appliedCount Athletes',
                  color: tokens.combatSteelBlue,
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Row 4: Stages progress + solid Champagne Gold Manage Hub CTA
            Row(
              children: [
                Expanded(
                  child: Text(
                    stagesText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontMono,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isCompleted
                          ? [
                              tokens.cardSurface,
                              tokens.recessedSurface,
                            ]
                          : [
                              tokens.primaryAccentLight,
                              tokens.primaryAccent,
                            ],
                    ),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isCompleted
                          ? tokens.cardBorder
                          : tokens.primaryAccentLight.withValues(alpha: 0.75),
                    ),
                    boxShadow: isCompleted
                        ? null
                        : [
                            BoxShadow(
                              color: tokens.primaryAccent.withValues(alpha: 0.25),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                  ),
                  child: Text(
                    'Manage Hub →',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: isCompleted
                          ? tokens.textPrimary
                          : const Color(0xFF14110B),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // 2. TOURNAMENT HUB SCREEN (Visual Telemetry Bento Cards)
  // ===========================================================================
  Widget _buildTournamentHubScreen(
    BuildContext context,
    Map<String, dynamic> tournament,
    String operatorId,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final validation = _validateCard1(tournament);
    final isCard1Complete = validation['isComplete'] == true;
    final statusUpper = (tournament['status'] ?? 'DRAFT').toString().toUpperCase();
    final isReleased = tournament['isReleased'] == true ||
        (statusUpper != 'DRAFT' && statusUpper != 'UNRELEASED');
    // Strict Released-Tournament Unlock Invariant: once released, Stages 02-04 NEVER re-lock.
    final areCards2To4Unlocked = isReleased;
    final doneCount = validation['doneCount'] as int;
    final totalCount = validation['totalCount'] as int;
    final divisionsCount = _expandSeparatedDivisions(tournament).length;
    final tableCount = ((tournament['tableCount'] as num?)?.toInt() ?? 1).clamp(1, 12);

    final shortFormatLabel = _formatSummaryLabel(tournament);

    final feePkr = tournament['entryFeePkr'];
    final shortFeeLabel =
        (tournament['entryFeeConfigured'] == true && feePkr != null)
            ? '$feePkr PKR'
            : '0 PKR';

    final displayName = (tournament['name']?.toString().trim().isNotEmpty == true)
        ? tournament['name'].toString()
        : 'Untitled Tournament Draft';
    final venueName = (tournament['venue'] ?? '').toString().trim();
    final cityName = (tournament['city'] ?? '').toString().trim();
    final venueCitySummary = [venueName, cityName]
        .where((s) => s.isNotEmpty)
        .join(', ');
    final venueCityLabel =
        venueCitySummary.isNotEmpty ? venueCitySummary : 'Venue & City Pending';
    final dateShort = _formatDateReadable(tournament['startDate']);

    final appliedAthletes = (tournament['appliedAthletes'] is List)
        ? (tournament['appliedAthletes'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : _seedDefaultAppliedAthletes(tournament);
    final verifiedWeighInCount = appliedAthletes
        .where((a) => (a['weighInStatus'] ?? '').toString().toUpperCase() == 'VERIFIED')
        .length;
    final pendingWeighInCount =
        (appliedAthletes.length - verifiedWeighInCount).clamp(0, appliedAthletes.length);

    int? topElo;
    for (final a in appliedAthletes) {
      final rawElo = a['elo'] ?? a['eloRating'];
      final int? elo = rawElo is num
          ? rawElo.toInt()
          : int.tryParse(rawElo?.toString() ?? '');
      if (elo != null && elo > 0 && (topElo == null || elo > topElo)) {
        topElo = elo;
      }
    }

    final hubGate = tournament['spectatorGateConfig'] is Map
        ? Map<String, dynamic>.from(tournament['spectatorGateConfig'] as Map)
        : (tournament['step1Config'] is Map &&
                (tournament['step1Config'] as Map)['spectatorGateConfig']
                    is Map)
            ? Map<String, dynamic>.from(
                (tournament['step1Config'] as Map)['spectatorGateConfig']
                    as Map)
            : const <String, dynamic>{};
    final gateMode = (hubGate['spectatorAccessMode'] ??
            tournament['spectatorMode'] ??
            'FREE')
        .toString()
        .toUpperCase();
    final maxGuestsInt = ((hubGate['allowedGuestsPerAthlete'] ??
                tournament['maxGuestsPerAthlete'] ??
                tournament['athleteGuestPassAllowance'])
            as num?)
        ?.toInt() ??
        2;
    final maxGuests = maxGuestsInt.clamp(0, 3).toString();
    final hubBadgeStatus = isReleased
        ? ((statusUpper.isEmpty ||
                statusUpper == 'DRAFT' ||
                statusUpper == 'UNRELEASED')
            ? 'PUBLISHED'
            : statusUpper)
        : 'DRAFT';

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.space16,
        10,
        AppTheme.space16,
        36,
      ),
      children: [
        // Compact Tournament Summary Header Card
        HoldToInspectText(
          title: displayName,
          fullText: '$displayName\nVenue: $venueCityLabel\nSchedule: $dateShort',
          child: ElevatedActionCard(
            padding: const EdgeInsets.all(AppTheme.space16),
            borderColor: isReleased
                ? tokens.semanticEmerald.withValues(alpha: 0.65)
                : tokens.primaryAccent.withValues(alpha: 0.65),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    EventStatusBadge(
                      status: hubBadgeStatus,
                      registrationOpen: tournament['registrationOpen'] as bool?,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 14,
                      color: tokens.primaryAccent,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        venueCityLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 13,
                      color: tokens.primaryAccent,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        dateShort,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (!isReleased) ...[
                  const SizedBox(height: 12),
                  _ForgedGoldCrystalButton(
                    key: const ValueKey('hub_release_schedule_button'),
                    label: isCard1Complete
                        ? 'Release Tournament'
                        : '$doneCount/$totalCount Ready • Missing Info',
                    icon: isCard1Complete
                        ? Icons.rocket_launch_rounded
                        : Icons.lock_clock_outlined,
                    height: 52,
                    isDimmed: !isCard1Complete,
                    onTap: () => _handleReleaseTournament(tournament, operatorId),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        Text(
          '4 OPERATIONAL STAGES',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 11.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.0,
            color: tokens.primaryAccent,
          ),
        ),
        const SizedBox(height: 10),

        // STAGE 01: EVENT & DIVISION SETUP
        _buildHubDashboardCardButton(
          key: const ValueKey('hub_card_1_basic_details'),
          stageTag: 'STAGE 01',
          title: 'Event & Division Setup',
          statusPillText: isCard1Complete ? 'READY ✓' : '$doneCount/$totalCount READY',
          accentColor: isReleased
              ? tokens.semanticEmerald
              : (isCard1Complete ? tokens.primaryAccent : tokens.semanticAmber),
          icon: Icons.tune_rounded,
          isLocked: false,
          telemetryPills: [
            '$divisionsCount Divisions',
            shortFormatLabel,
            '$tableCount ${tableCount == 1 ? 'Table' : 'Tables'}',
            shortFeeLabel,
          ],
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _activeView = _OperatorSubView.card1BasicDetails);
          },
        ),
        const SizedBox(height: 12),

        // STAGE 02: REGISTERED ATHLETES
        _buildHubDashboardCardButton(
          key: const ValueKey('hub_card_2_applied_athletes'),
          stageTag: 'STAGE 02',
          title: 'Registered Athletes',
          statusPillText: areCards2To4Unlocked
              ? (appliedAthletes.isEmpty ? '0 REGISTERED' : '${appliedAthletes.length} APPLIED')
              : 'LOCKED',
          accentColor: areCards2To4Unlocked
              ? tokens.combatSteelBlue
              : tokens.textMuted,
          icon: Icons.groups_2_outlined,
          isLocked: !areCards2To4Unlocked,
          telemetryPills: [
            '${appliedAthletes.length} Athletes',
            '$divisionsCount Categories',
            if (appliedAthletes.isNotEmpty && topElo != null) 'Top ELO $topElo',
          ],
          onTap: () {
            if (!areCards2To4Unlocked) {
              _showLockedCardToast();
              return;
            }
            HapticFeedback.selectionClick();
            setState(() => _activeView = _OperatorSubView.card2AppliedAthletes);
          },
        ),
        const SizedBox(height: 12),

        // STAGE 03: MATCHUPS & BRACKETS
        _buildHubDashboardCardButton(
          key: const ValueKey('hub_card_3_matchups_brackets'),
          stageTag: 'STAGE 03',
          title: 'Matchups & Brackets',
          statusPillText: areCards2To4Unlocked ? 'ACTIVE' : 'LOCKED',
          accentColor:
              areCards2To4Unlocked ? tokens.primaryAccent : tokens.textMuted,
          icon: Icons.account_tree_outlined,
          isLocked: !areCards2To4Unlocked,
          telemetryPills: [
            shortFormatLabel,
            '$tableCount ${tableCount == 1 ? 'Table' : 'Tables'}',
            'Auto-BYE',
          ],
          onTap: () {
            if (!areCards2To4Unlocked) {
              _showLockedCardToast();
              return;
            }
            HapticFeedback.selectionClick();
            setState(() => _activeView = _OperatorSubView.card3MatchupsBrackets);
          },
        ),
        const SizedBox(height: 12),

        // STAGE 04: WEIGH-IN VERIFICATION
        _buildHubDashboardCardButton(
          key: const ValueKey('hub_card_4_weigh_in'),
          stageTag: 'STAGE 04',
          title: 'Weigh-In Verification',
          statusPillText: areCards2To4Unlocked ? 'SCALE READY' : 'LOCKED',
          accentColor: areCards2To4Unlocked
              ? tokens.semanticEmerald
              : tokens.textMuted,
          icon: Icons.scale_outlined,
          isLocked: !areCards2To4Unlocked,
          telemetryPills: [
            '$verifiedWeighInCount Verified',
            '$pendingWeighInCount Pending',
            'QR Ready',
          ],
          onTap: () {
            if (!areCards2To4Unlocked) {
              _showLockedCardToast();
              return;
            }
            HapticFeedback.selectionClick();
            setState(() {
              _selectedAthleteIdForWeighIn = null;
              _activeView = _OperatorSubView.card4WeighInVerification;
            });
          },
        ),
        const SizedBox(height: 18),

        Text(
          'VENUE ACCESS & SPECTATOR GATE',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 11.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.0,
            color: tokens.combatSteelBlue,
          ),
        ),
        const SizedBox(height: 10),

        // VENUE GATE: SPECTATOR & GATE QR
        _buildHubDashboardCardButton(
          key: const ValueKey('hub_spectator_entrance_qr_gate_card'),
          stageTag: 'VENUE GATE',
          title: 'Spectator & Gate QR',
          statusPillText: '$gateMode • $maxGuests GUESTS',
          accentColor: tokens.combatSteelBlue,
          icon: Icons.qr_code_scanner_rounded,
          isLocked: false,
          telemetryPills: [
            gateMode == 'FREE' ? 'Free Entry' : 'Paid Pass',
            'Max $maxGuests Guests',
            'Gate Scanner',
          ],
          onTap: () {
            HapticFeedback.selectionClick();
            setState(
                () => _activeView = _OperatorSubView.spectatorEntranceQrGate);
          },
        ),
        const SizedBox(height: 24),
        Center(
          child: TextButton.icon(
            key: const ValueKey('delete_tournament_hub_btn'),
            style: TextButton.styleFrom(
              foregroundColor: tokens.combatCrimson,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: tokens.combatCrimson.withValues(alpha: 0.5),
                  width: 1.0,
                ),
              ),
            ),
            onPressed: () => _confirmDeleteTournament(tournament, operatorId),
            icon: Icon(
              Icons.delete_forever_rounded,
              size: 18,
              color: tokens.combatCrimson,
            ),
            label: Text(
              'DELETE TOURNAMENT',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w900,
                fontSize: 12,
                color: tokens.combatCrimson,
                letterSpacing: 0.8,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  void _showLockedCardToast() {
    HapticFeedback.vibrate();
    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: const Text(
          'Stage Locked: Complete all mandatory details in Stage 01 AND click "Release & Publish Tournament" first.',
        ),
        type: CrystalToastType.warning,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _buildHubDashboardCardButton({
    required Key key,
    required String stageTag,
    required String title,
    required String statusPillText,
    required Color accentColor,
    required IconData icon,
    required bool isLocked,
    required List<String> telemetryPills,
    required VoidCallback onTap,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final effectiveColor = isLocked ? tokens.textMuted : accentColor;
    return HoldToInspectText(
      title: '$stageTag • $title',
      fullText:
          '$stageTag: $title ($statusPillText)\nDetails: ${telemetryPills.join(" • ")}',
      child: Opacity(
        opacity: isLocked ? 0.65 : 1.0,
        child: ElevatedActionCard(
          key: key,
          padding: const EdgeInsets.all(AppTheme.space16),
          borderColor: isLocked
              ? tokens.cardBorder
              : accentColor.withValues(alpha: 0.65),
          onTap: onTap,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Left: 48x48 Forged Crystal Icon Box
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      effectiveColor.withValues(alpha: 0.22),
                      tokens.denseCardSurface,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: isLocked
                        ? tokens.cardBorder
                        : effectiveColor.withValues(alpha: 0.85),
                    width: 1.35,
                  ),
                ),
                child: Center(
                  child: Icon(
                    isLocked ? Icons.lock_outline_rounded : icon,
                    color: effectiveColor,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Center (Expanded): 3-Row Telemetry Layout
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Row 1: Stage tag + short status pill
                    Row(
                      children: [
                        Text(
                          stageTag,
                          style: TextStyle(
                            fontFamily: AppTheme.fontMono,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                            color: effectiveColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: effectiveColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: effectiveColor.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Text(
                              statusPillText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontMono,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: effectiveColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),

                    // Row 2: Bold 17sp title
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Row 3: 3 to 4 crisp scannable mini-pills
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final pill in telemetryPills)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.recessedSurface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: tokens.cardBorder,
                              ),
                            ),
                            child: Text(
                              pill,
                              style: TextStyle(
                                fontFamily: AppTheme.fontMono,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              // Right (width: 28px): Dedicated column for chevron or lock icon
              SizedBox(
                width: 28,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Icon(
                    isLocked
                        ? Icons.lock_rounded
                        : Icons.arrow_forward_ios_rounded,
                    size: 16,
                    color: effectiveColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTelemetryMiniPill({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return HoldToInspectText(
      title: 'Tournament Detail',
      fullText: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: tokens.recessedSurface,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: tokens.cardBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.5, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: AppTheme.fontMono,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Self-contained New Tournament Draft name dialog. Owns its [TextEditingController]
/// lifecycle so the field is only disposed after the dialog route fully unmounts.
class _NewTournamentDraftDialog extends StatefulWidget {
  const _NewTournamentDraftDialog();

  @override
  State<_NewTournamentDraftDialog> createState() =>
      _NewTournamentDraftDialogState();
}

class _NewTournamentDraftDialogState extends State<_NewTournamentDraftDialog> {
  final TextEditingController _nameController = TextEditingController();
  String? _nameError;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dTokens = ArmSphereThemeTokens.of(context);
    return AlertDialog(
      backgroundColor: dTokens.modalSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        side: BorderSide(color: dTokens.cardBorder),
      ),
      title: Row(
        children: [
          Icon(
            Icons.emoji_events_rounded,
            color: dTokens.primaryAccent,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'New Tournament Draft',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: dTokens.textPure,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter a tournament name to start Stage 01 setup.',
              style: TextStyle(
                fontSize: 12.5,
                color: dTokens.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: dTokens.textPure),
              decoration: InputDecoration(
                labelText: 'Tournament Name *',
                hintText: 'e.g. Punjab Open Armwrestling Cup',
                errorText: _nameError,
              ),
              onChanged: (_) {
                if (_nameError != null) {
                  setState(() => _nameError = null);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: TextStyle(color: dTokens.textSecondary),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: dTokens.primaryAccent,
            foregroundColor: dTokens.isLight ? Colors.white : Colors.black,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () {
            final entered = _nameController.text.trim();
            if (entered.length < 3) {
              setState(() {
                _nameError = 'Enter at least 3 characters';
              });
              return;
            }
            Navigator.of(context).pop({'name': entered});
          },
          child: const Text('Create Draft'),
        ),
      ],
    );
  }
}

// =============================================================================
// REUSABLE FORGED CHAMPAGNE GOLD CRYSTAL BUTTON
// =============================================================================
class _ForgedGoldCrystalButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final double height;
  final bool isDimmed;

  const _ForgedGoldCrystalButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.height = 54,
    this.isDimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return HoldToInspectText(
      title: 'Action Button',
      fullText: label,
      child: Opacity(
        opacity: isDimmed ? 0.72 : 1.0,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: double.infinity,
              height: height,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    tokens.primaryAccent.withValues(alpha: 0.25),
                    tokens.primaryAccent.withValues(alpha: 0.10),
                    tokens.denseCardSurface,
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: tokens.primaryAccent,
                  width: 1.4,
                ),
                boxShadow: [
                  BoxShadow(
                    color: tokens.primaryAccent.withValues(alpha: 0.18),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 20,
                        color: tokens.primaryAccent,
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.7,
                            color: tokens.textPure,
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
      ),
    );
  }
}

// =============================================================================
// 3. CARD 1 — EVENT & DIVISION SETUP (Quick-Jump Bar & Tactile Controls)
// =============================================================================
class _Card1BasicDetailsView extends ConsumerStatefulWidget {
  final Map<String, dynamic> tournament;
  final String autoSaveBannerText;
  final Map<String, dynamic> validation;
  final List<Map<String, String>> separatedDivisions;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final VoidCallback onOpenAwardsSubScreen;
  final VoidCallback onReleaseTournament;
  final VoidCallback onBackToHub;

  const _Card1BasicDetailsView({
    super.key,
    required this.tournament,
    required this.autoSaveBannerText,
    required this.validation,
    required this.separatedDivisions,
    required this.onChanged,
    required this.onOpenAwardsSubScreen,
    required this.onReleaseTournament,
    required this.onBackToHub,
  });

  @override
  ConsumerState<_Card1BasicDetailsView> createState() => _Card1BasicDetailsViewState();
}

class _Card1BasicDetailsViewState extends ConsumerState<_Card1BasicDetailsView> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _orgCtrl;
  late final TextEditingController _venueCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _maxAthletesCtrl;
  late final TextEditingController _entryFeeCtrl;
  late final TextEditingController _customWeightCtrl;

  // Per-table referee search state with live 300ms debounced database search
  final Map<int, TextEditingController> _refSearchCtrls = {};
  final Set<int> _openRefereeSearchTables = <int>{};
  Timer? _refSearchDebounceTimer;
  bool _isSearchingReferees = false;
  List<Map<String, String>> _dynamicRefereeSearchResults = [];

  bool _hasUnsavedChanges = false;
  final List<GlobalKey> _stepKeys = List.generate(8, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: (widget.tournament['name'] ?? '').toString(),
    );
    _orgCtrl = TextEditingController(
      text: ArmSphereFormatters.formatOrganizationName(
        widget.tournament['organizationName']?.toString(),
        fallback: '',
      ),
    );
    _venueCtrl = TextEditingController(
      text: (widget.tournament['venue'] ?? '').toString(),
    );
    _cityCtrl = TextEditingController(
      text: (widget.tournament['city'] ?? '').toString(),
    );
    _maxAthletesCtrl = TextEditingController(
      text: ((widget.tournament['capacity'] as num?)?.toInt() ?? 64).toString(),
    );
    final fee = widget.tournament['entryFeePkr'];
    _entryFeeCtrl = TextEditingController(
      text: (widget.tournament['entryFeeConfigured'] == true && fee != null)
          ? fee.toString()
          : '',
    );
    _customWeightCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _refSearchDebounceTimer?.cancel();
    _nameCtrl.dispose();
    _orgCtrl.dispose();
    _venueCtrl.dispose();
    _cityCtrl.dispose();
    _maxAthletesCtrl.dispose();
    _entryFeeCtrl.dispose();
    _customWeightCtrl.dispose();
    for (final ctrl in _refSearchCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _onRefereeSearchChanged(String query) {
    _refSearchDebounceTimer?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _isSearchingReferees = false;
        _dynamicRefereeSearchResults = [];
      });
      return;
    }
    setState(() {
      _isSearchingReferees = true;
    });
    _refSearchDebounceTimer = Timer(const Duration(milliseconds: 300), () async {
      try {
        final repo = ref.read(athleteRepositoryProvider);
        final results = await repo.searchAthletes(trimmed);
        if (!mounted) return;
        final list = <Map<String, String>>[];
        for (final r in results) {
          final id = (r['id'] ?? r['userId'] ?? r['athleteId'] ?? '').toString().trim();
          final name = (r['displayName'] ?? r['fullName'] ?? r['name'] ?? '').toString().trim();
          if (id.isEmpty || name.isEmpty) continue;
          final club = (r['clubName'] ?? r['club'] ?? r['city'] ?? 'ArmSphere Official').toString().trim();
          final rawElo = r['eloRating'] ?? r['elo'];
          final elo = rawElo != null ? rawElo.toString().trim() : '';
          list.add({
            'id': id,
            'name': name,
            'club': club,
            'elo': elo,
            'badge': 'Athlete & Certified Referee • $club',
          });
        }
        setState(() {
          _dynamicRefereeSearchResults = list;
          _isSearchingReferees = false;
        });
      } catch (_) {
        if (mounted) {
          setState(() {
            _isSearchingReferees = false;
          });
        }
      }
    });
  }

  TextEditingController _refSearchControllerFor(int tableIndex) {
    return _refSearchCtrls.putIfAbsent(
      tableIndex,
      () => TextEditingController(),
    );
  }

  void _emitPatch(Map<String, dynamic> patch) {
    if (mounted && !_hasUnsavedChanges) {
      setState(() => _hasUnsavedChanges = true);
    } else {
      _hasUnsavedChanges = true;
    }
    final next = <String, dynamic>{
      ...widget.tournament,
      ...patch,
    };
    widget.onChanged(next);
  }

  void _scrollToSection(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    final ctx = _stepKeys[index].currentContext;
    if (ctx != null) {
      final reduceMotion =
          MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      Scrollable.ensureVisible(
        ctx,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Widget _wrapOpaquePickerTheme(BuildContext context, Widget? child) {
    final base = Theme.of(context);
    final tokens = ArmSphereThemeTokens.of(context);
    return Theme(
      data: base.copyWith(
        colorScheme: base.colorScheme.copyWith(
          surface: tokens.modalSurface,
          onSurface: tokens.textPure,
          primary: tokens.primaryAccent,
          onPrimary: tokens.isLight ? Colors.white : Colors.black,
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: tokens.modalSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: BorderSide(color: tokens.cardBorder),
          ),
        ),
      ),
      child: child ?? const SizedBox.shrink(),
    );
  }

  Future<DateTime?> _showG6DateTimePicker({
    required DateTime initial,
    required String helpText,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final now = DateTime.now();
    final first = DateTime(now.year - 1, 1, 1);
    final last = DateTime(now.year + 3, 12, 31);
    final safeInitial = initial.isBefore(first)
        ? first
        : (initial.isAfter(last) ? last : initial);
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: first,
      lastDate: last,
      helpText: helpText,
      builder: _wrapOpaquePickerTheme,
    );
    if (pickedDate == null || !mounted) return null;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: helpText,
      builder: _wrapOpaquePickerTheme,
    );
    return DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime?.hour ?? initial.hour,
      pickedTime?.minute ?? initial.minute,
    );
  }

  Future<TimeOfDay?> _showG6TimePicker({
    required TimeOfDay initial,
    required String helpText,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    return showTimePicker(
      context: context,
      initialTime: initial,
      helpText: helpText,
      builder: _wrapOpaquePickerTheme,
    );
  }

  TimeOfDay _parseHmTime(String? raw, TimeOfDay fallback) {
    final s = (raw ?? '').trim();
    final parts = s.split(':');
    if (parts.length == 2) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60) {
        return TimeOfDay(hour: h, minute: m);
      }
    }
    return fallback;
  }

  String _formatHm24(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _formatCompact12Hour(TimeOfDay t) {
    final h12 = t.hour == 0 ? 12 : (t.hour > 12 ? t.hour - 12 : t.hour);
    final mm = t.minute.toString().padLeft(2, '0');
    final suffix = t.hour >= 12 ? 'PM' : 'AM';
    return '$h12:$mm $suffix';
  }

  DateTime _toPkt(DateTime dt) =>
      dt.isUtc ? dt.add(const Duration(hours: 5)) : dt;

  String _formatMilestoneDate(DateTime dt) {
    final pkt = _toPkt(dt);
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[pkt.month - 1]} ${pkt.day}, ${pkt.year}';
  }

  Map<String, dynamic> _currentMilestones() {
    final startDt =
        DateTime.tryParse(widget.tournament['startDate']?.toString() ?? '') ??
            DateTime.now().add(const Duration(days: 14));
    return _normalizeScheduleMilestones(widget.tournament, startDt);
  }

  void _updateMilestoneField(Map<String, dynamic> milestonePatch) {
    final nextMs = <String, dynamic>{
      ..._currentMilestones(),
      ...milestonePatch,
    };
    _emitPatch({
      'scheduleMilestones': nextMs,
      'registrationStart': nextMs['registrationOpensAt'],
      'registrationEnd': nextMs['registrationClosesAt'],
      if (milestonePatch.containsKey('competitionStartAt'))
        'startDate': nextMs['competitionStartAt'],
      if (milestonePatch.containsKey('finalsAwardsAt'))
        'endDate': nextMs['finalsAwardsAt'],
    });
  }

  Future<void> _pickScheduleDateTime() async {
    final initial =
        DateTime.tryParse(widget.tournament['startDate']?.toString() ?? '') ??
            DateTime.now().add(const Duration(days: 14));
    final dt = await _showG6DateTimePicker(
      initial: initial,
      helpText: 'EVENT DATE & START TIME',
    );
    if (dt == null || !mounted) return;
    final currentMs = _currentMilestones();
    final defaultsForNewDate = _buildDefaultScheduleMilestones(dt);
    final existingRegOpens =
        DateTime.tryParse(currentMs['registrationOpensAt']?.toString() ?? '');
    final newRegCloses =
        DateTime.tryParse(defaultsForNewDate['registrationClosesAt'].toString())!;
    final safeRegOpens =
        (existingRegOpens != null && existingRegOpens.isBefore(newRegCloses))
            ? existingRegOpens.toIso8601String()
            : defaultsForNewDate['registrationOpensAt'];
    final syncedMilestones = <String, dynamic>{
      ...currentMs,
      'registrationOpensAt': safeRegOpens,
      'registrationClosesAt': defaultsForNewDate['registrationClosesAt'],
      'weighInDate': defaultsForNewDate['weighInDate'],
      'competitionStartAt': dt.toIso8601String(),
      'finalsAwardsAt': defaultsForNewDate['finalsAwardsAt'],
    };
    _emitPatch({
      'startDate': dt.toIso8601String(),
      'endDate': syncedMilestones['finalsAwardsAt'],
      'registrationStart': syncedMilestones['registrationOpensAt'],
      'registrationEnd': syncedMilestones['registrationClosesAt'],
      'scheduleMilestones': syncedMilestones,
    });
  }

  /// Builds the searchable pool of athletes who are certified referees in our data,
  /// querying the real database dynamically and including applied athlete-referees.
  List<Map<String, String>> _buildAthleteRefereePool() {
    final byId = <String, Map<String, String>>{};

    // 0. Seed from already-persisted hydrated referees on this tournament/tables
    void ingestSavedRef(Map rawRef) {
      final id = (rawRef['id'] ?? '').toString().trim();
      if (id.isEmpty) return;
      final name = (rawRef['fullName'] ?? rawRef['name'] ?? '').toString().trim();
      final city = (rawRef['city'] ?? rawRef['club'] ?? '').toString().trim();
      final eloRaw = rawRef['elo'] ?? rawRef['rightArmElo'] ?? rawRef['eloRating'];
      final eloStr = eloRaw != null ? eloRaw.toString() : '';
      byId[id] = {
        'id': id,
        'name': name.isNotEmpty ? name : id,
        'club': city.isNotEmpty ? city : 'Certified Referee',
        if (eloStr.isNotEmpty) 'elo': eloStr,
        'badge': city.isNotEmpty ? 'Certified Referee • $city' : 'Certified Referee',
      };
    }

    if (widget.tournament['assignedReferees'] is List) {
      for (final raw in (widget.tournament['assignedReferees'] as List).whereType<Map>()) {
        ingestSavedRef(raw);
      }
    }
    if (widget.tournament['tables'] is List) {
      for (final tbl in (widget.tournament['tables'] as List).whereType<Map>()) {
        if (tbl['assignedReferees'] is List) {
          for (final raw in (tbl['assignedReferees'] as List).whereType<Map>()) {
            ingestSavedRef(raw);
          }
        }
        final ids = tbl['assignedRefereeIds'];
        final names = tbl['assignedRefereeNames'];
        if (ids is List && names is List) {
          for (int i = 0; i < ids.length; i++) {
            final rid = ids[i]?.toString().trim() ?? '';
            final rname = i < names.length ? (names[i]?.toString().trim() ?? '') : '';
            if (rid.isNotEmpty && !byId.containsKey(rid) && rname.isNotEmpty && rname != rid) {
              byId[rid] = {
                'id': rid,
                'name': rname,
                'club': 'Certified Referee',
                'badge': 'Certified Referee',
              };
            }
          }
        }
      }
    }

    // 1. Dynamic search results from database
    for (final r in _dynamicRefereeSearchResults) {
      final id = (r['id'] ?? '').trim();
      if (id.isNotEmpty) {
        byId[id] = Map<String, String>.from(r);
      }
    }

    final applied = (widget.tournament['appliedAthletes'] is List)
        ? (widget.tournament['appliedAthletes'] as List).whereType<Map>()
        : const <Map>[];
    for (final raw in applied) {
      final isRef = raw['isReferee'] == true ||
          raw['role']?.toString().toUpperCase() == 'REFEREE';
      if (!isRef) continue;
      final id = (raw['athleteId'] ?? raw['id'] ?? '').toString().trim();
      final name = (raw['athleteName'] ?? raw['name'] ?? '').toString().trim();
      if (id.isEmpty || name.isEmpty) continue;
      final club = (raw['clubName'] ?? raw['club'] ?? '').toString().trim();
      final rawElo = raw['eloRating'] ?? raw['elo'];
      final eloStr = rawElo != null ? rawElo.toString() : '';
      byId[id] = {
        'id': id,
        'name': name,
        'club': club.isNotEmpty ? club : 'Independent',
        if (eloStr.isNotEmpty) 'elo': eloStr,
        'badge': club.isNotEmpty
            ? 'Athlete & Certified Referee • $club'
            : 'Athlete & Certified Referee',
      };
    }

    return byId.values.toList();
  }

  Map<String, String> _resolveRefereeById(
    String refId,
    List<Map<String, String>> pool,
  ) {
    final found = pool.where((r) => r['id'] == refId).firstOrNull;
    if (found != null) return found;
    return {
      'id': refId,
      'name': refId.replaceAll('ref-pk-', 'Official #').replaceAll('ath-pk-', 'Athlete #'),
      'club': 'Certified Referee',
      'badge': 'Certified Referee',
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final t = widget.tournament;
    final v = widget.validation;
    final isComplete = v['isComplete'] == true;
    final isReleased = t['isReleased'] == true;
    final weightCategories = (t['weightCategories'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        <Map<String, dynamic>>[];
    final formatCat = (t['formatCategory'] ?? '').toString();
    final elimSub = (t['eliminationSubFormat'] ?? '').toString();
    final int tableCount =
        ((t['tableCount'] as num?)?.toInt() ?? 1).clamp(1, 12);
    final assignMode = (t['tableAssignmentMode'] ?? '').toString();
    final tables = (t['tables'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        <Map<String, dynamic>>[];
    final awardsConfig = t['awardsConfig'] is Map
        ? Map<String, dynamic>.from(t['awardsConfig'] as Map)
        : <String, dynamic>{};
    final isAwardsConfigured = v['awardsValid'] == true;

    final stepPills = <(String, bool, String)>[
      ('1. Info', v['basicValid'] == true, '01. Event & Venue Information'),
      ('2. Schedule', v['scheduleValid'] == true, '02. Event Schedule & Milestones (5 Dates)'),
      ('3. Divisions', v['weightsValid'] == true, '03. Weight Categories & Arm Divisions'),
      ('4. Format', v['formatValid'] == true, '04. Match Format & Bracket System'),
      ('5. Tables', v['tablesValid'] == true, '05. Arena Tables & Queue Mode'),
      ('6. Referees', v['refereesValid'] == true, '06. Certified Athlete-Referees (Min 2 per Table)'),
      ('7. Entry Fee', v['entryFeeValid'] == true, '07. Entry / Application Fee (PKR)'),
      ('8. Cash Prizes', isAwardsConfigured, '08. Cash Prizes (PKR)'),
    ];

    final rawTiers = (awardsConfig['tiers'] is List)
        ? (awardsConfig['tiers'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];
    final int p1 = (rawTiers.isNotEmpty
            ? (rawTiers[0]['cashAmountPkr'] as num?)?.toInt()
            : null) ??
        25000;
    final int p2 = (rawTiers.length > 1
            ? (rawTiers[1]['cashAmountPkr'] as num?)?.toInt()
            : null) ??
        15000;
    final int p3 = (rawTiers.length > 2
            ? (rawTiers[2]['cashAmountPkr'] as num?)?.toInt()
            : null) ??
        7500;

    // Default weights that can be quickly restored if deleted
    final existingLabelsUpper = weightCategories
        .map((c) => (c['label'] ?? '').toString().trim().toUpperCase())
        .toSet();
    final missingDefaultWeights = const ['70 KG', '80 KG', '90 KG', 'OPEN']
        .where((w) => !existingLabelsUpper.contains(w))
        .toList();

    return Column(
      children: [
        // Horizontal 8-Step Quick-Jump Bar
        Container(
          padding: const EdgeInsets.fromLTRB(
            AppTheme.space16,
            8,
            AppTheme.space16,
            10,
          ),
          decoration: BoxDecoration(
            color: tokens.appBarSurface,
            border: Border(
              bottom: BorderSide(color: tokens.cardBorder),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (int i = 0; i < stepPills.length; i++) ...[
                  HoldToInspectText(
                    title: stepPills[i].$1,
                    fullText:
                        '${stepPills[i].$3} — ${stepPills[i].$2 ? "Ready ✓" : "Required"}',
                    child: GestureDetector(
                      onTap: () => _scrollToSection(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: stepPills[i].$2
                                ? [
                                    tokens.semanticEmerald
                                        .withValues(alpha: 0.22),
                                    tokens.denseCardSurface,
                                  ]
                                : [
                                    tokens.primaryAccent
                                        .withValues(alpha: 0.16),
                                    tokens.denseCardSurface,
                                  ],
                          ),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: stepPills[i].$2
                                ? tokens.semanticEmerald
                                    .withValues(alpha: 0.65)
                                : tokens.primaryAccent.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          '${stepPills[i].$1} ${stepPills[i].$2 ? "✓" : "•"}',
                          style: TextStyle(
                            fontFamily: AppTheme.fontMono,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: stepPills[i].$2
                                ? tokens.semanticEmerald
                                : tokens.primaryAccent,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (i < stepPills.length - 1) const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ),

        // Scrollable 8-Section Setup Form
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(
              AppTheme.space16,
              14,
              AppTheme.space16,
              32,
            ),
            children: [
              // SECTION 1: EVENT & VENUE INFO
              Container(
                key: _stepKeys[0],
                child: _buildSectionCard(
                  stepLabel: '01. EVENT BASICS',
                  isValid: v['basicValid'] == true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        scrollPadding: const EdgeInsets.only(bottom: 80),
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        style: TextStyle(
                          fontSize: 14.5,
                          color: tokens.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Event Name *',
                          hintText: 'e.g. Punjab National Open Championship',
                          prefixIcon:
                              Icon(Icons.emoji_events_outlined, size: 18),
                        ),
                        onChanged: (val) => _emitPatch({'name': val}),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _orgCtrl,
                        minLines: 1,
                        maxLines: 2,
                        scrollPadding: const EdgeInsets.only(bottom: 80),
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          color: tokens.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Organization *',
                          hintText: 'e.g. Regional Armwrestling League',
                          prefixIcon: Icon(Icons.shield_outlined, size: 18),
                        ),
                        onChanged: (val) => _emitPatch({
                          'organizationName':
                              ArmSphereFormatters.formatOrganizationName(
                            val,
                            fallback: val,
                          ),
                        }),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              dropdownColor: tokens.modalSurface,
                              borderRadius: BorderRadius.circular(14),
                              elevation: 16,
                              iconEnabledColor: tokens.primaryAccent,
                              initialValue:
                                  _kPakistanProvinces.contains(t['province'])
                                      ? t['province'].toString()
                                      : null,
                              hint: Text(
                                'Select Province',
                                style: TextStyle(
                                  color: tokens.textMuted,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              style: TextStyle(
                                fontFamily: AppTheme.fontBody,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.textPrimary,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Province *',
                                filled: true,
                                fillColor: tokens.recessedSurface,
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: tokens.primaryAccent
                                        .withValues(alpha: 0.35),
                                    width: 1.1,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: tokens.primaryAccent,
                                    width: 1.6,
                                  ),
                                ),
                              ),
                              selectedItemBuilder: (context) => [
                                for (final p in _kPakistanProvinces)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      p,
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                  ),
                              ],
                              items: [
                                for (int idx = 0;
                                    idx < _kPakistanProvinces.length;
                                    idx++)
                                  DropdownMenuItem(
                                    value: _kPakistanProvinces[idx],
                                    child: Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        border: idx <
                                                _kPakistanProvinces.length - 1
                                            ? Border(
                                                bottom: BorderSide(
                                                  color: tokens.cardBorder
                                                      .withValues(alpha: 0.55),
                                                  width: 0.8,
                                                ),
                                              )
                                            : null,
                                      ),
                                      child: Text(
                                        _kPakistanProvinces[idx],
                                        style: TextStyle(
                                          color: tokens.textPrimary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14.0,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                              onChanged: (val) {
                                FocusManager.instance.primaryFocus?.unfocus();
                                if (val != null) _emitPatch({'province': val});
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _cityCtrl,
                              scrollPadding: const EdgeInsets.only(bottom: 80),
                              onTapOutside: (_) =>
                                  FocusManager.instance.primaryFocus?.unfocus(),
                              style: TextStyle(
                                fontSize: 14.5,
                                color: tokens.textPrimary,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'City *',
                                hintText: 'Enter City',
                              ),
                              onChanged: (val) => _emitPatch({'city': val}),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _venueCtrl,
                        scrollPadding: const EdgeInsets.only(bottom: 80),
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        style: TextStyle(
                          fontSize: 14.5,
                          color: tokens.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Venue Location *',
                          hintText: 'Enter Venue',
                          prefixIcon:
                              Icon(Icons.location_on_outlined, size: 18),
                        ),
                        onChanged: (val) => _emitPatch({'venue': val}),
                      ),
                      const SizedBox(height: 10),
                      Builder(
                        builder: (context) {
                          final geoCheck =
                              ArmSphereMapConfig.evaluateLocationMismatch(
                            expectedCity: _cityCtrl.text,
                            expectedProvince: t['province']?.toString(),
                            resolvedCity:
                                (t['pinnedCity'] ?? t['city'])?.toString(),
                            resolvedProvince:
                                (t['pinnedProvince'] ?? t['province'])
                                    ?.toString(),
                            latitude: (t['latitude'] as num?)?.toDouble(),
                            longitude: (t['longitude'] as num?)?.toDouble(),
                          );
                          final String? mismatchNotice = geoCheck.hasPinMismatch
                              ? geoCheck.detail
                              : (geoCheck.hasCityProvinceConflict
                                  ? '${geoCheck.detail} Tap to update pin or adjust province.'
                                  : null);
                          return ArmSphereLocationFieldCard(
                            title: 'Pin Exact Arena Coordinates',
                            subtitle:
                                'Drop a 2D map pin to auto-fill city, province, venue address & Radar tournament marker',
                            latitude: (t['latitude'] as num?)?.toDouble(),
                            longitude: (t['longitude'] as num?)?.toDouble(),
                            resolvedAddress: t['resolvedAddress']?.toString() ??
                                t['venue']?.toString(),
                            mismatchWarning: mismatchNotice,
                            onPickLocation: () async {
                              FocusManager.instance.primaryFocus?.unfocus();
                              final picked = await ArmSphereLocationPicker.show(
                                context,
                                title: 'Pin Tournament Venue',
                                initialLatitude:
                                    (t['latitude'] as num?)?.toDouble(),
                                initialLongitude:
                                    (t['longitude'] as num?)?.toDouble(),
                                initialLabel: t['venue']?.toString(),
                                expectedCity: _cityCtrl.text.trim(),
                                expectedProvince: t['province']?.toString(),
                              );
                              if (picked == null || !mounted) return;
                              final canonicalProv =
                                  ArmSphereMapConfig.normalizeProvince(
                                picked.province,
                                fallbackCity: picked.city,
                              );
                              String mappedProv = _kPakistanProvinces.first;
                              if (canonicalProv == 'Khyber Pakhtunkhwa') {
                                mappedProv = 'KPK';
                              } else if (canonicalProv ==
                                  'Islamabad Capital Territory') {
                                mappedProv = 'Islamabad';
                              } else if (_kPakistanProvinces
                                  .contains(canonicalProv)) {
                                mappedProv = canonicalProv;
                              }
                              final shouldUpdateRegion =
                                  picked.adoptPinnedRegion ||
                                      _cityCtrl.text.trim().isEmpty;
                              if (shouldUpdateRegion &&
                                  picked.city.trim().isNotEmpty) {
                                _cityCtrl.text = picked.city.trim();
                              }
                              if (picked.formattedAddress.trim().isNotEmpty &&
                                  (_venueCtrl.text.trim().isEmpty ||
                                      picked.adoptPinnedRegion)) {
                                _venueCtrl.text =
                                    picked.formattedAddress.trim();
                              }
                              _emitPatch({
                                if (shouldUpdateRegion) 'province': mappedProv,
                                if (shouldUpdateRegion &&
                                    picked.city.trim().isNotEmpty)
                                  'city': picked.city.trim(),
                                if (picked.formattedAddress.trim().isNotEmpty &&
                                    (_venueCtrl.text.trim().isEmpty ||
                                        picked.adoptPinnedRegion))
                                  'venue': picked.formattedAddress.trim(),
                                'pinnedCity': picked.city.trim(),
                                'pinnedProvince': mappedProv,
                                'latitude': picked.latitude,
                                'longitude': picked.longitude,
                                'resolvedAddress': picked.formattedAddress,
                              });
                            },
                            onClear: () {
                              _emitPatch({
                                'latitude': null,
                                'longitude': null,
                                'resolvedAddress': null,
                                'pinnedCity': null,
                                'pinnedProvince': null,
                              });
                            },
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      // Competition Start is edited once in 02. EVENT SCHEDULE & MILESTONES (PKT source of truth).
                      Row(
                        children: [
                          Expanded(
                            child: HoldToInspectText(
                              title: 'Maximum Athletes Capacity',
                              fullText:
                                  'Max Athletes Capacity: ${_maxAthletesCtrl.text}',
                              child: TextField(
                                controller: _maxAthletesCtrl,
                                scrollPadding: const EdgeInsets.only(bottom: 80),
                                onTapOutside: (_) => FocusManager
                                    .instance.primaryFocus
                                    ?.unfocus(),
                                keyboardType: TextInputType.number,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  color: tokens.textPrimary,
                                ),
                                decoration: const InputDecoration(
                                  labelText: 'Max Athletes *',
                                  isDense: true,
                                ),
                                onChanged: (val) {
                                  final parsed = int.tryParse(val.trim()) ?? 0;
                                  _emitPatch({'capacity': parsed});
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // SECTION 2: EVENT SCHEDULE & MILESTONES (5 Official Timeline Milestones)
              Container(
                key: _stepKeys[1],
                child: _buildScheduleMilestonesSection(
                  isValid: v['scheduleValid'] == true,
                ),
              ),
              const SizedBox(height: 14),

              // SECTION 3: WEIGHT CATEGORIES & ARM DIVISION (With Cross ✕ Delete Button)
              Container(
                key: _stepKeys[2],
                child: _buildSectionCard(
                  stepLabel: '03. DIVISIONS',
                  isValid: v['weightsValid'] == true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (weightCategories.isEmpty)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: tokens.cardSurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: tokens.primaryAccent.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Text(
                            'All weight categories were removed. Add a custom weight or tap a preset below.',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.semanticAmber,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      for (int idx = 0;
                          idx < weightCategories.length;
                          idx++) ...[
                        _buildWeightCategoryRow(weightCategories, idx),
                        const SizedBox(height: 8),
                      ],
                      if (missingDefaultWeights.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final presetLabel in missingDefaultWeights)
                              ActionChip(
                                avatar: Icon(
                                  Icons.add_rounded,
                                  size: 14,
                                  color: tokens.primaryAccent,
                                ),
                                label: Text(
                                  presetLabel,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontMono,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  final updated = [
                                    ...weightCategories,
                                    {
                                      'id':
                                          'wc_${presetLabel.toLowerCase().replaceAll(" ", "_")}_${DateTime.now().millisecondsSinceEpoch}',
                                      'label': presetLabel,
                                      'enabled': true,
                                      'arm': 'BOTH',
                                    },
                                  ];
                                  _emitPatch({'weightCategories': updated});
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _customWeightCtrl,
                              scrollPadding: const EdgeInsets.only(bottom: 80),
                              onTapOutside: (_) =>
                                  FocusManager.instance.primaryFocus?.unfocus(),
                              style: TextStyle(
                                fontSize: 14,
                                color: tokens.textPrimary,
                              ),
                              decoration: const InputDecoration(
                                hintText: 'Add Weight (e.g. 65 kg, 100+ kg)',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 44,
                            child: OutlinedButton.icon(
                              onPressed: () {
                                FocusManager.instance.primaryFocus?.unfocus();
                                final rawInput = _customWeightCtrl.text.trim();
                                if (rawInput.isEmpty) return;
                                final normalizedLabel =
                                    _TournamentOperatorDashboardScreenState
                                        ._normalizeWeightUnitLabel(rawInput);
                                final updated = [
                                  ...weightCategories,
                                  {
                                    'id':
                                        'wc_${DateTime.now().millisecondsSinceEpoch}',
                                    'label': normalizedLabel,
                                    'enabled': true,
                                    'arm': 'BOTH',
                                  },
                                ];
                                _customWeightCtrl.clear();
                                _emitPatch({'weightCategories': updated});
                              },
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('ADD'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // SECTION 4: MATCH FORMAT (2x2 Visual Bracket Grid)
              Container(
                key: _stepKeys[3],
                child: _buildSectionCard(
                  stepLabel: '04. MATCH FORMAT',
                  isValid: v['formatValid'] == true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _buildSelectableFormatTile(
                              title: 'SUPERFIGHTS',
                              subtitle: 'Single Bouts / Vendetta',
                              selected: formatCat == 'SUPERFIGHTS',
                              onTap: () => _emitPatch({
                                'formatCategory': 'SUPERFIGHTS',
                                'eliminationSubFormat': '',
                              }),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildSelectableFormatTile(
                              title: 'ELIMINATION',
                              subtitle: 'Tournament Bracket',
                              selected: formatCat == 'ELIMINATION',
                              onTap: () => _emitPatch({
                                'formatCategory': 'ELIMINATION',
                                'eliminationSubFormat': elimSub.isNotEmpty
                                    ? elimSub
                                    : 'DOUBLE_ELIMINATION',
                              }),
                            ),
                          ),
                        ],
                      ),
                      if (formatCat == 'ELIMINATION') ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _buildBracketGridCard(
                                codeBadge: '1L',
                                title: 'Single Elimination',
                                subtitle: '1 Loss Knockout',
                                selected: elimSub == 'SINGLE_ELIMINATION',
                                onTap: () => _emitPatch({
                                  'formatCategory': 'ELIMINATION',
                                  'eliminationSubFormat': 'SINGLE_ELIMINATION',
                                }),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _buildBracketGridCard(
                                codeBadge: '2L',
                                title: 'Double Elimination',
                                subtitle: '2 Losses to Eliminate',
                                selected: elimSub == 'DOUBLE_ELIMINATION',
                                onTap: () => _emitPatch({
                                  'formatCategory': 'ELIMINATION',
                                  'eliminationSubFormat': 'DOUBLE_ELIMINATION',
                                }),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _buildBracketGridCard(
                                codeBadge: '3L',
                                title: 'Triple Elimination',
                                subtitle: '3 Losses to Eliminate',
                                selected: elimSub == 'THREE_LOSS_ELIMINATION',
                                onTap: () => _emitPatch({
                                  'formatCategory': 'ELIMINATION',
                                  'eliminationSubFormat':
                                      'THREE_LOSS_ELIMINATION',
                                }),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _buildBracketGridCard(
                                codeBadge: '∞',
                                title: 'Last Standing',
                                subtitle: 'Undefeated Survival',
                                selected: elimSub == 'LAST_ONE_STANDING',
                                onTap: () => _emitPatch({
                                  'formatCategory': 'ELIMINATION',
                                  'eliminationSubFormat': 'LAST_ONE_STANDING',
                                }),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // SECTION 5: ARENA TABLES & QUEUE MODE
              Container(
                key: _stepKeys[4],
                child: _buildSectionCard(
                  stepLabel: '05. ARENA TABLES',
                  isValid: v['tablesValid'] == true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.cardSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'ACTIVE ARENA TABLES',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                                color: tokens.textPrimary,
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  onPressed: tableCount > 1
                                      ? () => _emitPatch({
                                            'tableCount': tableCount - 1,
                                            if (tableCount - 1 == 1)
                                              'tableAssignmentMode':
                                                  'SINGLE_TABLE_DEFAULT',
                                          })
                                      : null,
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                  child: Text(
                                    '$tableCount ${tableCount == 1 ? "TABLE" : "TABLES"}',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontMono,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w900,
                                      color: tokens.primaryAccent,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: tableCount < 10
                                      ? () => _emitPatch({
                                            'tableCount': tableCount + 1,
                                            if (assignMode ==
                                                'SINGLE_TABLE_DEFAULT')
                                              'tableAssignmentMode': '',
                                          })
                                      : null,
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (tableCount > 1) ...[
                        const SizedBox(height: 10),
                        for (final mode in const [
                          (
                            'CATEGORY_BY_TABLE',
                            'Category-by-Table',
                            'Dedicated weight classes per table'
                          ),
                          (
                            'RANDOM_BY_APP',
                            'Random Distribution',
                            'Balanced automatic table assignment'
                          ),
                          (
                            'DYNAMIC_FREE_TABLE_QUEUE',
                            'Dynamic Free-Table Queue',
                            'Next ready bout auto-assigns to freed table'
                          ),
                        ]) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _buildSelectableFormatTile(
                              title: mode.$2,
                              subtitle: mode.$3,
                              selected: assignMode == mode.$1,
                              onTap: () =>
                                  _emitPatch({'tableAssignmentMode': mode.$1}),
                            ),
                          ),
                        ],
                        if (assignMode == 'CATEGORY_BY_TABLE') ...[
                          const SizedBox(height: 4),
                          for (int ti = 0; ti < tables.length; ti++) ...[
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: tokens.recessedSurface,
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: tokens.cardBorder),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${tables[ti]['tableName']} Divisions',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.primaryAccent,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final div
                                          in widget.separatedDivisions)
                                        FilterChip(
                                          label: Text(
                                            div['label']!,
                                            style:
                                                const TextStyle(fontSize: 10.5),
                                          ),
                                          selected: ((tables[ti][
                                                      'assignedCategoryDivisionIds']
                                                  as List?) ??
                                              const [])
                                              .contains(div['divisionId']),
                                          onSelected: (sel) {
                                            final nextTables = tables
                                                .map((e) =>
                                                    Map<String, dynamic>.from(
                                                        e))
                                                .toList();
                                            final currentIds =
                                                List<String>.from(
                                              (nextTables[ti][
                                                          'assignedCategoryDivisionIds']
                                                      as List?) ??
                                                  const [],
                                            );
                                            if (sel) {
                                              currentIds
                                                  .add(div['divisionId']!);
                                            } else {
                                              currentIds
                                                  .remove(div['divisionId']!);
                                            }
                                            nextTables[ti][
                                                    'assignedCategoryDivisionIds'] =
                                                currentIds;
                                            _emitPatch({'tables': nextTables});
                                          },
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // SECTION 6: CERTIFIED REFEREES (Search Athlete-Referees & Show Selected Only)
              Container(
                key: _stepKeys[5],
                child: _buildSectionCard(
                  stepLabel: '06. REFEREES (MIN 2)',
                  isValid: v['refereesValid'] == true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (int ti = 0; ti < tables.length; ti++) ...[
                        _buildSearchableRefereeTableCard(tables, ti),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // SECTION 7: ENTRY FEE (PKR)
              Container(
                key: _stepKeys[6],
                child: _buildSectionCard(
                  stepLabel: '07. ENTRY FEE (PKR)',
                  isValid: v['entryFeeValid'] == true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final preset in const [
                            (0, 'Free'),
                            (1000, 'PKR 1,000'),
                            (1500, 'PKR 1,500'),
                            (2500, 'PKR 2,500'),
                            (5000, 'PKR 5,000'),
                          ])
                            Builder(
                              builder: (context) {
                                final bool isSelected =
                                    t['entryFeeConfigured'] == true &&
                                        t['entryFeePkr'] == preset.$1;
                                return ChoiceChip(
                                  showCheckmark: isSelected,
                                  checkmarkColor: tokens.primaryAccentLight,
                                  backgroundColor: tokens.recessedSurface,
                                  selectedColor: tokens.primaryAccent
                                      .withValues(alpha: 0.22),
                                  side: BorderSide(
                                    color: isSelected
                                        ? tokens.primaryAccentLight
                                        : tokens.cardBorder,
                                    width: isSelected ? 1.4 : 1.0,
                                  ),
                                  label: Text(
                                    preset.$2,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontMono,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: isSelected
                                          ? tokens.primaryAccentLight
                                          : tokens.textPrimary,
                                    ),
                                  ),
                                  selected: isSelected,
                                  onSelected: (_) {
                                    FocusManager.instance.primaryFocus?.unfocus();
                                    _entryFeeCtrl.text = preset.$1.toString();
                                    _emitPatch({
                                      'entryFeePkr': preset.$1,
                                      'entryFeeConfigured': true,
                                    });
                                  },
                                );
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _entryFeeCtrl,
                        scrollPadding: const EdgeInsets.only(bottom: 80),
                        onTapOutside: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        keyboardType: TextInputType.number,
                        style: TextStyle(
                          fontSize: 14.5,
                          color: tokens.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Custom Entry Fee (PKR) *',
                          hintText: '0 for Free or amount in PKR',
                          prefixIcon: Icon(Icons.payments_outlined, size: 18),
                        ),
                        onChanged: (val) {
                          final trimmed = val.trim();
                          if (trimmed.isEmpty) {
                            _emitPatch({
                              'entryFeePkr': null,
                              'entryFeeConfigured': false,
                            });
                            return;
                          }
                          final parsed = int.tryParse(trimmed);
                          if (parsed != null && parsed >= 0) {
                            _emitPatch({
                              'entryFeePkr': parsed,
                              'entryFeeConfigured': true,
                            });
                          }
                        },
                      ),
                      if (((t['entryFeePkr'] as num?)?.toInt() ?? 0) > 0) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Athletes pay to your EasyPaisa, JazzCash, or Bank IBAN and upload transfer proof. Review receipts anytime in Card 2.',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () {
                            final eventId =
                                (t['serverId'] ?? t['id'] ?? '').toString().trim();
                            if (eventId.isEmpty || eventId.startsWith('draft_')) {
                              showCrystalSnackBar(
                                context,
                                message:
                                    'Save/create the tournament first to configure event-specific PKR accounts, or set Organization Defaults.',
                                type: CrystalToastType.info,
                              );
                              return;
                            }
                            showOrganizerPkrPaymentSetupSheet(
                              context,
                              eventId: eventId,
                              organizationId:
                                  t['organizationId']?.toString(),
                              initialEntryFeePkr:
                                  (t['entryFeePkr'] as num?)?.toInt() ?? 0,
                            );
                          },
                          icon: const Icon(
                            Icons.account_balance_rounded,
                            size: 16,
                          ),
                          label: const Text(
                            'Configure PKR Receiving Accounts',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // SECTION 8: CASH PRIZES (PKR) SUMMARY CARD
              Container(
                key: _stepKeys[7],
                child: HoldToInspectText(
                  title: '08. Cash Prizes (PKR)',
                  fullText:
                      '08. Cash Prizes (PKR)\n1st Place: PKR $p1\n2nd Place: PKR $p2\n3rd Place: PKR $p3',
                  child: ElevatedActionCard(
                    key: const ValueKey('card1_open_awards_subscreen_button'),
                    padding: const EdgeInsets.all(AppTheme.space16),
                    borderColor: isAwardsConfigured
                        ? tokens.semanticEmerald.withValues(alpha: 0.7)
                        : tokens.primaryAccent.withValues(alpha: 0.65),
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      widget.onOpenAwardsSubScreen();
                    },
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: tokens.recessedSurface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isAwardsConfigured
                                  ? tokens.semanticEmerald
                                  : tokens.primaryAccent,
                            ),
                          ),
                          child: Icon(
                            Icons.payments_rounded,
                            color: isAwardsConfigured
                                ? tokens.semanticEmerald
                                : tokens.primaryAccent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      '08. CASH PRIZES',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                        color: tokens.primaryAccent,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  StatusChip(
                                    label: isAwardsConfigured
                                        ? 'READY ✓'
                                        : 'REQUIRED',
                                    type: isAwardsConfigured
                                        ? StatusType.success
                                        : StatusType.warning,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '1st: PKR $p1  •  2nd: PKR $p2  •  3rd: PKR $p3',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontMono,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 28,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 16,
                              color: tokens.primaryAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),

        // Sticky always-visible footer outside the scroll view
        Container(
          key: const ValueKey('card1_sticky_footer'),
          padding: const EdgeInsets.fromLTRB(
            AppTheme.space16,
            10,
            AppTheme.space16,
            12,
          ),
          decoration: BoxDecoration(
            color: tokens.appBarSurface.withValues(alpha: 0.96),
            border: Border(
              top: BorderSide(
                color: _hasUnsavedChanges
                    ? tokens.primaryAccent.withValues(alpha: 0.55)
                    : tokens.cardBorder,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_hasUnsavedChanges) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tokens.primaryAccentLight,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Unsaved schedule & setup changes',
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: tokens.primaryAccentLight,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                ],
                _ForgedGoldCrystalButton(
                  key: const ValueKey('card1_release_schedule_button'),
                  label: isReleased
                      ? 'Save & Update Tournament'
                      : (isComplete
                          ? 'Release Tournament'
                          : '${v['doneCount']}/${v['totalCount']} Ready • Missing Info'),
                  icon: isReleased
                      ? Icons.verified_rounded
                      : (isComplete
                          ? Icons.rocket_launch_rounded
                          : Icons.lock_clock_outlined),
                  height: 52,
                  isDimmed: !isComplete && !isReleased,
                  onTap: () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    setState(() => _hasUnsavedChanges = false);
                    widget.onReleaseTournament();
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildScheduleMilestonesSection({required bool isValid}) {
    final tokens = ArmSphereThemeTokens.of(context);
    final ms = _currentMilestones();
    final fallbackStart =
        DateTime.tryParse(widget.tournament['startDate']?.toString() ?? '') ??
            DateTime.now().add(const Duration(days: 14));
    final regOpens = DateTime.tryParse(ms['registrationOpensAt'].toString()) ??
        DateTime.now();
    final regCloses = DateTime.tryParse(ms['registrationClosesAt'].toString()) ??
        fallbackStart.subtract(const Duration(days: 1));
    final weighInDate = DateTime.tryParse(ms['weighInDate'].toString()) ??
        fallbackStart;
    final weighInStartTod = _parseHmTime(
      ms['weighInStartTime']?.toString(),
      const TimeOfDay(hour: 8, minute: 0),
    );
    final weighInEndTod = _parseHmTime(
      ms['weighInEndTime']?.toString(),
      const TimeOfDay(hour: 10, minute: 0),
    );
    final compStart = DateTime.tryParse(ms['competitionStartAt'].toString()) ??
        fallbackStart;
    final finalsAt = DateTime.tryParse(ms['finalsAwardsAt'].toString()) ??
        compStart.add(const Duration(hours: 6));

    // Gentle chronological checks (never blocking, immediately informative)
    final warnings = <String>[];
    if (!regCloses.isAfter(regOpens)) {
      warnings.add('Registration Closes should be after Registration Opens.');
    }
    final weighInStartMins = weighInStartTod.hour * 60 + weighInStartTod.minute;
    final weighInEndMins = weighInEndTod.hour * 60 + weighInEndTod.minute;
    if (weighInEndMins <= weighInStartMins) {
      warnings.add('Weigh-In end time should be after Weigh-In start time.');
    }
    final weighInStartDt = DateTime(
      weighInDate.year,
      weighInDate.month,
      weighInDate.day,
      weighInStartTod.hour,
      weighInStartTod.minute,
    );
    if (compStart.isBefore(weighInStartDt)) {
      warnings.add('Competition Start is earlier than Weigh-In start.');
    }
    if (finalsAt.isBefore(compStart)) {
      warnings.add('Finals & Awards should be after Competition Start.');
    }

    Widget buildDateTimeRow({
      required IconData icon,
      required Color accent,
      required String title,
      required String subtitle,
      required DateTime value,
      required ValueChanged<DateTime> onPicked,
    }) {
      final pktValue = _toPkt(value);
      final dateStr = _formatMilestoneDate(pktValue);
      final timeStr = _formatCompact12Hour(TimeOfDay.fromDateTime(pktValue));
      return InkWell(
        onTap: () async {
          final picked = await _showG6DateTimePicker(
            initial: value,
            helpText: title.toUpperCase(),
          );
          if (picked != null && mounted) {
            HapticFeedback.selectionClick();
            onPicked(picked);
          }
        },
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          decoration: BoxDecoration(
            color: tokens.cardSurface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: tokens.cardBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: accent.withValues(alpha: 0.5)),
                ),
                child: Icon(icon, size: 17, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: tokens.textPure,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    dateStr,
                    style: TextStyle(
                      fontFamily: AppTheme.fontMono,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '$timeStr PKT',
                    style: TextStyle(
                      fontFamily: AppTheme.fontMono,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.edit_calendar_rounded,
                size: 15,
                color: tokens.textMuted,
              ),
            ],
          ),
        ),
      );
    }

    return _buildSectionCard(
      stepLabel: '02. EVENT SCHEDULE & MILESTONES',
      isValid: isValid,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Synced live to the Athlete Tournament Timeline.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  visualDensity: VisualDensity.compact,
                  foregroundColor: tokens.primaryAccent,
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  final synced = _buildDefaultScheduleMilestones(fallbackStart);
                  _updateMilestoneField(synced);
                },
                icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
                label: const Text(
                  'Auto-Sync',
                  style: TextStyle(
                    fontFamily: AppTheme.fontMono,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 1. Registration Opens
          buildDateTimeRow(
            icon: Icons.how_to_reg_rounded,
            accent: tokens.semanticEmerald,
            title: 'Registration Opens',
            subtitle: 'Athlete entries open',
            value: regOpens,
            onPicked: (dt) => _updateMilestoneField({
              'registrationOpensAt': dt.toIso8601String(),
            }),
          ),
          const SizedBox(height: 8),

          // 2. Registration Closes
          buildDateTimeRow(
            icon: Icons.event_busy_rounded,
            accent: tokens.primaryAccent,
            title: 'Registration Closes',
            subtitle: 'Entry & division lock',
            value: regCloses,
            onPicked: (dt) => _updateMilestoneField({
              'registrationClosesAt': dt.toIso8601String(),
            }),
          ),
          const SizedBox(height: 8),

          // 3. Weigh-In Verification (Date + Start/End Window)
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: tokens.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Icon(
                        Icons.scale_outlined,
                        size: 17,
                        color: tokens.primaryAccent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Weigh-In Verification',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'QR scale verification',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: tokens.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                        side: BorderSide(
                          color: tokens.primaryAccent.withValues(alpha: 0.45),
                        ),
                      ),
                      onPressed: () async {
                        FocusManager.instance.primaryFocus?.unfocus();
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: weighInDate,
                          firstDate: DateTime(DateTime.now().year - 1, 1, 1),
                          lastDate: DateTime(DateTime.now().year + 3, 12, 31),
                          helpText: 'WEIGH-IN DATE',
                          builder: _wrapOpaquePickerTheme,
                        );
                        if (picked != null && mounted) {
                          HapticFeedback.selectionClick();
                          _updateMilestoneField({
                            'weighInDate': DateTime(
                              picked.year,
                              picked.month,
                              picked.day,
                            ).toIso8601String(),
                          });
                        }
                      },
                      icon: Icon(
                        Icons.calendar_today_rounded,
                        size: 13,
                        color: tokens.primaryAccent,
                      ),
                      label: Text(
                        _formatMilestoneDate(weighInDate),
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: tokens.textPure,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                        side: BorderSide(color: tokens.cardBorder),
                      ),
                      onPressed: () async {
                        final picked = await _showG6TimePicker(
                          initial: weighInStartTod,
                          helpText: 'WEIGH-IN START TIME',
                        );
                        if (picked != null && mounted) {
                          HapticFeedback.selectionClick();
                          _updateMilestoneField({
                            'weighInStartTime': _formatHm24(picked),
                          });
                        }
                      },
                      icon: Icon(
                        Icons.schedule_rounded,
                        size: 13,
                        color: tokens.primaryAccent,
                      ),
                      label: Text(
                        'Start ${_formatCompact12Hour(weighInStartTod)}',
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                        side: BorderSide(color: tokens.cardBorder),
                      ),
                      onPressed: () async {
                        final picked = await _showG6TimePicker(
                          initial: weighInEndTod,
                          helpText: 'WEIGH-IN END TIME',
                        );
                        if (picked != null && mounted) {
                          HapticFeedback.selectionClick();
                          _updateMilestoneField({
                            'weighInEndTime': _formatHm24(picked),
                          });
                        }
                      },
                      icon: Icon(
                        Icons.schedule_rounded,
                        size: 13,
                        color: tokens.primaryAccent,
                      ),
                      label: Text(
                        'End ${_formatCompact12Hour(weighInEndTod)}',
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // 4. Competition Start
          buildDateTimeRow(
            icon: Icons.sports_mma_rounded,
            accent: tokens.textSecondary,
            title: 'Competition Start',
            subtitle: 'Main bracket bouts begin',
            value: compStart,
            onPicked: (dt) => _updateMilestoneField({
              'competitionStartAt': dt.toIso8601String(),
            }),
          ),
          const SizedBox(height: 8),

          // 5. Finals & Awards
          buildDateTimeRow(
            icon: Icons.emoji_events_rounded,
            accent: tokens.primaryAccent,
            title: 'Finals & Awards',
            subtitle: 'Championship & podium',
            value: finalsAt,
            onPicked: (dt) => _updateMilestoneField({
              'finalsAwardsAt': dt.toIso8601String(),
            }),
          ),

          if (warnings.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.semanticAmber.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: tokens.semanticAmber.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 15,
                    color: tokens.semanticAmber,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      warnings.join(' '),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.semanticAmber,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // Compact Horizontal Division Plate (height: 58px) with single-line weight, 3-segment switcher & Cross (✕) Delete Button
  Widget _buildWeightCategoryRow(
    List<Map<String, dynamic>> categories,
    int index,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final item = categories[index];
    final enabled = item['enabled'] == true;
    final arm = (item['arm']?.toString() ?? 'BOTH').toUpperCase();
    final rawLabel = _TournamentOperatorDashboardScreenState
        ._normalizeWeightUnitLabel(item['label']?.toString() ?? '');
    final armDisplay = arm == 'BOTH'
        ? 'Both Right & Left Arms'
        : (arm == 'RIGHT' ? 'Right Arm Only' : 'Left Arm Only');

    return HoldToInspectText(
      title: 'Weight Category: $rawLabel',
      fullText:
          'Weight Category: $rawLabel\nArm Division: $armDisplay\nStatus: ${enabled ? "Enabled ✓" : "Disabled"}',
      child: Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: enabled ? tokens.cardSurface : tokens.recessedSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: enabled
                ? tokens.primaryAccent.withValues(alpha: 0.45)
                : tokens.cardBorder,
            width: enabled ? 1.3 : 1.0,
          ),
        ),
        child: Row(
          children: [
            // Left Side: Checkbox/toggle + bold single-line weight label
            SizedBox(
              width: 30,
              child: Checkbox(
                value: enabled,
                activeColor: tokens.primaryAccent,
                checkColor: tokens.isLight ? Colors.white : Colors.black,
                visualDensity: VisualDensity.compact,
                onChanged: (v) {
                  final next = categories
                      .map((e) => Map<String, dynamic>.from(e))
                      .toList();
                  next[index]['enabled'] = v ?? false;
                  _emitPatch({'weightCategories': next});
                },
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                rawLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                  color: enabled ? tokens.textPrimary : tokens.textMuted,
                ),
              ),
            ),
            const SizedBox(width: 6),

            // Center-Right: Compact 3-segment crystal pill switcher ([ Right ] | [ Left ] | [ Both R+L ])
            Container(
              height: 34,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: tokens.recessedSurface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: tokens.cardBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final armOpt in const [
                    ('RIGHT', 'Right'),
                    ('LEFT', 'Left'),
                    ('BOTH', 'Both R+L'),
                  ])
                    GestureDetector(
                      onTap: enabled
                          ? () {
                              HapticFeedback.selectionClick();
                              final next = categories
                                  .map((e) => Map<String, dynamic>.from(e))
                                  .toList();
                              next[index]['arm'] = armOpt.$1;
                              _emitPatch({'weightCategories': next});
                            }
                          : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: (enabled && arm == armOpt.$1)
                              ? LinearGradient(
                                  colors: [
                                    tokens.primaryAccent.withValues(
                                        alpha: tokens.isLight ? 0.20 : 0.28),
                                    tokens.primaryAccent.withValues(
                                        alpha: tokens.isLight ? 0.08 : 0.12),
                                  ],
                                )
                              : null,
                          borderRadius: BorderRadius.circular(7),
                          border: (enabled && arm == armOpt.$1)
                              ? Border.all(
                                  color: tokens.primaryAccent,
                                  width: 1.1,
                                )
                              : null,
                        ),
                        child: Text(
                          armOpt.$2,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: AppTheme.fontMono,
                            fontSize: 10,
                            fontWeight: (enabled && arm == armOpt.$1)
                                ? FontWeight.w900
                                : FontWeight.w600,
                            color: (enabled && arm == armOpt.$1)
                                ? tokens.textPrimary
                                : tokens.textMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),

            // Right Side: Cross (✕) Delete Button to remove this weight category
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: ValueKey('delete_weight_category_$index'),
                onTap: () {
                  HapticFeedback.mediumImpact();
                  final next = categories
                      .map((e) => Map<String, dynamic>.from(e))
                      .toList();
                  next.removeAt(index);
                  _emitPatch({'weightCategories': next});
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: tokens.combatCrimson.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: tokens.combatCrimson.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: tokens.combatCrimson,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBracketGridCard({
    required String codeBadge,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return HoldToInspectText(
      title: title,
      fullText: '$title ($codeBadge) — $subtitle',
      child: GestureDetector(
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected
                ? tokens.primaryAccent.withValues(alpha: tokens.isLight ? 0.14 : 0.22)
                : tokens.cardSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? tokens.primaryAccent : tokens.cardBorder,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? tokens.primaryAccent.withValues(alpha: 0.22)
                          : tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: selected
                            ? tokens.primaryAccent
                            : tokens.cardBorder,
                      ),
                    ),
                    child: Text(
                      codeBadge,
                      style: TextStyle(
                        fontFamily: AppTheme.fontMono,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: selected
                            ? tokens.primaryAccent
                            : tokens.textSecondary,
                      ),
                    ),
                  ),
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    size: 16,
                    color: selected ? tokens.primaryAccent : tokens.textMuted,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color:
                      selected ? tokens.textPrimary : tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  color: tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Searchable Athlete-Referee selector per table:
  /// - Shows a "Search Referee" button & live search field to search referees from athletes who are referees in our data.
  /// - Displays ONLY the selected referees on the card (with a cross ✕ button to remove).
  Widget _buildSearchableRefereeTableCard(
    List<Map<String, dynamic>> tables,
    int tableIndex,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final pool = _buildAthleteRefereePool();
    final assignedIds = List<String>.from(
      (tables[tableIndex]['assignedRefereeIds'] as List?) ?? const [],
    );
    final isReady = assignedIds.length >= 2;
    final searchCtrl = _refSearchControllerFor(tableIndex);
    final query = searchCtrl.text.trim().toLowerCase();
    final isSearchOpen =
        _openRefereeSearchTables.contains(tableIndex) || query.isNotEmpty;

    final matchingReferees = query.isEmpty
        ? <Map<String, String>>[]
        : pool.where((r) {
            if (assignedIds.contains(r['id'])) return false;
            final name = (r['name'] ?? '').toLowerCase();
            final club = (r['club'] ?? '').toLowerCase();
            final badge = (r['badge'] ?? '').toLowerCase();
            return name.contains(query) ||
                club.contains(query) ||
                badge.contains(query);
          }).toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isReady
              ? tokens.semanticEmerald.withValues(alpha: 0.6)
              : tokens.cardBorder,
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row: Table name + Assigned count + Search Referee toggle button
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${tables[tableIndex]['tableName']} Officials',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${assignedIds.length}/2+ Athlete-Referees Selected',
                      style: TextStyle(
                        fontFamily: AppTheme.fontMono,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: isReady
                            ? tokens.semanticEmerald
                            : tokens.semanticAmber,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: ValueKey('search_referee_toggle_btn_$tableIndex'),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: isSearchOpen
                        ? tokens.combatSteelBlue
                        : tokens.primaryAccent.withValues(alpha: 0.8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 36),
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (_openRefereeSearchTables.contains(tableIndex)) {
                      _openRefereeSearchTables.remove(tableIndex);
                      searchCtrl.clear();
                      _onRefereeSearchChanged('');
                      FocusManager.instance.primaryFocus?.unfocus();
                    } else {
                      _openRefereeSearchTables.add(tableIndex);
                    }
                  });
                },
                icon: Icon(
                  isSearchOpen ? Icons.expand_less_rounded : Icons.search_rounded,
                  size: 15,
                  color: isSearchOpen
                      ? tokens.combatSteelBlue
                      : tokens.primaryAccent,
                ),
                label: Text(
                  isSearchOpen ? 'HIDE SEARCH' : 'SEARCH REFEREE',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: isSearchOpen
                        ? tokens.combatSteelBlue
                        : tokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),

          // Search Input & Athlete-Referee Search Results (when Search Referee is active)
          if (isSearchOpen) ...[
            const SizedBox(height: 10),
            TextField(
              controller: searchCtrl,
              scrollPadding: const EdgeInsets.only(bottom: 80),
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              style: TextStyle(fontSize: 13.5, color: tokens.textPrimary),
              decoration: InputDecoration(
                hintText: 'Search athlete-referee by name, club, or city...',
                prefixIcon: Icon(
                  Icons.person_search_rounded,
                  size: 18,
                  color: tokens.primaryAccent,
                ),
                suffixIcon: query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 16),
                        onPressed: () {
                          searchCtrl.clear();
                          _onRefereeSearchChanged('');
                          setState(() {});
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (val) => _onRefereeSearchChanged(val),
            ),
            const SizedBox(height: 8),
            if (_isSearchingReferees)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          tokens.primaryAccent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Searching verified referees from database...',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        color: tokens.primaryAccent,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ],
                ),
              )
            else if (matchingReferees.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.cardSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tokens.cardBorder),
                ),
                child: Text(
                  query.isEmpty
                      ? 'Type an athlete name to search certified referees from database.'
                      : 'No certified referees found matching "$query".',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.textSecondary,
                  ),
                ),
              )
            else
              Container(
                constraints: const BoxConstraints(maxHeight: 210),
                decoration: BoxDecoration(
                  color: tokens.cardSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tokens.cardBorder),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(6),
                  itemCount: matchingReferees.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, idx) {
                    final refAthlete = matchingReferees[idx];
                    final refElo = (refAthlete['elo'] ?? '').trim();
                    final refClub = (refAthlete['club'] ?? 'Certified Referee').trim();
                    final refSubtitle = refElo.isNotEmpty
                        ? '$refClub • ELO $refElo'
                        : refClub;
                    return HoldToInspectText(
                      title: refAthlete['name'] ?? 'Athlete-Referee',
                      fullText:
                          '${refAthlete['name']}\n${refAthlete['badge']}${refElo.isNotEmpty ? "\nELO: $refElo" : ""}',
                      child: InkWell(
                        onTap: () {
                          _toggleRefereeSelection(
                            tables,
                            tableIndex,
                            refAthlete['id']!,
                            true,
                          );
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.denseCardSurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.verified_user_outlined,
                                size: 16,
                                color: tokens.primaryAccent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      refAthlete['name'] ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w900,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      refSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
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
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.jadeBadgeSurface,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: tokens.jadeBadgeBorder,
                                  ),
                                ),
                                child: Text(
                                  '+ SELECT',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontMono,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    color: tokens.semanticEmerald,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],

          const SizedBox(height: 10),

          // Display ONLY Selected Referees for this Table
          if (assignedIds.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.recessedSurface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: tokens.cardBorder),
              ),
              child: Text(
                'No referees selected yet. Tap "SEARCH REFEREE" above to search and select at least 2 athlete-referees.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: tokens.textSecondary,
                ),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SELECTED TABLE REFEREES:',
                  style: TextStyle(
                    fontFamily: AppTheme.fontMono,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: tokens.semanticEmerald,
                  ),
                ),
                const SizedBox(height: 6),
                for (final refId in assignedIds) ...[
                  Builder(
                    builder: (context) {
                      final refInfo = _resolveRefereeById(refId, pool);
                      return HoldToInspectText(
                        title: 'Selected Referee',
                        fullText:
                            '${refInfo['name']}\n${refInfo['badge'] ?? refInfo['club']}',
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                tokens.semanticEmerald.withValues(alpha: 0.18),
                                tokens.denseCardSurface,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  tokens.semanticEmerald.withValues(alpha: 0.75),
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.verified_user_rounded,
                                size: 16,
                                color: tokens.semanticEmerald,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      refInfo['name'] ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w900,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      refInfo['badge'] ??
                                          refInfo['club'] ??
                                          'Certified Athlete-Referee',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: () => _toggleRefereeSelection(
                                  tables,
                                  tableIndex,
                                  refId,
                                  false,
                                ),
                                borderRadius: BorderRadius.circular(7),
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: tokens.combatCrimson
                                        .withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: tokens.combatCrimson
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                    color: tokens.combatCrimson,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  void _toggleRefereeSelection(
    List<Map<String, dynamic>> tables,
    int tableIndex,
    String refId,
    bool select,
  ) {
    HapticFeedback.selectionClick();
    final pool = _buildAthleteRefereePool();
    final nextTables =
        tables.map((e) => Map<String, dynamic>.from(e)).toList();
    final refIds = List<String>.from(
      (nextTables[tableIndex]['assignedRefereeIds'] as List?) ?? const [],
    );
    if (select) {
      if (!refIds.contains(refId)) refIds.add(refId);
    } else {
      refIds.remove(refId);
    }
    final refNames = <String>[];
    final refObjs = <Map<String, dynamic>>[];
    for (final id in refIds) {
      final info = _resolveRefereeById(id, pool);
      final resolvedName = (info['name'] ?? id).trim();
      refNames.add(resolvedName);
      final parsedElo = int.tryParse((info['elo'] ?? '').trim());
      refObjs.add({
        'id': id,
        'fullName': resolvedName,
        'name': resolvedName,
        if ((info['club'] ?? '').trim().isNotEmpty) 'city': info['club']!.trim(),
        if (parsedElo != null) 'elo': parsedElo,
      });
    }
    nextTables[tableIndex]['assignedRefereeIds'] = refIds;
    nextTables[tableIndex]['assignedRefereeNames'] = refNames;
    nextTables[tableIndex]['assignedReferees'] = refObjs;

    final allRefIds = <String>[];
    final allRefsById = <String, Map<String, dynamic>>{};
    for (final t in nextTables) {
      final tIds = (t['assignedRefereeIds'] as List?) ?? const [];
      for (final rawId in tIds) {
        final rid = rawId?.toString().trim() ?? '';
        if (rid.isNotEmpty && !allRefIds.contains(rid)) allRefIds.add(rid);
      }
      final tObjs = (t['assignedReferees'] as List?) ?? const [];
      for (final rawObj in tObjs.whereType<Map>()) {
        final m = Map<String, dynamic>.from(rawObj);
        final rid = (m['id'] ?? '').toString().trim();
        if (rid.isNotEmpty) allRefsById[rid] = m;
      }
    }

    _emitPatch({
      'tables': nextTables,
      'assignedRefereeIds': allRefIds,
      'assignedReferees': allRefsById.values.toList(),
    });
  }

  Widget _buildSelectableFormatTile({
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return HoldToInspectText(
      title: title,
      fullText: '$title — $subtitle',
      child: GestureDetector(
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    colors: [
                      tokens.primaryAccent.withValues(
                          alpha: tokens.isLight ? 0.14 : 0.22),
                      tokens.denseCardSurface,
                    ],
                  )
                : null,
            color: selected ? null : tokens.cardSurface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? tokens.primaryAccent : tokens.cardBorder,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 18,
                color: selected ? tokens.primaryAccent : tokens.textMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                        color: selected
                            ? tokens.primaryAccent
                            : tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required String stepLabel,
    required bool isValid,
    required Widget child,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return ElevatedActionCard(
      padding: const EdgeInsets.all(AppTheme.space16),
      borderColor: isValid
          ? tokens.semanticEmerald.withValues(alpha: 0.45)
          : tokens.cardBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HoldToInspectText(
            title: 'Stage 01 Section',
            fullText: '$stepLabel (${isValid ? "Ready ✓" : "Required"})',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      stepLabel,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.7,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                StatusChip(
                  label: isValid ? 'READY ✓' : 'REQUIRED',
                  type: isValid ? StatusType.success : StatusType.warning,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

// =============================================================================
// 4. CASH PRIZE SETUP SUB-SCREEN (Clear Cash Prize Purse Only — Custom PKR Input)
// =============================================================================
class _AwardsPrizesSubScreenView extends StatefulWidget {
  final Map<String, dynamic> tournament;
  final ValueChanged<Map<String, dynamic>> onSaveAwards;
  final VoidCallback onCancel;

  const _AwardsPrizesSubScreenView({
    super.key,
    required this.tournament,
    required this.onSaveAwards,
    required this.onCancel,
  });

  @override
  State<_AwardsPrizesSubScreenView> createState() =>
      _AwardsPrizesSubScreenViewState();
}

class _AwardsPrizesSubScreenViewState
    extends State<_AwardsPrizesSubScreenView> {
  late String _winnerStructure; // 'OVERALL_WINNERS' | 'PER_CATEGORY_WINNERS'
  late int _topNCount;
  late List<Map<String, dynamic>> _tiers;
  final Map<int, TextEditingController> _cashCtrls = {};

  @override
  void initState() {
    super.initState();
    final cfg = widget.tournament['awardsConfig'] is Map
        ? Map<String, dynamic>.from(widget.tournament['awardsConfig'] as Map)
        : <String, dynamic>{};
    _winnerStructure =
        (cfg['winnerStructure'] ?? 'PER_CATEGORY_WINNERS').toString();
    _topNCount = ((cfg['topNCount'] as num?)?.toInt() ?? 3).clamp(1, 3);
    final rawTiers = (cfg['tiers'] is List)
        ? (cfg['tiers'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList()
        : <Map<String, dynamic>>[];
    _tiers = _syncTiersCount(_topNCount, rawTiers);
    _rebuildControllers();
  }

  void _rebuildControllers() {
    for (final i in List<int>.generate(_tiers.length, (idx) => idx)) {
      final cashText = (_tiers[i]['cashAmountPkr'] ?? 0).toString();
      if (_cashCtrls.containsKey(i)) {
        _cashCtrls[i]!.text = cashText;
      } else {
        _cashCtrls[i] = TextEditingController(text: cashText);
      }
    }
  }

  @override
  void dispose() {
    for (final c in _cashCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>> _syncTiersCount(
    int count,
    List<Map<String, dynamic>> existing,
  ) {
    final result = <Map<String, dynamic>>[];
    for (int pos = 1; pos <= count; pos++) {
      final found = existing.where((t) => t['position'] == pos).firstOrNull;
      result.add({
        'position': pos,
        'label': found?['label']?.toString() ??
            (pos == 1
                ? '1st Place Champion'
                : (pos == 2 ? '2nd Place Runner-Up' : '3rd Place Podium')),
        'cashAmountPkr': (found?['cashAmountPkr'] as num?)?.toInt() ??
            (pos == 1 ? 25000 : (pos == 2 ? 15000 : 7500)),
        'awardTitle': 'Cash Prize',
      });
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Column(
      children: [
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(
              AppTheme.space16,
              12,
              AppTheme.space16,
              24,
            ),
            children: [
              ElevatedActionCard(
                padding: const EdgeInsets.all(AppTheme.space16),
                borderColor: tokens.primaryAccent.withValues(alpha: 0.65),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. WINNER STRUCTURE (Clear Cash Prize Pool Scope)
                    Text(
                      '1. CASH PRIZE DISTRIBUTION',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                        color: tokens.primaryAccent,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildWinnerStructureCard(
                      title: 'Overall Tournament Champions',
                      subtitle: 'Single cash prize pool across all divisions',
                      selected: _winnerStructure == 'OVERALL_WINNERS',
                      onTap: () => setState(
                          () => _winnerStructure = 'OVERALL_WINNERS'),
                    ),
                    const SizedBox(height: 8),
                    _buildWinnerStructureCard(
                      title: 'Per-Category Champions',
                      subtitle:
                          'Separate 1st, 2nd, 3rd cash prizes in each weight class',
                      selected: _winnerStructure == 'PER_CATEGORY_WINNERS',
                      onTap: () => setState(
                          () => _winnerStructure = 'PER_CATEGORY_WINNERS'),
                    ),
                    const SizedBox(height: 18),

                    // 2. PODIUM POSITIONS PAID (1st, 1st-2nd, or 1st-3rd)
                    Text(
                      '2. PAID PODIUM POSITIONS',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                        color: tokens.primaryAccent,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (final depthOpt in const [
                          (1, '1st Only', 'Top 1 (1st Place Champion Only)'),
                          (2, 'Top 2 (1st–2nd)', 'Top 2 (1st & 2nd Place)'),
                          (3, 'Top 3 (1st–3rd)', 'Top 3 (1st, 2nd & 3rd Place)'),
                        ]) ...[
                          Expanded(
                            child: _buildEqualColumnSegment(
                              label: depthOpt.$2,
                              fullDescription: depthOpt.$3,
                              selected: _topNCount == depthOpt.$1,
                              onTap: () {
                                FocusManager.instance.primaryFocus?.unfocus();
                                setState(() {
                                  _topNCount = depthOpt.$1;
                                  _tiers =
                                      _syncTiersCount(depthOpt.$1, _tiers);
                                  _rebuildControllers();
                                });
                              },
                            ),
                          ),
                          if (depthOpt.$1 != 3) const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Custom Cash Prize (PKR) Cards for Each Podium Position
              for (int i = 0; i < _tiers.length; i++) ...[
                _buildPodiumPurseCard(i),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),

        // Fixed Bottom Save Bar
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.space16,
              10,
              AppTheme.space16,
              12,
            ),
            decoration: BoxDecoration(
              color: tokens.actionBarSurface,
              border: Border(
                top: BorderSide(color: tokens.cardBorder),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  height: 52,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: tokens.cardBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      widget.onCancel();
                    },
                    child: Text(
                      '< Back',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ForgedGoldCrystalButton(
                    key: const ValueKey('save_awards_prizes_button'),
                    label: '✓ SAVE CASH PRIZES',
                    icon: Icons.payments_rounded,
                    height: 52,
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      HapticFeedback.mediumImpact();
                      widget.onSaveAwards({
                        'isConfigured': true,
                        'rewardType': 'CASH_PKR',
                        'winnerStructure': _winnerStructure,
                        'topNCount': _topNCount,
                        'tiers': _tiers,
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEqualColumnSegment({
    required String label,
    required String fullDescription,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return HoldToInspectText(
      title: 'Podium Depth',
      fullText: fullDescription,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          height: 42,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: selected
                ? tokens.primaryAccent.withValues(alpha: tokens.isLight ? 0.14 : 0.22)
                : tokens.cardSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? tokens.primaryAccent : tokens.cardBorder,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: selected ? tokens.textPrimary : tokens.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWinnerStructureCard({
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return HoldToInspectText(
      title: title,
      fullText: '$title — $subtitle',
      child: GestureDetector(
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? tokens.primaryAccent.withValues(alpha: tokens.isLight ? 0.14 : 0.22)
                : tokens.cardSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? tokens.primaryAccent : tokens.cardBorder,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 18,
                color: selected ? tokens.primaryAccent : tokens.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: selected
                            ? tokens.textPrimary
                            : tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPodiumPurseCard(int index) {
    final tokens = ArmSphereThemeTokens.of(context);
    final pos = (_tiers[index]['position'] as int?) ?? (index + 1);
    final Color metalColor = pos == 1
        ? tokens.primaryAccent // 24k Champagne Gold
        : (pos == 2
            ? (tokens.isLight
                ? const Color(0xFF475569)
                : const Color(0xFFE2E8F0)) // Brushed Platinum Silver
            : (tokens.isLight
                ? const Color(0xFF9A5016)
                : const Color(0xFFCD7F32))); // Championship Bronze
    final String posTitle = pos == 1
        ? '1ST PLACE CHAMPION • CASH PRIZE'
        : (pos == 2
            ? '2ND PLACE RUNNER-UP • CASH PRIZE'
            : '3RD PLACE PODIUM • CASH PRIZE');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            metalColor.withValues(alpha: tokens.isLight ? 0.12 : 0.16),
            tokens.denseCardSurface,
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: metalColor.withValues(alpha: 0.8),
          width: 1.4,
        ),
        boxShadow: tokens.cardElevationShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HoldToInspectText(
            title: posTitle,
            fullText:
                '$posTitle: PKR ${_tiers[index]['cashAmountPkr'] ?? 0}',
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: metalColor.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: metalColor),
                  ),
                  child: Icon(
                    Icons.payments_rounded,
                    color: metalColor,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    posTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: metalColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _cashCtrls[index],
            onTapOutside: (_) =>
                FocusManager.instance.primaryFocus?.unfocus(),
            keyboardType: TextInputType.number,
            style: TextStyle(
              fontFamily: AppTheme.fontMono,
              fontWeight: FontWeight.w900,
              fontSize: 15,
              color: tokens.textPrimary,
            ),
            decoration: InputDecoration(
              labelText: 'Custom Cash Prize Amount (PKR) *',
              hintText: 'Enter custom PKR amount (e.g. 25000)',
              prefixIcon: Icon(
                Icons.currency_exchange_rounded,
                size: 18,
                color: metalColor,
              ),
              suffixText: 'PKR',
            ),
            onChanged: (val) {
              setState(() {
                _tiers[index]['cashAmountPkr'] =
                    int.tryParse(val.trim()) ?? 0;
              });
            },
          ),
        ],
      ),
    );
  }
}

