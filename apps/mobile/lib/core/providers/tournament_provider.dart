import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../cache/mythic_swr_cache.dart';
import 'state_providers.dart';
import '../../features/auth/providers/auth_provider.dart';

class TournamentNotifier extends AutoDisposeAsyncNotifier<List<Map<String, dynamic>>> {
  bool _disposed = false;
  bool _builtViaSwr = false;

  List<Map<String, dynamic>> _dedupeEventsById(List<Map<String, dynamic>> items) {
    final byId = <String, Map<String, dynamic>>{};
    final untagged = <Map<String, dynamic>>[];
    for (final item in items) {
      final id = (item['id'] ?? '').toString().trim();
      if (id.isEmpty) {
        untagged.add(item);
        continue;
      }
      final existing = byId[id];
      if (existing == null) {
        byId[id] = item;
      } else {
        byId[id] = <String, dynamic>{...existing, ...item};
      }
    }
    return <Map<String, dynamic>>[...byId.values, ...untagged];
  }

  @override
  Future<List<Map<String, dynamic>>> build() async {
    _disposed = false;
    _builtViaSwr = true;
    ref.keepAlive();
    ref.watch(authSessionScopeProvider);
    ref.onDispose(() {
      _disposed = true;
    });

    final scope = resolveSwrUserScope(ref);
    final store = ref.read(mythicSwrStoreProvider);
    final cached = store.readRaw(scope, MythicSwrKeys.competitionsList);
    if (cached != null && cached.payload is List) {
      final decoded = _dedupeEventsById(
        (cached.payload as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
      );
      Future<void>.microtask(() => _revalidateInBackground(scope));
      return decoded;
    }

    final repo = ref.watch(tournamentRepositoryProvider);
    final fresh = _dedupeEventsById(await repo.getTournaments());
    await store.writeRaw(scope, MythicSwrKeys.competitionsList, fresh);
    return fresh;
  }

  Future<void> _revalidateInBackground(String scope) async {
    if (_disposed) return;
    ref.read(competitionsSwrMetaProvider.notifier).state = ref
        .read(competitionsSwrMetaProvider)
        .copyWith(isRefreshing: true, clearError: true);
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      final fresh = _dedupeEventsById(await repo.getTournaments());
      if (_disposed) return;
      final store = ref.read(mythicSwrStoreProvider);
      await store.writeRaw(scope, MythicSwrKeys.competitionsList, fresh);
      state = AsyncValue.data(fresh);
      ref.read(competitionsSwrMetaProvider.notifier).state = SwrSurfaceMeta(
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed) return;
      ref.read(competitionsSwrMetaProvider.notifier).state = ref
          .read(competitionsSwrMetaProvider)
          .copyWith(isRefreshing: false, staleError: e);
    }
  }

  /// Cache-First / SWR pull-to-refresh preserving visible competitions on error.
  Future<void> refresh() async {
    if (!_builtViaSwr) {
      ref.invalidateSelf();
      try {
        await future;
      } catch (_) {}
      return;
    }
    final scope = resolveSwrUserScope(ref);
    if (!state.hasValue) {
      state = const AsyncLoading();
      try {
        final repo = ref.read(tournamentRepositoryProvider);
        final fresh = _dedupeEventsById(await repo.getTournaments());
        if (_disposed) return;
        final store = ref.read(mythicSwrStoreProvider);
        await store.writeRaw(scope, MythicSwrKeys.competitionsList, fresh);
        state = AsyncValue.data(fresh);
        ref.read(competitionsSwrMetaProvider.notifier).state = SwrSurfaceMeta(
          isRefreshing: false,
          lastUpdatedAt: DateTime.now(),
        );
      } catch (e, st) {
        if (!_disposed) {
          state = AsyncValue.error(e, st);
        }
      }
      return;
    }

    await _revalidateInBackground(scope);
  }

  Future<Map<String, dynamic>?> registerAthlete({
    required String eventId,
    required String athleteId,
    required String division,
    required String weightClass,
    required String arm,
    String? divisionId,
    String? notes,
    int? guestCount,
    String? paymentMethod,
  }) async {
    final repo = ref.read(tournamentRepositoryProvider);
    final response = await repo.registerAthlete(
      eventId: eventId,
      athleteId: athleteId,
      division: division,
      weightClass: weightClass,
      arm: arm,
      divisionId: divisionId,
      notes: notes,
      guestCount: guestCount,
      paymentMethod: paymentMethod,
    );
    try {
      final regId = (response['id'] ??
              response['registrationId'] ??
              'reg_${eventId}_${athleteId}_${DateTime.now().millisecondsSinceEpoch}')
          .toString();
      final regStatus = (response['status'] ?? 'PENDING_WEIGH_IN').toString().toUpperCase();
      final isPendingPayment = regStatus == 'PENDING_PAYMENT' ||
          response['paymentRequired'] == true;
      await repo.cacheLocalRegistration(
        {
          'id': regId,
          'registrationId': regId,
          'eventId': eventId,
          'athleteId': athleteId,
          'division': division,
          if (divisionId != null && divisionId.trim().isNotEmpty)
            'divisionId': divisionId.trim(),
          'weightClass': weightClass,
          'arm': arm,
          if (guestCount != null) 'guestCount': guestCount.clamp(0, 3),
          'status': response['status'] ?? 'PENDING_WEIGH_IN',
          'registeredAt': DateTime.now().toUtc().toIso8601String(),
          ...response,
        },
        ownerId: ref.read(authProvider).userProfile?['id']?.toString() ?? athleteId,
      );
      if (isPendingPayment) {
        await repo.emitLifecycleNotification(
          title: 'Registration Created — Payment Required',
          body: 'Submit your PKR transfer receipt or choose Cash at Venue (if enabled) for $division · $weightClass · $arm Arm.',
          type: 'PAYMENT_REQUIRED',
          eventId: eventId,
        );
      } else {
        await repo.emitLifecycleNotification(
          title: "You're locked in for Competition!",
          body: 'Registration confirmed for $division · $weightClass · $arm Arm. Present your Profile QR Code at weigh-in, venue entrance, and your assigned table.',
          type: 'REGISTRATION_CONFIRMED',
          eventId: eventId,
        );
        await repo.emitLifecycleNotification(
          title: '24-Hour Weigh-In Reminder',
          body: 'Present your Profile QR Code at the official digital scale window (08:00–10:00).',
          type: 'WEIGH_IN_REMINDER',
          eventId: eventId,
        );
      }
      ref.invalidate(myRegistrationsProvider);
      ref.invalidate(eventRegistrationsProvider(eventId));
      ref.invalidate(athletePaymentOptionsProvider(eventId));
      ref.invalidate(eventPkrPaymentsProvider(eventId));
      await MythicSwrInvalidation.afterRegistrationChange(ref);
    } catch (_) {}
    ref.invalidateSelf();
    return response;
  }

  Future<bool> withdrawRegistration({
    required String eventId,
    required String registrationId,
  }) async {
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      final currentUserId = ref.read(authProvider).userProfile?['id']?.toString();
      await repo.withdrawRegistration(
        eventId: eventId,
        registrationId: registrationId,
        athleteId: currentUserId,
      );
      await repo.emitLifecycleNotification(
        title: 'Registration Withdrawn',
        body: 'Your competition entry ($registrationId) has been cancelled.',
        type: 'REGISTRATION_WITHDRAWN',
        eventId: eventId,
      );
      ref.invalidate(myRegistrationsProvider);
      ref.invalidate(eventRegistrationsProvider(eventId));
      await MythicSwrInvalidation.afterRegistrationChange(ref);
      ref.invalidateSelf();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> createEvent({
    required Map<String, dynamic> data,
    bool publishImmediately = true,
    List<String> initialTables = const [],
  }) async {
    final repo = ref.read(tournamentRepositoryProvider);
    String? currentUserId;
    try {
      final profile = ref.read(authProvider).userProfile;
      currentUserId = (profile?['id'] ?? profile?['userId'])?.toString().trim();
    } catch (_) {}

    final enrichedData = <String, dynamic>{
      ...data,
      if (data['organizerId'] == null &&
          currentUserId != null &&
          currentUserId.isNotEmpty)
        'organizerId': currentUserId,
    };

    var created = await repo.createEvent(data: enrichedData);
    final eventId = created['id']?.toString() ?? '';
    final createdStatus = (created['status'] ?? '').toString().trim().toUpperCase();
    if (eventId.isNotEmpty) {
      if (publishImmediately && createdStatus == 'DRAFT') {
        try {
          created = await repo.publishEvent(eventId: eventId);
        } catch (_) {}
      }
      for (final tableName in initialTables) {
        if (tableName.trim().length >= 2) {
          try {
            await repo.createTable(name: tableName.trim(), eventId: eventId);
          } catch (_) {}
        }
      }
      _refreshEventScopes(eventId);
    }
    if (created['organizerId'] == null &&
        currentUserId != null &&
        currentUserId.isNotEmpty) {
      created = <String, dynamic>{
        ...created,
        'organizerId': currentUserId,
      };
    }
    try {
      final scope = resolveSwrUserScope(ref);
      await ref
          .read(mythicSwrStoreProvider)
          .invalidateKey(scope, MythicSwrKeys.competitionsList);
    } catch (_) {}
    ref.invalidateSelf();
    return created;
  }

  Future<bool> patchEvent({
    required String eventId,
    required Map<String, dynamic> data,
  }) async {
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      await repo.patchEvent(eventId: eventId, data: data);
      try {
        final scope = resolveSwrUserScope(ref);
        await ref
            .read(mythicSwrStoreProvider)
            .invalidateKey(scope, MythicSwrKeys.competitionsList);
      } catch (_) {}
      ref.invalidateSelf();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteEvent({
    required String eventId,
  }) async {
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      await repo.deleteEvent(eventId: eventId);
      _refreshEventScopes(eventId);
      ref.invalidateSelf();
      return true;
    } catch (_) {
      ref.invalidateSelf();
      return false;
    }
  }

  Future<bool> confirmManualPayment({
    required String registrationId,
    required String eventId,
  }) async {
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      await repo.confirmManualPayment(registrationId: registrationId);
      _refreshEventScopes(eventId);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _refreshEventScopes(String eventId) {
    ref.invalidate(eventRegistrationsProvider(eventId));
    ref.invalidate(eventStatsProvider(eventId));
    ref.invalidate(eventBracketsProvider(eventId));
    ref.invalidate(eventMatchesProvider(eventId));
    ref.invalidate(eventLiveArenaTablesProvider(eventId));
    ref.invalidate(eventMatchTablesProvider(eventId));
    ref.invalidate(athletePaymentOptionsProvider(eventId));
    ref.invalidate(organizerPaymentConfigProvider(eventId));
    ref.invalidate(eventPkrPaymentsProvider(eventId));
    ref.invalidate(matchTablesProvider);
    ref.invalidate(refereeDirectoryProvider);
  }

  /// Runs a lifecycle mutation and refreshes every event-scoped list on success.
  /// Rethrows so the console can surface the backend's real error message.
  Future<Map<String, dynamic>> runLifecycleAction({
    required String eventId,
    required Future<Map<String, dynamic>> Function() action,
  }) async {
    final result = await action();
    _refreshEventScopes(eventId);
    return result;
  }
}

final tournamentProvider = AsyncNotifierProvider.autoDispose<TournamentNotifier, List<Map<String, dynamic>>>(() {
  return TournamentNotifier();
});

final eventDetailProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getEventById(eventId: eventId);
});

final eventAwardsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, eventId) async {
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getAwards(eventId: eventId);
});

final eventRegistrationsProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getEventRegistrations(eventId: eventId);
});

final bracketDetailsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, bracketId) async {
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getBracket(bracketId);
});

final bracketsListProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.listBrackets();
});

/// Brackets belonging to one event. The API lists all brackets without an
/// eventId filter, so the scoping happens client-side.
final eventBracketsProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  final all = await repo.listBrackets();
  return all.where((b) => b['eventId']?.toString() == eventId).toList();
});

final eventStatsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getEventStats(eventId: eventId);
});

/// Every bracket match in one event (match-day board + referee assignments).
final eventMatchesProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getEventMatches(eventId: eventId);
});

/// Physical match tables (IDLE/ACTIVE) used for match calls (global fallback).
final matchTablesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.listTables();
});

/// Physical match tables scoped to an event, including live queue orders.
final eventMatchTablesProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.listEventTables(eventId: eventId);
});

/// Referee directory (admin surface; director roles only).
final refereeDirectoryProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.listReferees();
});

final ticketTypesProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, eventId) async {
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getTicketTypes(eventId: eventId);
});

final myTicketsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getMyTickets();
});

/// Live active arena tables for an event (IN_PROGRESS, CALLED, READY matches mapped to arena tables).
final eventLiveArenaTablesProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);

  // Gather all brackets for this event
  final allBrackets = await repo.listBrackets();
  final eventBrackets = allBrackets.where((b) => b['eventId']?.toString() == eventId).toList();

  List<Map<String, dynamic>> matches = [];

  // Check if current user has an operator/referee role
  final auth = ref.watch(authProvider);
  final role = auth.userProfile?['role']?.toString().toUpperCase();
  const operatorRoles = {'REFEREE', 'PROVINCIAL_DIRECTOR', 'NATIONAL_DIRECTOR', 'SYSTEM_ADMIN'};
  final isOperator = operatorRoles.contains(role);

  if (isOperator) {
    try {
      matches = await repo.getEventMatches(eventId: eventId);
    } catch (_) {
      matches = [];
    }
  }

  // If not operator or if getEventMatches is empty, fetch matches via bracket details
  if (matches.isEmpty && eventBrackets.isNotEmpty) {
    final detailFutures = eventBrackets.map((b) async {
      try {
        final detail = await repo.getBracket(b['id'].toString());
        final rawMatches = (detail['matches'] as List?) ?? [];
        return rawMatches.map((m) {
          final map = Map<String, dynamic>.from(m as Map);
          map['bracketName'] = detail['name'];
          map['division'] = detail['division'];
          map['weightClass'] = detail['weightClass'];
          map['arm'] = detail['arm'];
          map['bracketId'] = detail['id'];
          return map;
        }).toList();
      } catch (_) {
        return <Map<String, dynamic>>[];
      }
    });
    final results = await Future.wait(detailFutures);
    matches = results.expand((list) => list).toList();
  }

  // Fetch table names if accessible
  Map<String, String> tableNames = {};
  if (isOperator) {
    try {
      final tables = await repo.listEventTables(eventId: eventId);
      for (final t in tables) {
        if (t['id'] != null && t['name'] != null) {
          tableNames[t['id'].toString()] = t['name'].toString();
        }
      }
    } catch (_) {}
  }

  // Filter for live/active matches (IN_PROGRESS, CALLED, READY)
  const activeStatuses = {'IN_PROGRESS', 'CALLED', 'READY'};
  final activeMatches = matches.where((m) {
    final s = (m['status']?.toString() ?? '').toUpperCase();
    if (!activeStatuses.contains(s)) return false;
    final a = m['athleteAName']?.toString() ?? '';
    final b = m['athleteBName']?.toString() ?? '';
    return a.isNotEmpty || b.isNotEmpty;
  }).toList();

  // Sort priority: IN_PROGRESS (0) -> CALLED (1) -> READY (2), then round & matchIndex
  int statusPriority(String s) {
    switch (s.toUpperCase()) {
      case 'IN_PROGRESS':
        return 0;
      case 'CALLED':
        return 1;
      case 'READY':
        return 2;
      default:
        return 3;
    }
  }

  activeMatches.sort((a, b) {
    final pA = statusPriority(a['status']?.toString() ?? '');
    final pB = statusPriority(b['status']?.toString() ?? '');
    if (pA != pB) return pA.compareTo(pB);
    final rA = (a['round'] as num?)?.toInt() ?? 0;
    final rB = (b['round'] as num?)?.toInt() ?? 0;
    if (rA != rB) return rA.compareTo(rB);
    final iA = (a['matchIndex'] as num?)?.toInt() ?? 0;
    final iB = (b['matchIndex'] as num?)?.toInt() ?? 0;
    return iA.compareTo(iB);
  });

  return List.generate(activeMatches.length, (index) {
    final m = activeMatches[index];
    final rawStatus = (m['status']?.toString() ?? '').toUpperCase();
    final tableId = m['tableId']?.toString();
    final hasNamedTable = tableId != null && tableNames.containsKey(tableId);

    final tableNumber = hasNamedTable
        ? tableNames[tableId]!.toUpperCase()
        : 'TABLE ${index + 1}';

    final stageName = m['bracketName']?.toString().isNotEmpty == true
        ? m['bracketName'].toString()
        : (hasNamedTable ? 'Main Stage' : 'Arena Table ${index + 1}');

    String statusLabel;
    if (rawStatus == 'IN_PROGRESS') {
      statusLabel = 'IN BOUT';
    } else if (rawStatus == 'CALLED') {
      statusLabel = 'ON DECK';
    } else {
      statusLabel = 'READY';
    }

    final isLive = rawStatus == 'IN_PROGRESS';

    final div = (m['division']?.toString() ?? '').toUpperCase();
    final wt = (m['weightClass']?.toString() ?? '').toUpperCase();
    final arm = (m['arm']?.toString() ?? '').toUpperCase();

    String weightClassFormatted;
    if (wt.isNotEmpty && arm.isNotEmpty) {
      weightClassFormatted = '$wt · $arm ARM';
    } else if (wt.isNotEmpty) {
      weightClassFormatted = wt;
    } else if (div.isNotEmpty && arm.isNotEmpty) {
      weightClassFormatted = '$div · $arm ARM';
    } else {
      weightClassFormatted = m['bracketName']?.toString() ?? 'OPEN CATEGORY';
    }

    return {
      'id': m['id'],
      'bracketId': m['bracketId'],
      'tableNumber': tableNumber,
      'stageName': stageName,
      'status': statusLabel,
      'rawStatus': rawStatus,
      'isLive': isLive,
      'weightClass': weightClassFormatted,
      'division': div,
      'arm': arm,
      'rawWeightClass': wt,
      'redCornerName': m['athleteAName']?.toString() ?? 'TBD',
      'redCornerCountry': m['athleteACountry']?.toString() ?? '',
      'blueCornerName': m['athleteBName']?.toString() ?? 'TBD',
      'blueCornerCountry': m['athleteBCountry']?.toString() ?? '',
      'round': m['round'],
      'matchIndex': m['matchIndex'],
    };
  });
});

// =============================================================================
// SANCTIONING ORGANIZATIONS & LEAGUES PROVIDERS
// =============================================================================

final organizationsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(organizationRepositoryProvider);
  return repo.getFeaturedOrganizations();
});

final allOrganizationsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(organizationRepositoryProvider);
  return repo.getOrganizations();
});

final organizationDetailProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, orgId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(organizationRepositoryProvider);
  return repo.getOrganizationById(orgId);
});

final organizationEventsProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, orgId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(organizationRepositoryProvider);
  return repo.getOrganizationEvents(orgId);
});

final organizationChampionsProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, orgId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(organizationRepositoryProvider);
  return repo.getOrganizationChampions(orgId);
});

final organizationOfficialsProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, orgId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(organizationRepositoryProvider);
  return repo.getPublicOrganizationOfficials(orgId);
});

// =============================================================================
// ATHLETE COMPETITIONS PROVIDER
// =============================================================================

final myRegistrationsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  final auth = ref.watch(authProvider);
  final athleteId = auth.userProfile?['id']?.toString();
  return repo.getMyRegistrations(athleteId: athleteId);
});

// =============================================================================
// MANUAL PKR TOURNAMENT PAYMENT PROVIDERS (v1)
// =============================================================================

final athletePaymentOptionsProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getAthletePaymentOptions(eventId: eventId);
});

final organizerPaymentConfigProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.getEventPaymentConfig(eventId: eventId);
});

final eventPkrPaymentsProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, eventId) async {
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(tournamentRepositoryProvider);
  return repo.listEventPkrPayments(eventId: eventId);
});
