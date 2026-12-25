import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/providers/admin_provider.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/features/admin/widgets/admin_launch_interest_sheet.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';

class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthNotifier(super.state);

  void emitState(AuthState next) => state = next;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAdminRepository implements AdminRepository {
  _FakeAdminRepository({
    required this.onList,
    required this.onExport,
  });

  final Future<Map<String, dynamic>> Function(
    String? search,
    int limit,
    String? cursor,
  ) onList;
  final Future<String> Function() onExport;

  @override
  Future<Map<String, dynamic>> getLaunchInterestSubmissions({
    String? search,
    int limit = 200,
    String? cursor,
    CancelToken? cancelToken,
  }) {
    return onList(search, limit, cursor);
  }

  @override
  Future<String> exportLaunchInterestCsv({CancelToken? cancelToken}) {
    return onExport();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingHiveStorage implements HiveStorage {
  int reads = 0;
  int writes = 0;

  @override
  dynamic getCachedData(String key) {
    reads++;
    return null;
  }

  @override
  Future<void> cacheData(String key, dynamic data) async {
    writes++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    writes++;
    return null;
  }
}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeDioClient implements DioClient {
  _FakeDioClient(this._dio);

  final Dio _dio;

  @override
  Dio get dio => _dio;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('AdminRepository never reads or writes Hive for launch interest emails or CSV', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((options) {
      if (options.path.endsWith('/export')) {
        return ResponseBody.fromString(
          'email,submitted_at_utc\n"secret@armsphere.test","2026-12-25T00:00:00.000Z"\n',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/csv'],
          },
        );
      }
      return ResponseBody.fromString(
        jsonEncode({
          'success': true,
          'data': {
            'total': 1,
            'limit': 200,
            'hasMore': false,
            'nextCursor': null,
            'items': [
              {
                'id': 'id-1',
                'email': 'secret@armsphere.test',
                'createdAt': '2026-12-25T00:00:00.000Z',
              }
            ],
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });

    final hive = _RecordingHiveStorage();
    final repo = AdminRepository(
      dioClient: _FakeDioClient(dio),
      hiveStorage: hive,
    );

    final listPayload = await repo.getLaunchInterestSubmissions(limit: 200);
    final csv = await repo.exportLaunchInterestCsv();

    expect(listPayload['total'], equals(1));
    expect(csv, contains('secret@armsphere.test'));
    expect(hive.reads, equals(0));
    expect(hive.writes, equals(0));
  });

  testWidgets('displays exact count, email list, and copies CSV', (tester) async {
    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<dynamic, dynamic>;
        copiedText = args['text']?.toString();
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final fakeRepo = _FakeAdminRepository(
      onList: (_, __, ___) async => {
        'total': 2,
        'hasMore': false,
        'nextCursor': null,
        'items': [
          {
            'id': '1',
            'email': 'one@armsphere.test',
            'createdAt': '2026-12-25T02:00:00.000Z',
          },
          {
            'id': '2',
            'email': 'two@armsphere.test',
            'createdAt': '2026-12-25T03:00:00.000Z',
          },
        ],
      },
      onExport: () async =>
          'email,submitted_at_utc\n"one@armsphere.test","2026-12-25T02:00:00.000Z"\n',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (_) => _FakeAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: const {'id': 'owner-1', 'role': 'SYSTEM_ADMIN'},
              ),
            ),
          ),
          adminRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: const MaterialApp(
          home: Scaffold(body: AdminLaunchInterestSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('LAUNCH INTEREST LIST'), findsOneWidget);
    expect(find.textContaining('2 exact submissions'), findsOneWidget);
    expect(find.textContaining('Showing 2 of 2'), findsOneWidget);
    expect(find.text('one@armsphere.test'), findsOneWidget);
    expect(find.text('two@armsphere.test'), findsOneWidget);
    expect(find.byKey(const ValueKey('admin_launch_interest_load_more')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('admin_launch_interest_copy_csv')));
    await tester.pumpAndSettle();

    expect(copiedText, contains('one@armsphere.test'));
    expect(find.text('Launch interest CSV copied to clipboard.'), findsOneWidget);
  });

  testWidgets('cursor paginates beyond 200 rows, handles mid-browse signup, refreshes cleanly, and resets cursor on search', (tester) async {
    final allRows = List<Map<String, dynamic>>.generate(
      205,
      (i) => {
        'id': 'row-${(204 - i).toString().padLeft(3, '0')}',
        'email': 'puller_${(204 - i).toString().padLeft(3, '0')}@armsphere.test',
        'createdAt': DateTime.utc(2026, 12, 25).add(Duration(seconds: 204 - i)).toIso8601String(),
      },
    );
    final recordedCalls = <String>[];
    var insertedMidBrowse = false;

    final fakeRepo = _FakeAdminRepository(
      onList: (search, limit, cursor) async {
        recordedCalls.add('${search ?? ""}|$limit|${cursor ?? "null"}');
        final q = (search ?? '').trim().toLowerCase();
        final filtered = q.isEmpty
            ? allRows
            : allRows
                .where((r) => r['email'].toString().toLowerCase().contains(q))
                .toList();

        int startIndex = 0;
        if (cursor != null && cursor.isNotEmpty) {
          final idx = filtered.indexWhere((r) => r['id'] == cursor);
          startIndex = idx >= 0 ? idx + 1 : filtered.length;
        }

        final page = filtered.skip(startIndex).take(limit).toList();
        final hasMore = startIndex + page.length < filtered.length;
        final nextCursor = hasMore && page.isNotEmpty ? page.last['id']?.toString() : null;
        return {
          'total': filtered.length,
          'hasMore': hasMore,
          'nextCursor': nextCursor,
          'items': page,
        };
      },
      onExport: () async => 'email,submitted_at_utc\n',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (_) => _FakeAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: const {'id': 'owner-1', 'role': 'SYSTEM_ADMIN'},
              ),
            ),
          ),
          adminRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: const MaterialApp(
          home: Scaffold(body: AdminLaunchInterestSheet(pageSize: 200)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('205 exact submissions'), findsOneWidget);
    expect(find.textContaining('Showing 200 of 205'), findsOneWidget);
    final loadMore = find.byKey(const ValueKey('admin_launch_interest_load_more'));
    expect(loadMore, findsOneWidget);

    // Insert a brand-new signup at the top between page 1 and page 2
    if (!insertedMidBrowse) {
      insertedMidBrowse = true;
      allRows.insert(0, {
        'id': 'row-new-top',
        'email': 'midbrowse_new@armsphere.test',
        'createdAt': DateTime.utc(2026, 12, 30).toIso8601String(),
      });
    }

    await tester.ensureVisible(loadMore);
    await tester.pumpAndSettle();
    await tester.tap(loadMore);
    await tester.pumpAndSettle();

    // Server returned remaining 5 older rows and hasMore=false -> Load More disappears!
    expect(recordedCalls, contains('|200|null'));
    expect(recordedCalls, contains('|200|row-005'));
    expect(find.textContaining('Showing 205 of 206'), findsOneWidget);
    expect(find.text('puller_000@armsphere.test'), findsOneWidget);
    expect(find.byKey(const ValueKey('admin_launch_interest_load_more')), findsNothing);
    expect(
      find.text('New submissions arrived during browsing. Tap Refresh to include them.'),
      findsOneWidget,
    );

    // Refresh loads from top and includes the new signup
    final refreshBtn = find.byKey(const ValueKey('admin_launch_interest_refresh'));
    await tester.ensureVisible(refreshBtn);
    await tester.pumpAndSettle();
    await tester.tap(refreshBtn);
    await tester.pumpAndSettle();

    expect(find.text('midbrowse_new@armsphere.test'), findsOneWidget);

    // Search resets pagination cleanly back to cursor=null
    await tester.enterText(
      find.byKey(const ValueKey('admin_launch_interest_search')),
      'puller_000',
    );
    await tester.pumpAndSettle();

    expect(recordedCalls.last, equals('puller_000|200|null'));
    expect(find.textContaining('1 exact submission'), findsOneWidget);
    expect(find.text('puller_000@armsphere.test'), findsOneWidget);
  });

  testWidgets('clears loaded emails immediately when authenticated user changes', (tester) async {
    final auth = _FakeAuthNotifier(
      AuthState(
        status: AuthStatus.authenticated,
        userProfile: const {'id': 'owner-1', 'role': 'SYSTEM_ADMIN'},
      ),
    );

    final fakeRepo = _FakeAdminRepository(
      onList: (_, __, ___) async => {
        'total': 1,
        'hasMore': false,
        'nextCursor': null,
        'items': [
          {
            'id': '1',
            'email': 'private@armsphere.test',
            'createdAt': '2026-12-25T02:00:00.000Z',
          },
        ],
      },
      onExport: () async => '',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((_) => auth),
          adminRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: const MaterialApp(
          home: Scaffold(body: AdminLaunchInterestSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('private@armsphere.test'), findsOneWidget);

    auth.emitState(
      AuthState(status: AuthStatus.unauthenticated, userProfile: null),
    );
    await tester.pumpAndSettle();
    expect(find.text('private@armsphere.test'), findsNothing);
  });

  testWidgets('renders empty state cleanly', (tester) async {
    final fakeRepo = _FakeAdminRepository(
      onList: (_, __, ___) async => {
        'total': 0,
        'hasMore': false,
        'nextCursor': null,
        'items': <Map<String, dynamic>>[],
      },
      onExport: () async => 'email,submitted_at_utc\n',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (_) => _FakeAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: const {'id': 'owner-1', 'role': 'SYSTEM_ADMIN'},
              ),
            ),
          ),
          adminRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: const MaterialApp(
          home: Scaffold(body: AdminLaunchInterestSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No interest submissions yet.'), findsOneWidget);
  });

  testWidgets('renders error state with retry button', (tester) async {
    var calls = 0;
    final fakeRepo = _FakeAdminRepository(
      onList: (_, __, ___) async {
        calls++;
        throw Exception('Forbidden');
      },
      onExport: () async => '',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (_) => _FakeAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: const {'id': 'owner-1', 'role': 'SYSTEM_ADMIN'},
              ),
            ),
          ),
          adminRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: const MaterialApp(
          home: Scaffold(body: AdminLaunchInterestSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Unable to load launch interest list'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, greaterThanOrEqualTo(2));
  });
}
