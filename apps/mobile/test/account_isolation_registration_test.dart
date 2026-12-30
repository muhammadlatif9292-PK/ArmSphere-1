import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/offline_sync.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/features/tournament/services/tournament_offline_store.dart';

class _MockDioClient extends Mock implements DioClient {}
class _MockConnectivity extends Mock implements Connectivity {}

class _FakeHiveStorage implements HiveStorage {
  final Map<String, dynamic> cache = <String, dynamic>{};
  final List<Map<String, dynamic>> queue = <Map<String, dynamic>>[];

  @override
  Future<void> initialize() async {}

  @override
  Future<void> cacheData(String key, dynamic value) async => cache[key] = value;

  @override
  dynamic getCachedData(String key) => cache[key];

  @override
  Future<void> evictCache(String key) async => cache.remove(key);

  @override
  Future<void> evictByPrefix(String prefix) async {
    cache.removeWhere((k, _) => k.startsWith(prefix));
  }

  @override
  Future<void> clearAllCaches() async => cache.clear();

  @override
  Future<Map<String, dynamic>> enqueueAction({
    required String actionType,
    required String endpoint,
    required Map<String, dynamic> payload,
    required String method,
    String? idempotencyKey,
    String? ownerId,
  }) async {
    final trimmedOwner = ownerId?.trim() ?? '';
    final item = <String, dynamic>{
      'id': 'q_${queue.length + 1}',
      'idempotencyKey': idempotencyKey ?? 'idem_${queue.length + 1}',
      'actionType': actionType,
      'endpoint': endpoint,
      'payload': payload,
      'method': method,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'sequence': queue.length + 1,
      'retryCount': 0,
      'status': 'PENDING',
      if (trimmedOwner.isNotEmpty) 'ownerId': trimmedOwner,
    };
    queue.add(item);
    return item;
  }

  @override
  List<Map<String, dynamic>> getQueueItems() =>
      queue.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeHiveStorage hive;

  setUp(() {
    hive = _FakeHiveStorage();
    TournamentOfflineStore.resetMemoryForTests();
  });

  tearDown(() {
    TournamentOfflineStore.resetMemoryForTests();
  });

  Map<String, dynamic> baseEvent({
    int registeredCount = 0,
    List<Map<String, dynamic>> appliedAthletes = const [],
    bool? isRegistered,
    Map<String, dynamic>? myRegistration,
  }) {
    return <String, dynamic>{
      'id': 'evt_shared_1',
      'name': 'Lahore Open 2026',
      'status': 'REGISTRATION_OPEN',
      'isReleased': true,
      'registeredCount': registeredCount,
      'appliedAthletes': appliedAthletes,
      if (isRegistered != null) 'isRegistered': isRegistered,
      if (myRegistration != null) 'myRegistration': myRegistration,
      'weightCategories': [
        {
          'id': 'wc_open',
          'label': 'Open',
          'weightLabel': 'Open',
          'division': 'SENIOR',
          'arm': 'RIGHT',
          'enabled': true,
        },
      ],
    };
  }

  test('online submit caches under per-user key, strips shared viewer flags, and does not enqueue offline sync', () async {
    await TournamentOfflineStore.upsertReleasedTournament(hive, baseEvent());

    final entryA = await TournamentOfflineStore.submitAthleteApplicationOfflineSafe(
      hive: hive,
      tournamentId: 'evt_shared_1',
      athleteId: 'ath_a',
      userId: 'user_a',
      athleteName: 'Athlete A',
      weightClass: 'Open',
      arm: 'RIGHT',
      guestCount: 0,
      queueOfflineSync: false,
    );

    expect(entryA['offlineQueued'], isFalse);
    expect(hive.queue, isEmpty);
    expect(hive.cache.containsKey('local_my_registrations'), isFalse);
    expect(
      hive.cache[TournamentOfflineStore.localRegistrationsKeyFor('user_a')],
      isA<List>(),
    );

    final sharedRaw =
        hive.cache['global_released_tournaments_v1'] as List<dynamic>;
    final sharedTournament = Map<String, dynamic>.from(sharedRaw.first as Map);
    expect(sharedTournament.containsKey('isRegistered'), isFalse);
    expect(sharedTournament.containsKey('myRegistration'), isFalse);
    expect(sharedTournament.containsKey('userRegistered'), isFalse);
    expect(sharedTournament.containsKey('userRegistration'), isFalse);
  });

  test('offline submit scopes queued action with ownerId', () async {
    await TournamentOfflineStore.upsertReleasedTournament(hive, baseEvent());

    final entryA = await TournamentOfflineStore.submitAthleteApplicationOfflineSafe(
      hive: hive,
      tournamentId: 'evt_shared_1',
      athleteId: 'ath_a',
      userId: 'user_a',
      athleteName: 'Athlete A',
      weightClass: 'Open',
      arm: 'RIGHT',
      guestCount: 0,
      queueOfflineSync: true,
    );

    expect(entryA['offlineQueued'], isTrue);
    expect(hive.queue.length, equals(1));
    expect(hive.queue.first['ownerId'], equals('user_a'));
    expect(hive.queue.first['actionType'], equals('SUBMIT_ATHLETE_APPLICATION'));
  });

  test('Account B sees count 1 from Account A but never sees itself as registered', () async {
    final regA = <String, dynamic>{
      'id': 'reg_a_1',
      'registrationId': 'reg_a_1',
      'eventId': 'evt_shared_1',
      'athleteId': 'ath_a',
      'userId': 'user_a',
      'athleteName': 'Athlete A',
      'profileQrCode': 'ARMSPHERE-ATHLETE-QR:user_a',
      'weightClass': 'Open',
      'arm': 'RIGHT',
      'status': 'CONFIRMED',
    };

    // Account A views event carrying its own myRegistration
    final forA = TournamentOfflineStore.getReleasedTournamentById(
      hive: hive,
      tournamentId: 'evt_shared_1',
      serverEvents: [
        baseEvent(
          registeredCount: 1,
          appliedAthletes: [regA],
          isRegistered: true,
          myRegistration: regA,
        ),
      ],
    )!;
    expect(
      TournamentOfflineStore.findAthleteRegistrationForTournament(
        tournament: forA,
        userProfile: const {'id': 'user_a', 'athleteId': 'ath_a'},
        hive: hive,
      ),
      isNotNull,
    );

    // Switch session to Account B (clears memory & Hive caches)
    TournamentOfflineStore.clearUserSessionMemory();
    await hive.clearAllCaches();

    // Server returns genuine count 1 (Account A) and explicitly null myRegistration for B
    final forB = TournamentOfflineStore.getReleasedTournamentById(
      hive: hive,
      tournamentId: 'evt_shared_1',
      serverEvents: [
        baseEvent(
          registeredCount: 1,
          appliedAthletes: [regA],
          isRegistered: false,
          myRegistration: null,
        ),
      ],
    )!;

    expect(forB['registeredCount'], equals(1));
    expect(forB['isRegistered'], isFalse);
    expect(forB['myRegistration'], isNull);

    final resolvedForB =
        TournamentOfflineStore.findAthleteRegistrationForTournament(
      tournament: forB,
      userProfile: const {'id': 'user_b', 'athleteId': 'ath_b'},
      hive: hive,
    );
    expect(resolvedForB, isNull);
  });

  test('even without session clear, stale cached myRegistration never leaks to Account B', () async {
    final regA = <String, dynamic>{
      'id': 'reg_a_1',
      'registrationId': 'reg_a_1',
      'eventId': 'evt_shared_1',
      'athleteId': 'ath_a',
      'userId': 'user_a',
      'profileQrCode': 'ARMSPHERE-ATHLETE-QR:user_a',
      'weightClass': 'Open',
      'arm': 'RIGHT',
      'status': 'CONFIRMED',
    };

    // Returned copy for A has myRegistration, but internal static cache strips it.
    TournamentOfflineStore.getAllReleasedTournaments(
      hive: hive,
      serverEvents: [
        baseEvent(
          registeredCount: 1,
          appliedAthletes: [regA],
          isRegistered: true,
          myRegistration: regA,
        ),
      ],
    );

    final freshForB = TournamentOfflineStore.getReleasedTournamentById(
      hive: hive,
      tournamentId: 'evt_shared_1',
    )!;
    expect(freshForB.containsKey('myRegistration'), isFalse);
    expect(freshForB.containsKey('isRegistered'), isFalse);
    expect(freshForB['registeredCount'], equals(1));

    // Even if a caller directly passes Account A's myRegistration map, fail closed for B.
    final spoofedMap = <String, dynamic>{
      ...freshForB,
      'myRegistration': regA,
    };
    expect(
      TournamentOfflineStore.findAthleteRegistrationForTournament(
        tournament: spoofedMap,
        userProfile: const {'id': 'user_b', 'athleteId': 'ath_b'},
        hive: hive,
      ),
      isNull,
    );
  });

  test('findAthleteRegistrationForTournament fails closed on empty identity, athlete_me, and withdrawn status', () {
    final eventWithPlaceholder = baseEvent(
      registeredCount: 1,
      myRegistration: const {
        'id': 'reg_legacy',
        'eventId': 'evt_shared_1',
        'athleteId': 'athlete_me',
        'userId': 'athlete_me',
        'weightClass': 'Open',
        'arm': 'RIGHT',
        'status': 'CONFIRMED',
      },
    );

    // Empty viewer identity must NOT match
    expect(
      TournamentOfflineStore.findAthleteRegistrationForTournament(
        tournament: eventWithPlaceholder,
      ),
      isNull,
    );

    // Real user must NOT match legacy 'athlete_me' placeholder
    expect(
      TournamentOfflineStore.findAthleteRegistrationForTournament(
        tournament: eventWithPlaceholder,
        userProfile: const {'id': 'user_b', 'athleteId': 'ath_b'},
      ),
      isNull,
    );

    // Withdrawn registration for the same user must NOT count as active
    final withdrawnEvent = baseEvent(
      registeredCount: 0,
      myRegistration: const {
        'id': 'reg_w',
        'eventId': 'evt_shared_1',
        'athleteId': 'ath_a',
        'userId': 'user_a',
        'status': 'WITHDRAWN',
      },
    );
    expect(
      TournamentOfflineStore.findAthleteRegistrationForTournament(
        tournament: withdrawnEvent,
        userProfile: const {'id': 'user_a', 'athleteId': 'ath_a'},
      ),
      isNull,
    );
  });

  test('OfflineSyncManager hides unowned and cross-account registration mutations', () async {
    final dioClient = _MockDioClient();
    final connectivity = _MockConnectivity();
    when(() => dioClient.dio).thenReturn(Dio());
    when(() => dioClient.connectivity).thenReturn(connectivity);

    await hive.enqueueAction(
      actionType: 'SUBMIT_ATHLETE_APPLICATION',
      endpoint: '/sync/queue',
      payload: {'eventId': 'evt_shared_1'},
      method: 'POST',
    );
    await hive.enqueueAction(
      actionType: 'SUBMIT_ATHLETE_APPLICATION',
      endpoint: '/sync/queue',
      payload: {'eventId': 'evt_shared_1'},
      method: 'POST',
      ownerId: 'user_a',
    );

    final manager = OfflineSyncManager(dioClient: dioClient, hiveStorage: hive);
    expect(manager.visibleQueueItems(activeUserId: 'user_b'), isEmpty);
    expect(manager.visibleQueueItems(activeUserId: 'user_a').length, equals(1));
    manager.dispose();
  });
}
