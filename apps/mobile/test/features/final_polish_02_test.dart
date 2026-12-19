import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/theme/armsphere_theme_tokens.dart';
import 'package:mobile/core/utils/display_formatters.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/core/providers/organization_session_provider.dart';
import 'package:mobile/features/referee/screens/referee_screens.dart';
import 'package:mobile/features/tournament/screens/tournament_operator_dashboard_screen.dart';
import 'package:mobile/features/tournament/screens/tournament_screens.dart';
import 'package:mobile/features/tournament/services/tournament_offline_store.dart';
import 'package:mocktail/mocktail.dart';

class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrganizationSessionNotifier
    extends StateNotifier<OrganizationSessionState>
    implements OrganizationSessionNotifier {
  _FakeOrganizationSessionNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> _events;
  _FakeTournamentNotifier(this._events);

  @override
  Future<List<Map<String, dynamic>>> build() async => _events;
}

class _FakeHiveStorage extends HiveStorage {
  final Map<String, dynamic> _store = <String, dynamic>{};

  @override
  Future<void> cacheData(String key, dynamic value) async {
    _store[key] = value;
  }

  @override
  dynamic getCachedData(String key) => _store[key];

  @override
  Future<void> evictCache(String key) async {
    _store.remove(key);
  }

  @override
  Future<void> evictByPrefix(String prefix) async {
    _store.removeWhere((k, _) => k.startsWith(prefix));
  }
}

class _MockDioClient extends Mock implements DioClient {}

class _MockAthleteRepository extends Mock implements AthleteRepository {}

Future<void> _setViewport(
  WidgetTester tester,
  Size logicalSize, {
  double dpr = 2.0,
}) async {
  tester.view.physicalSize = logicalSize * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  setUp(() {
    TournamentOfflineStore.resetMemoryForTests();
  });

  group('FINAL-POLISH-02: Duplicate Event Card Prevention', () {
    test('replaceReleasedTournamentId atomically swaps draft_* with server UUID',
        () async {
      final hive = _FakeHiveStorage();
      await TournamentOfflineStore.upsertReleasedTournament(hive, {
        'id': 'draft_fp02_999',
        'name': 'Bazu E Pakistan',
        'organizationId': 'org-pal',
        'organizationName': 'Pakistan Armwrestling League',
        'status': 'REGISTRATION_OPEN',
        'isReleased': true,
        'city': 'Lahore',
        'province': 'Punjab',
        'venue': 'Alhamra Hall',
      });

      await TournamentOfflineStore.replaceReleasedTournamentId(
        hive,
        oldId: 'draft_fp02_999',
        serverTournament: {
          'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
          'name': 'Bazu E Pakistan',
          'organizationId': 'org-pal',
          'organizationName': 'Pakistan Armwrestling League',
          'status': 'PUBLISHED',
          'isReleased': true,
          'city': 'Lahore',
          'province': 'Punjab',
          'venue': 'Alhamra Hall',
          'step1Config': {'clientDraftId': 'draft_fp02_999'},
        },
      );

      final all = TournamentOfflineStore.getAllReleasedTournaments(hive: hive);
      final matches =
          all.where((e) => e['name'] == 'Bazu E Pakistan').toList();
      expect(matches.length, 1);
      expect(matches.first['id'], 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    });

    test('getAllReleasedTournaments self-heals shadowed draft_* entries',
        () async {
      final hive = _FakeHiveStorage();
      await TournamentOfflineStore.upsertReleasedTournament(hive, {
        'id': 'draft_shadow_1',
        'name': 'Bazu E Pakistan',
        'organizationId': 'org-pal',
        'organizationName': 'Pakistan Armwrestling League',
        'status': 'REGISTRATION_OPEN',
        'isReleased': true,
        'city': 'Lahore',
        'province': 'Punjab',
        'venue': 'Alhamra Hall',
      });

      final all = TournamentOfflineStore.getAllReleasedTournaments(
        hive: hive,
        serverEvents: [
          {
            'id': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
            'name': 'Bazu E Pakistan',
            'organizationId': 'org-pal',
            'organizationName': 'Pakistan Armwrestling League',
            'status': 'PUBLISHED',
            'isReleased': true,
            'city': 'Lahore',
            'province': 'Punjab',
            'venue': 'Alhamra Hall',
            'step1Config': {'clientDraftId': 'draft_shadow_1'},
          },
        ],
      );

      final matches =
          all.where((e) => e['name'] == 'Bazu E Pakistan').toList();
      expect(matches.length, 1);
      expect(matches.first['id'], 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
    });
  });

  group('FINAL-POLISH-02: Federation Abbreviation Formatting', () {
    test('maps known federations, explicit short codes, and uppercase initials',
        () {
      expect(
        ArmSphereFormatters.formatOrganizationAbbreviation(
          'Pakistan Armwrestling League',
        ),
        'PAL',
      );
      expect(
        ArmSphereFormatters.formatOrganizationAbbreviation(
          'Pakistan Armwrestling Federation',
        ),
        'PAF',
      );
      expect(
        ArmSphereFormatters.formatOrganizationAbbreviation(
          'Custom Regional League',
          explicitAbbreviation: 'CRL',
        ),
        'CRL',
      );
      expect(
        ArmSphereFormatters.formatOrganizationAbbreviation(
          'Sindh Iron Pullers Union',
        ),
        'SIPU',
      );
    });

    testWidgets('TournamentDetailScreen displays PAL instead of truncating',
        (tester) async {
      await _setViewport(tester, const Size(360, 800));
      final hive = _FakeHiveStorage();
      final eventId = 'pal-event-fp02';
      final eventMap = <String, dynamic>{
        'id': eventId,
        'name': 'Bazu E Pakistan',
        'organizationId': 'org-pal',
        'organizationName': 'Pakistan Armwrestling League',
        'status': 'PUBLISHED',
        'isReleased': true,
        'city': 'Lahore',
        'province': 'Punjab',
        'venue': 'Alhamra Hall',
        'startDate': DateTime.now().add(const Duration(days: 14)).toIso8601String(),
        'endDate': DateTime.now().add(const Duration(days: 15)).toIso8601String(),
        'registrationStart':
            DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
        'registrationEnd':
            DateTime.now().add(const Duration(days: 10)).toIso8601String(),
        'capacity': 64,
        'entryFeePkr': 2000,
      };
      await TournamentOfflineStore.upsertReleasedTournament(hive, eventMap);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dioClientProvider.overrideWithValue(_MockDioClient()),
            hiveStorageProvider.overrideWithValue(hive),
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                AuthState(
                  status: AuthStatus.authenticated,
                  activeRole: 'ATHLETE',
                  userProfile: {'id': 'ath-fp02', 'displayName': 'Hamad'},
                ),
              ),
            ),
            tournamentProvider
                .overrideWith(() => _FakeTournamentNotifier([eventMap])),
            eventDetailProvider(eventId).overrideWith((ref) async => eventMap),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: TournamentDetailScreen(tournamentId: eventId),
          ),
        ),
      );
      // Bounded pumps: the detail screen runs a 1s periodic countdown ticker,
      // so pumpAndSettle would never settle. Stay under 1s of fake time.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('PAL'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('FINAL-POLISH-02: Draft Modal, Blank Defaults & Hub Polish', () {
    testWidgets(
        'New Tournament Draft omits Format (Optional), creates blank city/province/venue, and Hub AppBar shows only title',
        (tester) async {
      await _setViewport(tester, const Size(360, 800));
      final hive = _FakeHiveStorage();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dioClientProvider.overrideWithValue(_MockDioClient()),
            hiveStorageProvider.overrideWithValue(hive),
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                AuthState(
                  status: AuthStatus.authenticated,
                  activeRole: 'TOURNAMENT_OPERATOR',
                  userProfile: {
                    'id': 'op-fp02',
                    'displayName': 'PAL Operator',
                    'city': 'Rawalpindi',
                    'province': 'KPK',
                  },
                ),
              ),
            ),
            organizationSessionProvider.overrideWith(
              (ref) => _FakeOrganizationSessionNotifier(
                const OrganizationSessionState(
                  orgId: 'org-pal',
                  orgName: 'Pakistan Armwrestling League',
                  city: 'Rawalpindi',
                  province: 'KPK',
                  isOnboarded: true,
                  isAuthenticated: true,
                ),
              ),
            ),
            tournamentProvider
                .overrideWith(() => _FakeTournamentNotifier(const [])),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const TournamentOperatorDashboardScreen(
              organizationId: 'org-pal',
              organizationName: 'Pakistan Armwrestling League',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open New Tournament Draft modal
      final createBtn = find.text('CREATE TOURNAMENT');
      expect(createBtn, findsOneWidget);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(find.text('Format (Optional)'), findsNothing);
      expect(find.text('Tournament Name *'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Bazu E Pakistan',
      );
      await tester.tap(find.text('Create Draft'));
      await tester.pumpAndSettle();

      // Hub AppBar shows only tournament name (no TOURNAMENT HUB eyebrow)
      expect(find.text('TOURNAMENT HUB'), findsNothing);
      expect(find.text('Bazu E Pakistan'), findsWidgets);
      expect(find.text('Venue & City Pending'), findsWidgets);
      expect(find.textContaining('Arena Venue'), findsNothing);
      expect(find.textContaining('Steps Ready'), findsNothing);
      expect(find.textContaining('Ready • Missing Info'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('FINAL-POLISH-02: Referee Scorepad Competitor QR & Search', () {
    testWidgets(
        'SELECT TABLE COMPETITOR renders QR scanner button, preloads roster, and filters 1-char "h"',
        (tester) async {
      await _setViewport(tester, const Size(360, 800));
      final mockAthleteRepo = _MockAthleteRepository();
      final roster = <Map<String, dynamic>>[
        {
          'id': 'ath-hamad',
          'userId': 'ath-hamad',
          'displayName': 'Hamad Latif',
          'weightClass': '80 KG',
          'province': 'Punjab',
        },
        {
          'id': 'ath-zain',
          'userId': 'ath-zain',
          'displayName': 'Zain Butt',
          'weightClass': '90 KG',
          'province': 'Punjab',
        },
      ];
      when(
        () => mockAthleteRepo.searchAthletes(any()),
      ).thenAnswer((inv) async {
        final q = (inv.positionalArguments.first as String).trim().toLowerCase();
        if (q.isEmpty) return roster;
        return roster
            .where((a) =>
                a['displayName'].toString().toLowerCase().contains(q))
            .toList();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dioClientProvider.overrideWithValue(_MockDioClient()),
            hiveStorageProvider.overrideWithValue(_FakeHiveStorage()),
            athleteRepositoryProvider.overrideWithValue(mockAthleteRepo),
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                AuthState(
                  status: AuthStatus.authenticated,
                  activeRole: 'REFEREE',
                  userProfile: {
                    'id': 'ref-fp02',
                    'displayName': 'Referee One',
                  },
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const MatchSubmissionScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final redCornerPicker = find.text('+ Red Corner');
      expect(redCornerPicker, findsOneWidget);
      await tester.tap(redCornerPicker);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('scorepad_competitor_qr_scan_btn')),
        findsOneWidget,
      );
      expect(find.text('Hamad Latif'), findsOneWidget);
      expect(find.text('Zain Butt'), findsOneWidget);

      await tester.enterText(
        find.byType(TextField).last,
        'h',
      );
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pumpAndSettle();

      expect(find.text('Hamad Latif'), findsOneWidget);
      expect(find.text('Zain Butt'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
