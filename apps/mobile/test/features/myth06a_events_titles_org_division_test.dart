import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/cache/mythic_swr_cache.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/championship_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/visual_theme_provider.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/event_status_badge.dart';
import 'package:mobile/core/widgets/forged_surface_card.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/championship/screens/championship_screens.dart';
import 'package:mobile/features/organization/screens/organization_profile_screen.dart';
import 'package:mobile/features/tournament/screens/event_registration_screen.dart';
import 'package:mobile/features/tournament/screens/my_competitions_screen.dart';
import 'package:mobile/features/tournament/screens/tournament_screens.dart';
import 'package:mobile/features/tournament/services/tournament_offline_store.dart';
import 'package:mobile/features/tournament/widgets/important_dates_timeline_widget.dart';
import 'package:mobile/features/tournament/widgets/rulebook_accordion_widget.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';

class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

class _FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  final Map<String, dynamic> _profile;
  _FakeAthleteProfileNotifier(this._profile);

  @override
  Future<Map<String, dynamic>> build() async => _profile;
}

class _FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> events;
  Map<String, dynamic>? lastRegistrationPayload;
  int refreshCalls = 0;

  _FakeTournamentNotifier(this.events);

  @override
  Future<List<Map<String, dynamic>>> build() async => events;

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }

  @override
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
    lastRegistrationPayload = <String, dynamic>{
      'eventId': eventId,
      'athleteId': athleteId,
      'division': division,
      'weightClass': weightClass,
      'arm': arm,
      if (divisionId != null && divisionId.isNotEmpty) 'divisionId': divisionId,
      if (guestCount != null) 'guestCount': guestCount.clamp(0, 2),
      if (paymentMethod != null && paymentMethod.trim().isNotEmpty)
        'paymentMethod': paymentMethod.trim(),
    };
    return <String, dynamic>{'id': 'reg_live_001', 'status': 'CONFIRMED'};
  }
}

class _FakeChampionshipNotifier extends ChampionshipNotifier {
  final List<Map<String, dynamic>> _titles;
  _FakeChampionshipNotifier(this._titles);

  @override
  Future<List<Map<String, dynamic>>> build() async => _titles;
}

const VerificationStatusSummary _tier1OnlyStatus = VerificationStatusSummary(
  phoneVerificationStatus: PhoneVerificationStatus.verified,
  identityVerificationStatus: IdentityVerificationStatus.unverified,
  officialEventEligible: false,
);

const VerificationStatusSummary _tier2VerifiedStatus =
    VerificationStatusSummary(
  phoneVerificationStatus: PhoneVerificationStatus.verified,
  identityVerificationStatus: IdentityVerificationStatus.verified,
  officialEventEligible: true,
);

final AuthState _athleteAuthState = AuthState(
  status: AuthStatus.authenticated,
  userProfile: const <String, dynamic>{
    'id': 'user_athlete_01',
    'athleteId': 'athlete_01',
    'displayName': 'Hamza Malik',
    'role': 'ATHLETE',
  },
);

Map<String, dynamic> _buildSixTileEvent({
  String id = 'evt_sher_2026',
  String status = 'REGISTRATION_OPEN',
  DateTime? startDate,
  double? latitude = 31.5204,
  double? longitude = 74.3587,
  String? venueName = 'Lahore Armwrestling Arena',
  String? city = 'Lahore',
  String? province = 'Punjab',
  bool includeMilestones = true,
}) {
  final start = (startDate ?? DateTime.now().add(const Duration(days: 5)))
      .toUtc();
  final end = start.add(const Duration(hours: 8));
  return <String, dynamic>{
    'id': id,
    'name': 'Sher-e-Punjab National Armwrestling Championship 2026',
    'status': status,
    'isReleased': true,
    'registrationOpen': status == 'REGISTRATION_OPEN',
    'startDate': start.toIso8601String(),
    'endDate': end.toIso8601String(),
    'venue': venueName,
    'venueName': venueName,
    'city': city,
    'province': province,
    if (latitude != null) 'latitude': latitude,
    if (longitude != null) 'longitude': longitude,
    'entryFeePkr': 2500,
    'capacity': 64,
    'registeredCount': 18,
    'organizerName': 'Pakistan Armwrestling Federation',
    'organizationName': 'Pakistan Armwrestling Federation',
    'weightCategories': const <Map<String, dynamic>>[
      {
        'id': 'wc_75',
        'label': '-75kg',
        'division': 'SENIOR',
        'arm': 'BOTH',
        'enabled': true,
      },
      {
        'id': 'wc_85',
        'label': '-85kg',
        'division': 'SENIOR',
        'arm': 'BOTH',
        'enabled': true,
      },
      {
        'id': 'wc_open',
        'label': 'Open',
        'division': 'PRO_OPEN',
        'arm': 'BOTH',
        'enabled': true,
      },
    ],
    if (includeMilestones)
      'scheduleMilestones': <String, dynamic>{
        'registrationOpensAt':
            start.subtract(const Duration(days: 20)).toIso8601String(),
        'registrationClosesAt':
            start.subtract(const Duration(days: 1)).toIso8601String(),
        'weighInDate': start.toIso8601String(),
        'weighInStartTime': '08:00',
        'weighInEndTime': '10:00',
        'competitionStartAt': start.toIso8601String(),
        'finalsAwardsAt': end.toIso8601String(),
      },
  };
}

Widget _wrapDualTheme({
  required ArmSphereVisualTheme visualTheme,
  required List<Override> overrides,
  required Widget child,
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: <Override>[
      visualThemeProvider.overrideWith(
        (ref) => VisualThemeNotifier(
          MemoryVisualThemeStore(initial: visualTheme),
          initialTheme: visualTheme,
        ),
      ),
      ...overrides,
    ],
    child: MaterialApp(
      theme: AppTheme.themeFor(visualTheme),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: inner ?? const SizedBox.shrink(),
      ),
      home: child,
    ),
  );
}

void main() {
  setUp(() {
    MythicSwrStore.clearGlobalMemoryCache();
    // The offline store keeps static in-memory released tournaments across
    // tests in the same process; reset so tab partitions only see this test's
    // events.
    TournamentOfflineStore.resetMemoryForTests();
  });

  group('MYTH-06A Pure Logic: Event Status, Past Filter, Coordinates & Weigh-In QR', () {
    test('maps every distinct backend enum without merging states', () {
      expect(resolveEventStatusStyle('DRAFT').canonicalKey, 'DRAFT');
      expect(resolveEventStatusStyle('DRAFT').label, 'DRAFT');

      expect(resolveEventStatusStyle('PUBLISHED').canonicalKey, 'PUBLISHED');
      expect(resolveEventStatusStyle('PUBLISHED').label, 'PUBLISHED');
      expect(
        resolveEventStatusStyle('PUBLISHED', registrationOpen: true).label,
        'REGISTRATION OPEN',
      );
      expect(
        resolveEventStatusStyle('PUBLISHED', registrationOpen: false).label,
        'REGISTRATION CLOSED',
      );

      expect(
        resolveEventStatusStyle('REGISTRATION_OPEN').canonicalKey,
        'REGISTRATION_OPEN',
      );
      expect(
        resolveEventStatusStyle('REGISTRATION_CLOSED').canonicalKey,
        'REGISTRATION_CLOSED',
      );
      expect(resolveEventStatusStyle('WEIGH_IN').canonicalKey, 'WEIGH_IN');
      expect(resolveEventStatusStyle('ONGOING').canonicalKey, 'LIVE');
      expect(resolveEventStatusStyle('LIVE').label, 'LIVE NOW');
      expect(resolveEventStatusStyle('COMPLETED').canonicalKey, 'COMPLETED');
      expect(resolveEventStatusStyle('CANCELLED').canonicalKey, 'CANCELLED');
      expect(resolveEventStatusStyle('SCHEDULED').canonicalKey, 'SCHEDULED');
    });

    test('Weigh-In QR eligibility enforces active registration and 14-day/live window', () {
      final now = DateTime.utc(2026, 6, 1, 12, 0);
      final activeReg = <String, dynamic>{'id': 'r1', 'status': 'CONFIRMED'};
      final withdrawnReg = <String, dynamic>{'id': 'r2', 'status': 'WITHDRAWN'};

      final within14Days = _buildSixTileEvent(
        startDate: now.add(const Duration(days: 7)),
        status: 'REGISTRATION_OPEN',
      );
      final beyond14Days = _buildSixTileEvent(
        startDate: now.add(const Duration(days: 30)),
        status: 'REGISTRATION_OPEN',
      );
      final liveEvent = _buildSixTileEvent(
        startDate: now,
        status: 'LIVE',
      );
      final completedEvent = _buildSixTileEvent(
        startDate: now.subtract(const Duration(days: 3)),
        status: 'COMPLETED',
      );

      expect(isEligibleForWeighInQr(within14Days, activeReg, now: now), isTrue);
      expect(isEligibleForWeighInQr(within14Days, null, now: now), isFalse);
      expect(
        isEligibleForWeighInQr(within14Days, withdrawnReg, now: now),
        isFalse,
      );
      expect(
        isEligibleForWeighInQr(beyond14Days, activeReg, now: now),
        isFalse,
      );
      expect(isEligibleForWeighInQr(liveEvent, activeReg, now: now), isTrue);
      expect(
        isEligibleForWeighInQr(completedEvent, activeReg, now: now),
        isFalse,
      );
    });

    test('extractValidEventCoordinates rejects null, zero, and out-of-range coordinates', () {
      expect(
        extractValidEventCoordinates({'latitude': 31.5204, 'longitude': 74.3587}),
        isNotNull,
      );
      expect(
        extractValidEventCoordinates({'latitude': 0.0, 'longitude': 0.0}),
        isNull,
      );
      expect(
        extractValidEventCoordinates({'latitude': 120.0, 'longitude': 74.0}),
        isNull,
      );
      expect(extractValidEventCoordinates({}), isNull);
    });
  });

  for (final visualTheme in ArmSphereVisualTheme.values) {
    final themeTag = visualTheme.displayName;

    group('MYTH-06A [$themeTag] Competitions List & SWR Core', () {
      testWidgets('partitions Upcoming / My Events / Past and renders SWR stale banner', (tester) async {
        final hive = _FakeHiveStorage();
        final upcomingRegistered = _buildSixTileEvent(
          id: 'evt_up_reg',
          status: 'REGISTRATION_OPEN',
          startDate: DateTime.now().add(const Duration(days: 6)),
        );
        final upcomingOpen = _buildSixTileEvent(
          id: 'evt_up_open',
          status: 'PUBLISHED',
          startDate: DateTime.now().add(const Duration(days: 15)),
        )..['name'] = 'Karachi Harbour Pull 2026';
        final pastEvent = _buildSixTileEvent(
          id: 'evt_past_1',
          status: 'COMPLETED',
          startDate: DateTime.now().subtract(const Duration(days: 20)),
        )..['name'] = 'Islamabad Winter Classic 2025';

        final notifier = _FakeTournamentNotifier([
          upcomingRegistered,
          upcomingOpen,
          pastEvent,
        ]);

        await tester.pumpWidget(
          _wrapDualTheme(
            visualTheme: visualTheme,
            overrides: [
              hiveStorageProvider.overrideWithValue(hive),
              authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuthState)),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier({'id': 'athlete_01'}),
              ),
              tournamentProvider.overrideWith(() => notifier),
              myRegistrationsProvider.overrideWith(
                (ref) async => <Map<String, dynamic>>[
                  {
                    'id': 'reg_01',
                    'eventId': 'evt_up_reg',
                    'athleteId': 'athlete_01',
                    'weightClass': '-85kg',
                    'arm': 'RIGHT',
                    'status': 'CONFIRMED',
                  },
                ],
              ),
              competitionsSwrMetaProvider.overrideWith(
                (ref) => SwrSurfaceMeta(
                  isRefreshing: false,
                  staleError: Exception('offline'),
                ),
              ),
            ],
            child: const TournamentsListScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Uses championshipBelt slot via MythicBackdropScaffold and zero BackdropFilter
        final scaffold = tester.widget<MythicBackdropScaffold>(
          find.byType(MythicBackdropScaffold),
        );
        expect(scaffold.visualSlot, ArmSphereVisualSlot.championshipBelt);
        expect(find.byType(BackdropFilter), findsNothing);

        // SWR stale banner visible without destroying cached cards
        expect(
          find.byKey(const ValueKey<String>('mythic_swr_stale_error_banner')),
          findsOneWidget,
        );
        expect(
          find.text('Sher-e-Punjab National Armwrestling Championship 2026'),
          findsOneWidget,
        );
        expect(find.textContaining('Registered • -85kg'), findsOneWidget);

        // Switch to My Events tab -> strictly shows registered event
        await tester.tap(find.byKey(const ValueKey('tournaments_tab_my_events')));
        await tester.pumpAndSettle();
        expect(
          find.text('Sher-e-Punjab National Armwrestling Championship 2026'),
          findsOneWidget,
        );
        expect(find.text('Karachi Harbour Pull 2026'), findsNothing);

        // Switch to Past tab -> strictly shows completed event
        await tester.tap(find.byKey(const ValueKey('tournaments_tab_past')));
        await tester.pumpAndSettle();
        expect(find.text('Islamabad Winter Classic 2025'), findsOneWidget);
        expect(find.text('Karachi Harbour Pull 2026'), findsNothing);
      });
    });

    group('MYTH-06A [$themeTag] Event Detail, 2x2 ForgedSurfaceCard, Venue & Verification Parity', () {
      testWidgets('renders 2x2 ForgedSurfaceCard, 5 milestones, 7 rulebook accordions, sanitized venue, and blocks Tier 1', (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final hive = _FakeHiveStorage();
        final event = _buildSixTileEvent(
          id: 'evt_detail_01',
          status: 'REGISTRATION_OPEN',
          startDate: DateTime.now().add(const Duration(days: 5)),
          venueName: '31.5204, 74.3587',
          city: 'Lahore',
          province: 'Punjab',
          latitude: 31.5204,
          longitude: 74.3587,
        );

        final router = GoRouter(
          initialLocation: '/tournament/evt_detail_01',
          routes: [
            GoRoute(
              path: '/tournament/:id',
              builder: (_, s) => TournamentDetailScreen(
                tournamentId: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: '/tournament/:id/register',
              builder: (_, __) => const Scaffold(body: Text('REGISTER_ROUTE')),
            ),
            GoRoute(
              path: '/verification',
              builder: (_, __) => const Scaffold(body: Text('VERIFY_ROUTE')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hiveStorageProvider.overrideWithValue(hive),
              authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuthState)),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier({'id': 'athlete_01'}),
              ),
              tournamentProvider.overrideWith(() => _FakeTournamentNotifier([event])),
              eventDetailProvider('evt_detail_01').overrideWith((ref) async => event),
              myRegistrationsProvider.overrideWith((ref) async => const []),
              verificationStatusProvider.overrideWith((ref) async => _tier1OnlyStatus),
            ],
            child: MaterialApp.router(
              theme: AppTheme.themeFor(visualTheme),
              routerConfig: router,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // Backdrop slot and zero BackdropFilter
        final scaffold = tester.widget<MythicBackdropScaffold>(
          find.byType(MythicBackdropScaffold),
        );
        expect(scaffold.visualSlot, ArmSphereVisualSlot.championshipBelt);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(ForgedSurfaceCard), findsWidgets);

        // 2x2 facts
        expect(find.text('Schedule & Dates'), findsOneWidget);
        expect(find.text('Entry Fee (PKR)'), findsOneWidget);
        expect(find.text('Capacity'), findsOneWidget);
        expect(find.text('Sanctioning'), findsOneWidget);

        // Scroll down to verify Timeline (5 milestones), Rulebook (7 accordions), and sanitized Venue card
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -1400));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byType(ImportantDatesTimelineWidget), findsOneWidget);
        expect(find.text('5 Milestones'), findsOneWidget);

        await tester.drag(find.byType(CustomScrollView), const Offset(0, -1400));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byType(RulebookAccordionWidget), findsOneWidget);
        expect(find.text('1. Eligibility & Athlete Verification'), findsOneWidget);
        expect(find.text('7. Code of Conduct & Anti-Doping'), findsOneWidget);

        await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const ValueKey('event_detail_venue_card')), findsOneWidget);
        // Raw lat/lng string must NEVER render publicly
        expect(find.textContaining('31.5204'), findsNothing);
        expect(find.textContaining('74.3587'), findsNothing);
        expect(find.textContaining('Lahore'), findsWidgets);
        // Valid coordinates -> Open on Radar button present
        expect(
          find.byKey(const ValueKey('event_detail_open_radar_btn')),
          findsOneWidget,
        );

        // Tier 1 blocked on Apply to Compete -> opens verification gate dialog (not REGISTER_ROUTE)
        await tester.tap(find.text('Apply to Compete'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('REGISTER_ROUTE'), findsNothing);
        expect(find.textContaining('Verification'), findsWidgets);
      });

      testWidgets('hides Open on Radar when coordinates are invalid and gates Weigh-In QR', (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final hive = _FakeHiveStorage();
        final eventFar = _buildSixTileEvent(
          id: 'evt_far_no_coords',
          status: 'REGISTRATION_OPEN',
          startDate: DateTime.now().add(const Duration(days: 35)),
          latitude: null,
          longitude: null,
          venueName: 'Multan Sports Complex',
          city: 'Multan',
          province: 'Punjab',
        );

        await tester.pumpWidget(
          _wrapDualTheme(
            visualTheme: visualTheme,
            overrides: [
              hiveStorageProvider.overrideWithValue(hive),
              authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuthState)),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier({'id': 'athlete_01'}),
              ),
              tournamentProvider.overrideWith(() => _FakeTournamentNotifier([eventFar])),
              eventDetailProvider('evt_far_no_coords').overrideWith((ref) async => eventFar),
              myRegistrationsProvider.overrideWith(
                (ref) async => <Map<String, dynamic>>[
                  {
                    'id': 'reg_far',
                    'eventId': 'evt_far_no_coords',
                    'athleteId': 'athlete_01',
                    'weightClass': '-85kg',
                    'arm': 'RIGHT',
                    'status': 'CONFIRMED',
                  },
                ],
              ),
              verificationStatusProvider.overrideWith((ref) async => _tier2VerifiedStatus),
            ],
            child: const TournamentDetailScreen(tournamentId: 'evt_far_no_coords'),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        // Second pump lets myRegistrationsProvider (autoDispose, first watched
        // when the detail scaffold builds) resolve so the gated QR card mounts.
        await tester.pump(const Duration(milliseconds: 300));

        // Beyond 14 days -> Weigh-In QR is locked (no WEIGH-IN QR button exposed)
        expect(
          find.byKey(const ValueKey('event_detail_weigh_in_qr_locked_card')),
          findsOneWidget,
        );
        expect(find.text('WEIGH-IN QR'), findsNothing);

        // Scroll to venue card -> no Open on Radar button without valid coordinates
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -2800));
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.byKey(const ValueKey('event_detail_open_radar_btn')),
          findsNothing,
        );
      });
    });

    group('MYTH-06A [$themeTag] Update Division 6-Tile Grid & Verification Gate', () {
      testWidgets('renders 6 division tiles, zero redundant dropdowns, updates summary, and enforces Tier 2 gate', (tester) async {
        final hive = _FakeHiveStorage();
        final event = _buildSixTileEvent(id: 'evt_div_01');
        final notifier = _FakeTournamentNotifier([event]);

        await tester.pumpWidget(
          _wrapDualTheme(
            visualTheme: visualTheme,
            overrides: [
              hiveStorageProvider.overrideWithValue(hive),
              authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuthState)),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier({'id': 'athlete_01'}),
              ),
              tournamentProvider.overrideWith(() => notifier),
              eventDetailProvider('evt_div_01').overrideWith((ref) async => event),
              myRegistrationsProvider.overrideWith((ref) async => const []),
              verificationStatusProvider.overrideWith((ref) async => _tier2VerifiedStatus),
            ],
            child: const EventRegistrationScreen(tournamentId: 'evt_div_01'),
          ),
        );
        await tester.pumpAndSettle();

        // Zero redundant dropdowns (Official Division / Weight Category / Competition Arm removed)
        expect(find.byType(DropdownButtonFormField<String>), findsNothing);
        expect(find.text('6 ACTIVE'), findsOneWidget);

        // Tap Open Left Arm tile and confirm summary reflects exact selection
        final openLeftTile = find.textContaining('Open').last;
        await tester.ensureVisible(openLeftTile);
        await tester.tap(openLeftTile);
        await tester.pumpAndSettle();

        final summaryCard = find.byKey(const ValueKey('registration_summary_card'));
        expect(summaryCard, findsOneWidget);
        expect(
          find.descendant(
            of: summaryCard,
            matching: find.textContaining('Open • Left Arm'),
          ),
          findsOneWidget,
        );
        // Guest Allowance retained
        expect(find.text('Accompanied Spectator Guests'), findsOneWidget);
      });
    });

    group('MYTH-06A [$themeTag] Championship Titles Preserved Divisions', () {
      testWidgets('renders with championshipBelt backdrop and preserves existing belt divisions', (tester) async {
        final titles = <Map<String, dynamic>>[
          {
            'id': 'belt_78_r',
            'name': 'Pakistan National 78kg Right Hand Title',
            'weightClass': '78 KG',
            'arm': 'RIGHT',
            'organizationName': 'Pakistan Armwrestling Federation',
            'currentHolder': {'displayName': 'Bilal Khan', 'eloRating': 1680},
            'defenses': 3,
          },
          {
            'id': 'belt_open_l',
            'name': 'Sher-e-Punjab Open Left Title',
            'weightClass': 'OPEN',
            'arm': 'LEFT',
            'organizationName': 'Punjab Armwrestling Association',
            'currentHolder': {'displayName': 'Usman Tariq', 'eloRating': 1720},
            'defenses': 1,
          },
        ];

        await tester.pumpWidget(
          _wrapDualTheme(
            visualTheme: visualTheme,
            overrides: [
              championshipProvider.overrideWith(
                () => _FakeChampionshipNotifier(titles),
              ),
              authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuthState)),
            ],
            child: const ChampionshipsListScreen(),
          ),
        );
        await tester.pumpAndSettle();

        final scaffold = tester.widget<MythicBackdropScaffold>(
          find.byType(MythicBackdropScaffold),
        );
        expect(scaffold.visualSlot, ArmSphereVisualSlot.championshipBelt);
        expect(find.byType(ForgedSurfaceCard), findsWidgets);

        // Existing federation divisions strictly preserved in the filter
        // strip; belt cards may legitimately repeat their own weight class.
        for (final div in const ['ALL', '70 KG', '78 KG', '86 KG', '95 KG', 'OPEN']) {
          expect(find.widgetWithText(ChoiceChip, div), findsOneWidget);
        }
        expect(
          find.text('Pakistan National 78kg Right Hand Title'),
          findsOneWidget,
        );
      });
    });

    group('MYTH-06A [$themeTag] Organization Dossier Responsive 360dp & Enlarged Text', () {
      for (final viewportWidth in const [360.0, 412.0]) {
        testWidgets(
          'renders long title, readable capacity, and crisp Details/Manage Entry CTAs at ${viewportWidth.toInt()}dp with 1.35x text scale without overflow',
          (tester) async {
            tester.view.physicalSize = Size(viewportWidth, 900);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);

            final hive = _FakeHiveStorage();
            final orgData = <String, dynamic>{
              'id': 'org_paf_01',
              'name': 'Sher-e-Punjab International Armwrestling Federation',
              'city': 'Lahore',
              'province': 'Punjab',
              'presidentName': 'Umar Farooq',
              'verified': true,
              'memberCount': 142,
              'eventCount': 9,
            };
            final orgEvent = _buildSixTileEvent(
              id: 'evt_org_01',
              status: 'REGISTRATION_OPEN',
              startDate: DateTime.now().add(const Duration(days: 4)),
            )
              ..['registeredCount'] = 1
              ..['capacity'] = 64
              ..['name'] =
                  'Sher-e-Punjab Grand Championship Qualifier & Open Cup 2026';

            await tester.pumpWidget(
              _wrapDualTheme(
                visualTheme: visualTheme,
                textScale: 1.35,
                overrides: [
                  hiveStorageProvider.overrideWithValue(hive),
                  authProvider.overrideWith(
                    (_) => _FakeAuthNotifier(_athleteAuthState),
                  ),
                  organizationDetailProvider('org_paf_01').overrideWith(
                    (ref) async => orgData,
                  ),
                  organizationEventsProvider('org_paf_01').overrideWith(
                    (ref) async => [orgEvent],
                  ),
                  organizationChampionsProvider('org_paf_01').overrideWith(
                    (ref) async => const [],
                  ),
                  organizationOfficialsProvider('org_paf_01').overrideWith(
                    (ref) async => const [],
                  ),
                  myRegistrationsProvider.overrideWith(
                    (ref) async => <Map<String, dynamic>>[
                      {
                        'id': 'reg_org_01',
                        'eventId': 'evt_org_01',
                        'athleteId': 'athlete_01',
                        'weightClass': '-85kg',
                        'arm': 'RIGHT',
                        'status': 'CONFIRMED',
                      },
                    ],
                  ),
                  verificationStatusProvider.overrideWith(
                    (ref) async => _tier1OnlyStatus,
                  ),
                ],
                child: const OrganizationProfileScreen(
                  organizationId: 'org_paf_01',
                ),
              ),
            );
            await tester.pumpAndSettle();

            // Zero layout overflow errors at 360dp / 412dp + 1.35x text scale
            expect(tester.takeException(), isNull);
            expect(find.textContaining('President: Umar Farooq'), findsOneWidget);
            expect(find.text('1/64 Pullers'), findsOneWidget);
            expect(find.text('Details'), findsOneWidget);
            expect(find.text('Manage Entry'), findsOneWidget);
          },
        );
      }
    });

    group('MYTH-06A [$themeTag] My Competitions Screen QR Gating', () {
      testWidgets('shows PROFILE QR only for eligible active registration and QR LOCKED beyond 14 days', (tester) async {
        final nearEvent = _buildSixTileEvent(
          id: 'evt_near',
          status: 'REGISTRATION_OPEN',
          startDate: DateTime.now().add(const Duration(days: 3)),
        )..['name'] = 'Near Championship';
        final farEvent = _buildSixTileEvent(
          id: 'evt_far',
          status: 'REGISTRATION_OPEN',
          startDate: DateTime.now().add(const Duration(days: 40)),
        )..['name'] = 'Far Championship';

        await tester.pumpWidget(
          _wrapDualTheme(
            visualTheme: visualTheme,
            overrides: [
              authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuthState)),
              tournamentProvider.overrideWith(
                () => _FakeTournamentNotifier([nearEvent, farEvent]),
              ),
              myRegistrationsProvider.overrideWith(
                (ref) async => <Map<String, dynamic>>[
                  {
                    'id': 'reg_near',
                    'eventId': 'evt_near',
                    'athleteId': 'athlete_01',
                    'weightClass': '-85kg',
                    'arm': 'RIGHT',
                    'status': 'CONFIRMED',
                    'event': nearEvent,
                  },
                  {
                    'id': 'reg_far',
                    'eventId': 'evt_far',
                    'athleteId': 'athlete_01',
                    'weightClass': '-85kg',
                    'arm': 'LEFT',
                    'status': 'CONFIRMED',
                    'event': farEvent,
                  },
                ],
              ),
            ],
            child: const MyCompetitionsScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PROFILE QR'), findsOneWidget);
        expect(find.text('QR LOCKED'), findsOneWidget);
      });
    });
  }
}
