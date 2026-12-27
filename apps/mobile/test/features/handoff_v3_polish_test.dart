import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/offline_sync.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/utils/display_formatters.dart';
import 'package:mobile/core/widgets/full_screen_media_viewer.dart';
import 'package:mobile/core/widgets/mythic_fighter_avatar.dart';
import 'package:mobile/core/widgets/organization_crest_avatar.dart';
import 'package:mobile/core/widgets/sync_status_pill.dart';
import 'package:mobile/features/match/models/match_dossier_models.dart';
import 'package:mobile/features/sharing/widgets/share_card_preview_sheet.dart';
import 'package:mobile/features/training/screens/techniques_coming_soon_screen.dart';
import 'package:mocktail/mocktail.dart';

void main() {
  group('Handoff v3 — Display Formatters & Favorability Disambiguation', () {
    test('disambiguates shared first names in Tale of the Tape favorability', () {
      final fav = resolveTapeComparisonFavorability(
        redElo: 1047,
        blueElo: 1040,
        redName: 'Muhammad Hamad Latif',
        blueName: 'Muhammad Latif',
      );
      expect(fav.isEven, isFalse);
      expect(fav.redFavored, isTrue);
      expect(fav.eloDiff, 7);
      expect(fav.headline, isNot('Muhammad'));
      expect(fav.headline, contains('Hamad'));
    });

    test('preserves concise first name when competitors have distinct first names', () {
      final fav = resolveTapeComparisonFavorability(
        redElo: 1200,
        blueElo: 1120,
        redName: 'Zain Khan',
        blueName: 'Omar Butt',
      );
      expect(fav.headline, 'Zain');
    });

    test('normalizes verbose region names to compact tokens', () {
      expect(
        ArmSphereFormatters.formatCompactRegion('Khyber Pakhtunkhwa'),
        'KPK',
      );
      expect(ArmSphereFormatters.formatCompactRegion('kpk'), 'KPK');
      expect(
        ArmSphereFormatters.formatCompactRegion('Islamabad Capital Territory'),
        'Islamabad',
      );
      expect(
        ArmSphereFormatters.formatCompactRegion('Azad Jammu and Kashmir'),
        'AJK',
      );
      expect(ArmSphereFormatters.formatCompactRegion('Punjab'), 'Punjab');
    });
  });

  group('Handoff v3 — ShareCardPreviewSheet copy toggle', () {
    testWidgets('hides Copy Link when showCopyAction is false', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: Scaffold(
            body: ShareCardPreviewSheet(
              sheetTitle: 'SHARE MATCHUP CARD',
              fileBaseName: 'matchup_test',
              shareCaption: 'Test caption',
              copyableUrl: 'https://armsphere.app/match/1',
              showCopyAction: false,
              cardBuilder: (_) => const SizedBox(
                width: 180,
                height: 320,
                child: ColoredBox(color: Colors.black),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('share_card_native_share_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('share_card_save_image_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('share_card_copy_action_btn')),
        findsNothing,
      );
    });
  });

  group('Handoff v3 — FullScreenMediaViewer & OrganizationCrestAvatar', () {
    testWidgets('opens viewer on crest tap and closes cleanly with zero BackdropFilter', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: const Scaffold(
            body: Center(
              child: OrganizationCrestAvatar(
                organizationName: 'Pakistan Armwrestling League',
                abbreviation: 'PAL',
                size: 48,
                enableFullScreenViewer: true,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(OrganizationCrestAvatar));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('full_screen_media_viewer')),
        findsOneWidget,
      );
      expect(find.text('Pakistan Armwrestling League'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('media_viewer_close_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('full_screen_media_viewer')),
        findsNothing,
      );
    });

    testWidgets('FullScreenMediaViewer triggers optional action callback', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: FullScreenMediaViewer(
            title: 'Test Athlete',
            fallbackMonogram: 'TA',
            actionLabel: 'View Passport',
            onActionPressed: () => tapped = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('media_viewer_action_btn')));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });
  });

  group('Handoff v3 — SyncStatusPill & TechniquesComingSoonScreen', () {
    testWidgets('SyncStatusPill stays hidden when offline queue is empty/unavailable', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const Scaffold(
              body: Center(child: SyncStatusPill()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('sync_pill_hidden')),
        findsOneWidget,
      );
    });

    testWidgets('TechniquesComingSoonScreen showcases TABLE CLASH 3D with zero discipline cards', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            athleteProfileProvider.overrideWith(
              () => _StubAthleteProfileNotifier(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const TechniquesComingSoonScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('TABLE CLASH 3D'), findsOneWidget);
      expect(find.text('Exercises & Techniques'), findsOneWidget);
      expect(find.text('Toproll'), findsNothing);
      expect(find.text('Backpressure'), findsNothing);
    });

    testWidgets('MythicFighterAvatar opens FullScreenMediaViewer when enabled', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: const Scaffold(
            body: Center(
              child: MythicFighterAvatar(
                initial: 'HL',
                size: 48,
                enableFullScreenViewer: true,
                fullScreenTitle: 'Hamad Latif',
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(MythicFighterAvatar));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('full_screen_media_viewer')),
        findsOneWidget,
      );
      expect(find.text('Hamad Latif'), findsOneWidget);
    });

    testWidgets('SyncStatusPill displays failed count and opens review sheet', (tester) async {
      final fakeHive = _InMemoryHiveStorage();
      await fakeHive.enqueueAction(
        actionType: 'UPDATE_ORGANIZATION_PROFILE',
        endpoint: '/organizations/org_1',
        method: 'PATCH',
        payload: <String, dynamic>{'city': 'Rawalpindi'},
        ownerId: 'org_1',
      );
      final id = fakeHive.getQueueItems().first['id'].toString();
      await fakeHive.markQueueItemFailed(
        id,
        errorReason: 'Validation error on city.',
        statusCode: 422,
      );

      final fakeDio = _MockDioClient();
      final fakeManager = OfflineSyncManager(
        dioClient: fakeDio,
        hiveStorage: fakeHive,
      )..setActiveScope(orgId: 'org_1');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hiveStorageProvider.overrideWithValue(fakeHive),
            offlineSyncManagerProvider.overrideWithValue(fakeManager),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const Scaffold(
              body: Center(child: SyncStatusPill()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 failed — review'), findsOneWidget);
      await tester.tap(find.text('1 failed — review'));
      await tester.pumpAndSettle();

      expect(find.text('OFFLINE SYNC QUEUE'), findsOneWidget);
      expect(find.text('Validation error on city.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Discard'), findsOneWidget);
      fakeManager.dispose();
    });
  });

  group('Fix Round — Zero-loss OfflineSyncManager', () {
    test('pauses items after 10 retries instead of deleting them', () async {
      final hive = _InMemoryHiveStorage();
      final dioClient = _MockDioClient();
      final conn = _MockConnectivity();
      when(() => dioClient.connectivity).thenReturn(conn);
      when(() => conn.checkConnectivity())
          .thenAnswer((_) async => ConnectivityResult.wifi);
      when(() => conn.onConnectivityChanged)
          .thenAnswer((_) => const Stream<ConnectivityResult>.empty());

      await hive.enqueueAction(
        actionType: 'UPDATE_ORGANIZATION_PROFILE',
        endpoint: '/organizations/org_a',
        method: 'PATCH',
        payload: <String, dynamic>{'bio': 'Keep me'},
        ownerId: 'org_a',
      );
      final itemId = hive.getQueueItems().first['id'].toString();
      for (int i = 0; i < 10; i++) {
        await hive.incrementRetryCount(itemId);
      }

      final manager = OfflineSyncManager(
        dioClient: dioClient,
        hiveStorage: hive,
      );
      await manager.syncQueue(activeOrgId: 'org_a');

      final items = hive.getQueueItems();
      expect(items.length, 1);
      expect(items.first['status'], 'FAILED_NEEDS_ATTENTION');
      manager.dispose();
    });

    test('never replays another owner or org queued edit', () async {
      final hive = _InMemoryHiveStorage();
      final dioClient = _MockDioClient();
      final conn = _MockConnectivity();
      final dio = _MockDio();
      when(() => dioClient.connectivity).thenReturn(conn);
      when(() => dioClient.dio).thenReturn(dio);
      when(() => conn.checkConnectivity())
          .thenAnswer((_) async => ConnectivityResult.wifi);
      when(() => conn.onConnectivityChanged)
          .thenAnswer((_) => const Stream<ConnectivityResult>.empty());

      await hive.enqueueAction(
        actionType: 'UPDATE_ORGANIZATION_PROFILE',
        endpoint: '/organizations/org_a',
        method: 'PATCH',
        payload: <String, dynamic>{'bio': 'Org A only'},
        ownerId: 'org_a',
      );

      final manager = OfflineSyncManager(
        dioClient: dioClient,
        hiveStorage: hive,
      );
      await manager.syncQueue(activeOrgId: 'org_b');

      expect(hive.getQueueItems().length, 1);
      expect(hive.getQueueItems().first['status'], 'PENDING');
      verifyNever(
        () => dio.patch<dynamic>(
          any(),
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      );
      manager.dispose();
    });

    test('pauses HTTP 422 visibly and keeps HTTP 429 pending for retry', () async {
      final hive = _InMemoryHiveStorage();
      final dioClient = _MockDioClient();
      final conn = _MockConnectivity();
      final dio = _MockDio();
      when(() => dioClient.connectivity).thenReturn(conn);
      when(() => dioClient.dio).thenReturn(dio);
      when(() => conn.checkConnectivity())
          .thenAnswer((_) async => ConnectivityResult.wifi);
      when(() => conn.onConnectivityChanged)
          .thenAnswer((_) => const Stream<ConnectivityResult>.empty());

      await hive.enqueueAction(
        actionType: 'UPDATE_ORGANIZATION_PROFILE',
        endpoint: '/organizations/org_1',
        method: 'PATCH',
        payload: <String, dynamic>{'city': 'Invalid'},
        ownerId: 'org_1',
      );
      final reqOpts = RequestOptions(path: '/organizations/org_1');
      when(
        () => dio.patch<dynamic>(
          '/organizations/org_1',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: reqOpts,
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: reqOpts,
            statusCode: 422,
            data: <String, dynamic>{'message': 'City rejected'},
          ),
        ),
      );

      final manager = OfflineSyncManager(
        dioClient: dioClient,
        hiveStorage: hive,
      );
      await manager.syncQueue(activeOrgId: 'org_1');

      expect(hive.getQueueItems().length, 1);
      expect(hive.getQueueItems().first['status'], 'FAILED_NEEDS_ATTENTION');
      expect(hive.getQueueItems().first['lastError'], 'City rejected');

      final id = hive.getQueueItems().first['id'].toString();
      await hive.resetQueueItemForRetry(id);
      when(
        () => dio.patch<dynamic>(
          '/organizations/org_1',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: reqOpts,
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: reqOpts,
            statusCode: 429,
          ),
        ),
      );

      await manager.syncQueue(activeOrgId: 'org_1');
      expect(hive.getQueueItems().length, 1);
      expect(hive.getQueueItems().first['status'], 'PENDING');
      expect(hive.getQueueItems().first['retryCount'], 1);
      manager.dispose();
    });
  });
}

class _MockDioClient extends Mock implements DioClient {}

class _MockDio extends Mock implements Dio {}

class _MockConnectivity extends Mock implements Connectivity {}

class _InMemoryHiveStorage extends HiveStorage {
  final Map<String, Map<String, dynamic>> _items =
      <String, Map<String, dynamic>>{};
  final Set<String> _completed = <String>{};
  int _seq = 0;

  @override
  Future<Map<String, dynamic>> enqueueAction({
    required String actionType,
    required String endpoint,
    required Map<String, dynamic> payload,
    required String method,
    String? idempotencyKey,
    String? ownerId,
  }) async {
    _seq++;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final key = idempotencyKey ?? 'idem_${actionType}_${ts}_$_seq';
    final id = '${actionType}_${ts}_$_seq';
    final item = <String, dynamic>{
      'id': id,
      'idempotencyKey': key,
      'actionType': actionType,
      'endpoint': endpoint,
      'payload': <String, dynamic>{...payload, 'idempotencyKey': key},
      'method': method,
      'timestamp': ts,
      'sequence': _seq,
      'retryCount': 0,
      'status': 'PENDING',
      if (ownerId != null && ownerId.isNotEmpty) 'ownerId': ownerId,
    };
    _items[id] = item;
    return item;
  }

  @override
  List<Map<String, dynamic>> getQueueItems() =>
      _items.values.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  Future<void> removeQueueItem(String id) async => _items.remove(id);

  @override
  Future<void> incrementRetryCount(String id) async {
    final cur = _items[id];
    if (cur == null) return;
    cur['retryCount'] = ((cur['retryCount'] as num?)?.toInt() ?? 0) + 1;
  }

  @override
  Future<void> markQueueItemFailed(
    String id, {
    required String errorReason,
    int? statusCode,
  }) async {
    final cur = _items[id];
    if (cur == null) return;
    cur['status'] = 'FAILED_NEEDS_ATTENTION';
    cur['lastError'] = errorReason;
    if (statusCode != null) cur['lastStatusCode'] = statusCode;
  }

  @override
  Future<void> resetQueueItemForRetry(String id) async {
    final cur = _items[id];
    if (cur == null) return;
    cur['status'] = 'PENDING';
    cur['retryCount'] = 0;
    cur.remove('lastError');
    cur.remove('lastStatusCode');
  }

  @override
  Future<void> markQueueItemConflict(
    String id,
    Map<String, dynamic> conflictPayload,
  ) async {
    final cur = _items[id];
    if (cur == null) return;
    cur['status'] = 'CONFLICT_NEEDS_REVIEW';
    cur['conflictPayload'] = conflictPayload;
  }

  @override
  bool isIdempotencyKeyCompleted(String idempotencyKey) =>
      _completed.contains(idempotencyKey);

  @override
  Future<void> markIdempotencyKeyCompleted(String idempotencyKey) async =>
      _completed.add(idempotencyKey);
}

class _StubAthleteProfileNotifier extends AthleteProfileNotifier {
  @override
  Future<Map<String, dynamic>> build() async => const <String, dynamic>{
        'id': 'ath_stub_1',
      };
}
