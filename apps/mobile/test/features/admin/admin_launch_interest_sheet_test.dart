import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/providers/admin_provider.dart';
import 'package:mobile/features/admin/widgets/admin_launch_interest_sheet.dart';

class _FakeAdminRepository implements AdminRepository {
  _FakeAdminRepository({
    required this.onList,
    required this.onExport,
  });

  final Future<Map<String, dynamic>> Function(String? search) onList;
  final Future<String> Function() onExport;

  @override
  Future<Map<String, dynamic>> getLaunchInterestSubmissions({
    String? search,
    int limit = 200,
    int offset = 0,
    CancelToken? cancelToken,
  }) {
    return onList(search);
  }

  @override
  Future<String> exportLaunchInterestCsv({CancelToken? cancelToken}) {
    return onExport();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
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
      onList: (_) async => {
        'total': 2,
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
    expect(find.text('one@armsphere.test'), findsOneWidget);
    expect(find.text('two@armsphere.test'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('admin_launch_interest_copy_csv')));
    await tester.pumpAndSettle();

    expect(copiedText, contains('one@armsphere.test'));
    expect(find.text('Launch interest CSV copied to clipboard.'), findsOneWidget);
  });

  testWidgets('renders empty state cleanly', (tester) async {
    final fakeRepo = _FakeAdminRepository(
      onList: (_) async => {'total': 0, 'items': <Map<String, dynamic>>[]},
      onExport: () async => 'email,submitted_at_utc\n',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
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
      onList: (_) async {
        calls++;
        throw Exception('Forbidden');
      },
      onExport: () async => '',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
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
