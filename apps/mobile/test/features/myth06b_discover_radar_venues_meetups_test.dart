import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/offline_sync.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/cache/mythic_swr_cache.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/discover_provider.dart';
import 'package:mobile/core/providers/informal_event_provider.dart';
import 'package:mobile/core/providers/notification_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/venue_provider.dart';
import 'package:mobile/core/providers/visual_theme_provider.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/championship_name_marquee.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/home/screens/discover_screen.dart';
import 'package:mobile/features/informal_event/screens/informal_event_directory_screen.dart';
import 'package:mobile/features/radar/providers/radar_provider.dart';
import 'package:mobile/features/radar/screens/radar_screen.dart';
import 'package:mobile/features/radar/widgets/drop_beacon_sheet.dart';
import 'package:mobile/features/radar/widgets/radar_carousel_card.dart';
import 'package:mobile/features/radar/widgets/radar_entry_card.dart';
import 'package:mobile/features/radar/widgets/radar_filter_sheet.dart';
import 'package:mobile/features/venue/screens/venue_directory_screen.dart';

class MockSecureStorage extends Mock implements SecureStorage {}

class MockConnectivity extends Mock implements Connectivity {}

class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHiveStorage extends HiveStorage {
  final Map<String, dynamic> _store = <String, dynamic>{};
  final List<Map<String, dynamic>> queuedActions = <Map<String, dynamic>>[];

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

  @override
  Future<Map<String, dynamic>> enqueueAction({
    required String actionType,
    required String endpoint,
    required String method,
    required Map<String, dynamic> payload,
    String? idempotencyKey,
    String? ownerId,
  }) async {
    final entry = <String, dynamic>{
      'id': 'queued_${queuedActions.length + 1}',
      'actionType': actionType,
      'endpoint': endpoint,
      'method': method,
      'payload': payload,
      if (idempotencyKey != null) 'idempotencyKey': idempotencyKey,
      if (ownerId != null && ownerId.isNotEmpty) 'ownerId': ownerId,
    };
    queuedActions.add(entry);
    return entry;
  }
}

class _FakeOfflineSyncManager extends OfflineSyncManager {
  final List<Map<String, dynamic>> spatialMutations = <Map<String, dynamic>>[];

  _FakeOfflineSyncManager(HiveStorage hiveStorage)
      : super(
          hiveStorage: hiveStorage,
          dioClient: DioClient(secureStorage: MockSecureStorage(), connectivity: MockConnectivity()),
        );

  @override
  Future<Map<String, dynamic>> enqueueSpatialMutation({
    required String actionType,
    required String endpoint,
    required String method,
    required Map<String, dynamic> payload,
    double? latitude,
    double? longitude,
    String? locationVisibility,
    String? idempotencyKey,
  }) async {
    final item = <String, dynamic>{
      'actionType': actionType,
      'endpoint': endpoint,
      'method': method,
      'payload': payload,
      'latitude': latitude,
      'longitude': longitude,
      'locationVisibility': locationVisibility,
    };
    spatialMutations.add(item);
    return item;
  }
}

class _RecordingAthleteRepository extends AthleteRepository {
  final List<Map<String, dynamic>> calls = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> results;

  _RecordingAthleteRepository(HiveStorage hive, {this.results = const []})
      : super(dioClient: DioClient(secureStorage: MockSecureStorage(), connectivity: MockConnectivity()), hiveStorage: hive);

  @override
  Future<List<Map<String, dynamic>>> searchAthletes(
    String query, {
    String? province,
    String? weightClass,
    String? verificationStatus,
    int? limit,
    int? offset,
    CancelToken? cancelToken,
  }) async {
    calls.add(<String, dynamic>{
      'query': query,
      'province': province,
      'weightClass': weightClass,
      'verificationStatus': verificationStatus,
      'limit': limit,
      'offset': offset,
    });
    return results;
  }
}

class _RecordingVenueRepository extends VenueRepository {
  final List<Map<String, dynamic>> calls = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> venues;

  _RecordingVenueRepository(HiveStorage hive, {this.venues = const []})
      : super(dioClient: DioClient(secureStorage: MockSecureStorage(), connectivity: MockConnectivity()), hiveStorage: hive);

  @override
  Future<List<Map<String, dynamic>>> getVenues({
    String? city,
    String? province,
    CancelToken? cancelToken,
  }) async {
    calls.add(<String, dynamic>{'city': city, 'province': province});
    return venues;
  }
}

class _FakeInformalEventRepository extends InformalEventRepository {
  final List<Map<String, dynamic>> events;

  _FakeInformalEventRepository(HiveStorage hive, {this.events = const []})
      : super(dioClient: DioClient(secureStorage: MockSecureStorage(), connectivity: MockConnectivity()), hiveStorage: hive);

  @override
  Future<List<Map<String, dynamic>>> getEvents({
    String? city,
    String? startDate,
    String? endDate,
    CancelToken? cancelToken,
  }) async {
    return events;
  }
}

class _FakeRadarRepository extends RadarRepository {
  final List<Map<String, dynamic>> pins;
  final bool failCreateOffline;

  _FakeRadarRepository(
    HiveStorage hive, {
    this.pins = const [],
    this.failCreateOffline = false,
  }) : super(dioClient: DioClient(secureStorage: MockSecureStorage(), connectivity: MockConnectivity()), hiveStorage: hive);

  @override
  Future<Map<String, dynamic>> getNearby({
    required double north,
    required double south,
    required double east,
    required double west,
    String? pinType,
    String? weightClass,
    String? armPreference,
    int? limit,
    CancelToken? cancelToken,
  }) async {
    return <String, dynamic>{'pins': pins};
  }

  @override
  Future<Map<String, dynamic>> createBeacon({
    required String beaconType,
    required String title,
    required double latitude,
    required double longitude,
    String? weightClass,
    String? armPreference,
    int? durationHours,
    String? expiresAt,
    CancelToken? cancelToken,
  }) async {
    if (failCreateOffline) {
      throw OfflineException('Device offline');
    }
    return <String, dynamic>{
      'id': 'beacon_srv_001',
      'userId': 'user_athlete_01',
      'beaconType': beaconType,
      'title': title,
      'latitude': latitude,
      'longitude': longitude,
      'weightClass': weightClass,
      'armPreference': armPreference,
      'expiresAt': DateTime.now()
          .toUtc()
          .add(Duration(hours: durationHours ?? 6))
          .toIso8601String(),
    };
  }
}

class _FakeDiscoverFeedNotifier extends DiscoverFeedNotifier {
  final DiscoverFeed _feed;
  _FakeDiscoverFeedNotifier(this._feed);

  @override
  Future<DiscoverFeed> build() async => _feed;

  @override
  Future<void> refresh() async {}
}

class _FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> _events;
  _FakeTournamentNotifier(this._events);

  @override
  Future<List<Map<String, dynamic>>> build() async => _events;
}

class _FakeNotificationNotifier extends NotificationNotifier {
  final List<Map<String, dynamic>> _items;
  _FakeNotificationNotifier(this._items);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;
}

class _FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  final Map<String, dynamic> _profile;
  _FakeAthleteProfileNotifier(this._profile);

  @override
  Future<Map<String, dynamic>> build() async => _profile;
}

final AuthState _athleteAuth = AuthState(
  status: AuthStatus.authenticated,
  userProfile: const <String, dynamic>{
    'id': 'user_athlete_01',
    'athleteId': 'athlete_01',
    'displayName': 'Hamza Malik',
    'role': 'ATHLETE',
    'locationVisibility': 'AREA',
  },
);

DiscoverFeed _sampleDiscoverFeed() {
  return DiscoverFeed(
    topRankings: const <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'ath_01',
        'displayName': 'Hamza Malik',
        'rightArmElo': 1840,
        'weightClass': '85kg',
        'province': 'Punjab',
        'verificationStatus': 'VERIFIED',
      },
    ],
    latestAnnouncements: const <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'ann_01',
        'title': 'Sher-e-Punjab Weigh-In Schedule Released',
        'content': 'Official check-in opens Friday at 09:00.',
        'createdAt': '2026-08-10T09:00:00Z',
      },
    ],
    recentMatches: const <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'match_01',
        'athleteAName': 'Hamza Malik',
        'athleteBName': 'Bilal Khan',
        'winnerName': 'Hamza Malik',
        'arm': 'RIGHT',
        'weightClass': '85kg',
        'status': 'COMPLETED',
        'completedAt': '2026-08-08T14:00:00Z',
      },
    ],
  );
}

List<Map<String, dynamic>> _sampleVenues() {
  return const <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'venue_lahore_01',
      'name': 'Iron Grip Armwrestling Club',
      'address': '31.52040, 74.35870, Gulberg III',
      'city': 'Lahore',
      'province': 'Punjab',
      'tableCount': 4,
      'isVerified': true,
      'verificationStatus': 'VERIFIED',
    },
  ];
}

List<Map<String, dynamic>> _sampleMeetups() {
  return <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'meetup_01',
      'title': 'Friday Night Strap & Toproll Pull',
      'city': 'Lahore',
      'province': 'Punjab',
      'scheduledAt':
          DateTime.now().add(const Duration(days: 2)).toUtc().toIso8601String(),
      'participantCount': 6,
      'maxParticipants': 12,
    },
  ];
}

Widget _wrapWithTheme({
  required Widget child,
  required ArmSphereVisualTheme visualTheme,
  required List<Override> overrides,
  List<GoRoute> routes = const [],
  String initialLocation = '/',
  bool disableAnimations = false,
}) {
  final themeData = AppTheme.themeFor(visualTheme);

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(path: '/', builder: (_, __) => child),
      ...routes,
    ],
  );

  return ProviderScope(
    overrides: [
      visualThemeStoreProvider.overrideWithValue(
        MemoryVisualThemeStore(initial: visualTheme),
      ),
      ...overrides,
    ],
    child: MediaQuery(
      data: MediaQueryData(
        size: const Size(412, 915),
        disableAnimations: disableAnimations,
      ),
      child: MaterialApp.router(
        theme: themeData,
        routerConfig: router,
      ),
    ),
  );
}

void main() {
  group('MYTH-06B Discover Hub — Dual Theme, Filters & Shortcuts', () {
    for (final visualTheme in ArmSphereVisualTheme.values) {
      testWidgets(
        'renders MythicBackdropScaffold(arenaBackdrop), zero marquee/BackdropFilter, consolidated shortcuts, and type-aware filters (${visualTheme.name})',
        (tester) async {
          final hive = _FakeHiveStorage();
          final athleteRepo = _RecordingAthleteRepository(
            hive,
            results: const <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'ath_filtered_01',
                'displayName': 'Usman Tariq',
                'weightClass': '85kg',
                'province': 'Punjab',
                'verificationStatus': 'VERIFIED',
                'rightArmElo': 1710,
              },
            ],
          );
          final venueRepo = _RecordingVenueRepository(
            hive,
            venues: _sampleVenues(),
          );
          final pushedRoutes = <String>[];

          await tester.pumpWidget(
            _wrapWithTheme(
              visualTheme: visualTheme,
              overrides: [
                hiveStorageProvider.overrideWithValue(hive),
                authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuth)),
                athleteRepositoryProvider.overrideWithValue(athleteRepo),
                venueRepositoryProvider.overrideWithValue(venueRepo),
                discoverFeedProvider.overrideWith(
                  () => _FakeDiscoverFeedNotifier(_sampleDiscoverFeed()),
                ),
                tournamentProvider.overrideWith(
                  () => _FakeTournamentNotifier(const <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': 'evt_sher_2026',
                      'name': 'Sher-e-Punjab Championship',
                      'status': 'REGISTRATION_OPEN',
                      'city': 'Lahore',
                      'province': 'Punjab',
                    },
                  ]),
                ),
                notificationProvider.overrideWith(
                  () => _FakeNotificationNotifier(const []),
                ),
                allOrganizationsProvider.overrideWith(
                  (_) async => const <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': 'org_paf',
                      'name': 'Pakistan Armwrestling Federation',
                      'country': 'Pakistan',
                    },
                  ],
                ),
              ],
              routes: [
                GoRoute(
                  path: '/rankings',
                  builder: (_, __) {
                    pushedRoutes.add('/rankings');
                    return const Scaffold(body: Text('Rankings Route'));
                  },
                ),
                GoRoute(
                  path: '/venues',
                  builder: (_, __) {
                    pushedRoutes.add('/venues');
                    return const Scaffold(body: Text('Venues Route'));
                  },
                ),
                GoRoute(
                  path: '/notifications',
                  builder: (_, __) {
                    pushedRoutes.add('/notifications');
                    return const Scaffold(body: Text('Notifications Route'));
                  },
                ),
                GoRoute(
                  path: '/announcements',
                  builder: (_, __) {
                    pushedRoutes.add('/announcements');
                    return const Scaffold(body: Text('Announcements Route'));
                  },
                ),
              ],
              child: const DiscoverScreen(),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Dual-theme backdrop uses ArmSphereVisualSlot.arenaBackdrop; zero marquee & BackdropFilter.
          final scaffold = tester.widget<MythicBackdropScaffold>(
            find.byType(MythicBackdropScaffold),
          );
          expect(scaffold.visualSlot, ArmSphereVisualSlot.arenaBackdrop);
          expect(find.byType(ChampionshipNameMarquee), findsNothing);
          expect(find.byType(BackdropFilter), findsNothing);

          // 2. Consolidated category chips + pinned Open Radar card.
          expect(find.text('ALL'), findsWidgets);
          expect(find.text('TOURNAMENTS'), findsWidgets);
          expect(find.text('ATHLETES'), findsWidgets);
          expect(find.text('CLUBS & VENUES'), findsWidgets);
          expect(find.text('ANNOUNCEMENTS'), findsWidgets);
          expect(find.byType(RadarDiscoverEntryCard), findsOneWidget);

          // 3. Weight filter MUST NOT appear on ALL or CLUBS & VENUES.
          expect(find.byKey(const ValueKey('discover_filter_region')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('discover_filter_weight')),
              findsNothing);
          expect(find.byKey(const ValueKey('discover_filter_verified')),
              findsNothing);

          await tester.tap(find.text('CLUBS & VENUES').first);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('discover_filter_region')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('discover_filter_weight')),
              findsNothing);

          // 4. Switch to ATHLETES -> Region, Weight, and Verified appear and call real server query params.
          await tester.tap(find.text('ATHLETES').first);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('discover_filter_region')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('discover_filter_weight')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('discover_filter_verified')),
              findsOneWidget);

          await tester.tap(find.byKey(const ValueKey('discover_filter_verified')));
          await tester.pumpAndSettle();
          expect(athleteRepo.calls, isNotEmpty);
          expect(athleteRepo.calls.last['verificationStatus'], 'VERIFIED');

          // 5. Switch to ANNOUNCEMENTS -> reveals Notifications > action.
          await tester.tap(find.text('ANNOUNCEMENTS').first);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('discover_bulletins_notifications_action')),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const ValueKey('discover_bulletins_notifications_action')),
          );
          await tester.pumpAndSettle();
          expect(pushedRoutes, contains('/notifications'));
        },
      );
    }

    testWidgets(
      'DiscoverFilterState persists across category switches and hides empty sections cleanly',
      (tester) async {
        final hive = _FakeHiveStorage();
        final athleteRepo = _RecordingAthleteRepository(hive);
        final venueRepo = _RecordingVenueRepository(hive);

        await tester.pumpWidget(
          _wrapWithTheme(
            visualTheme: ArmSphereVisualTheme.forgedMythic,
            overrides: [
              hiveStorageProvider.overrideWithValue(hive),
              authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuth)),
              athleteRepositoryProvider.overrideWithValue(athleteRepo),
              venueRepositoryProvider.overrideWithValue(venueRepo),
              discoverFeedProvider.overrideWith(
                () => _FakeDiscoverFeedNotifier(DiscoverFeed()),
              ),
              tournamentProvider.overrideWith(
                () => _FakeTournamentNotifier(const []),
              ),
              notificationProvider.overrideWith(
                () => _FakeNotificationNotifier(const []),
              ),
              allOrganizationsProvider.overrideWith(
                (_) async => const <Map<String, dynamic>>[],
              ),
            ],
            child: const DiscoverScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Curated empty sections are hidden and an accurate empty state is rendered.
        expect(find.text('Top Ranked Athletes'), findsNothing);
        expect(find.text('Verified Venues Near You'), findsNothing);
        expect(find.text('Recent Sanctioned Bouts'), findsNothing);
        expect(find.text('No federation activity in this view yet'), findsOneWidget);
      },
    );
  });

  group('MYTH-06B Radar — Live Map, Accessible Signals, Privacy & Offline Queue', () {
    testWidgets(
      'RadarDiscoverEntryCard renders cleanly in both themes and honors ReducedMotion',
      (tester) async {
        for (final visualTheme in ArmSphereVisualTheme.values) {
          await tester.pumpWidget(
            _wrapWithTheme(
              visualTheme: visualTheme,
              disableAnimations: true,
              overrides: const [],
              child: const Scaffold(
                body: Center(child: RadarDiscoverEntryCard()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('ARMSPHERE RADAR'), findsOneWidget);
          expect(find.text('OPEN RADAR'), findsOneWidget);
          expect(find.byKey(const ValueKey('radar_entry_pulse_ring')),
              findsOneWidget);
        }
      },
    );

    testWidgets(
      'RadarScreen keeps live FlutterMap vector canvas, shows Gold/Steel Blue/Crimson signal filters & privacy badge',
      (tester) async {
        final hive = _FakeHiveStorage();
        final radarRepo = _FakeRadarRepository(
          hive,
          pins: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'evt_1',
              'pinType': 'EVENT',
              'title': 'Sher-e-Punjab Championship',
              'subtitle': 'Lahore Arena',
              'latitude': 31.5204,
              'longitude': 74.3587,
              'city': 'Lahore',
              'province': 'Punjab',
              'status': 'REGISTRATION_OPEN',
              'startDate': DateTime.now()
                  .add(const Duration(days: 5))
                  .toUtc()
                  .toIso8601String(),
            },
            <String, dynamic>{
              'id': 'ven_1',
              'pinType': 'VENUE',
              'title': 'Iron Grip Gym',
              'subtitle': '31.52040, 74.35870',
              'latitude': 31.5250,
              'longitude': 74.3610,
              'city': 'Lahore',
              'province': 'Punjab',
              'tableCount': 4,
              'isVerified': true,
            },
            <String, dynamic>{
              'id': 'bcn_1',
              'userId': 'user_other',
              'pinType': 'BEACON',
              'beaconType': 'SPARRING',
              'title': 'Evening Toproll Sparring',
              'subtitle': 'Bilal Khan',
              'latitude': 31.5300,
              'longitude': 74.3650,
              'weightClass': '85kg',
              'armPreference': 'RIGHT',
              'expiresAt': DateTime.now()
                  .add(const Duration(hours: 4))
                  .toUtc()
                  .toIso8601String(),
            },
          ],
        );

        await tester.pumpWidget(
          _wrapWithTheme(
            visualTheme: ArmSphereVisualTheme.forgedMythic,
            overrides: [
              hiveStorageProvider.overrideWithValue(hive),
              authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuth)),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier(const <String, dynamic>{
                  'id': 'user_athlete_01',
                  'locationVisibility': 'TRAVEL_ONLY',
                  'latitude': 31.5204,
                  'longitude': 74.3587,
                }),
              ),
              radarRepositoryProvider.overrideWithValue(radarRepo),
              offlineSyncManagerProvider
                  .overrideWithValue(_FakeOfflineSyncManager(hive)),
            ],
            child: const RadarScreen(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Live FlutterMap vector canvas (never replaced by MythicBackdropScaffold).
        expect(find.byType(FlutterMap), findsOneWidget);
        expect(find.byType(MythicBackdropScaffold), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);

        // Privacy mode clarity badge reflects TRAVEL_ONLY cleanly.
        expect(find.byKey(const ValueKey('radar_privacy_mode_badge')),
            findsOneWidget);
        expect(find.text('TRAVEL ONLY • HOME HIDDEN'), findsOneWidget);

        // Signal filter chips with icons & text labels.
        expect(find.byKey(const ValueKey('radar_filter_all')), findsOneWidget);
        expect(
            find.byKey(const ValueKey('radar_filter_events')), findsOneWidget);
        expect(
            find.byKey(const ValueKey('radar_filter_venues')), findsOneWidget);
        expect(
            find.byKey(const ValueKey('radar_filter_beacons')), findsOneWidget);
      },
    );

    testWidgets(
      'RadarCarouselCard displays city/region, table count, distance, actions, and zero raw lat/lng',
      (tester) async {
        final venuePin = RadarPin.fromMap(const <String, dynamic>{
          'id': 'ven_clean_01',
          'pinType': 'VENUE',
          'title': 'Iron Grip Armwrestling Club',
          'subtitle': '31.52040, 74.35870',
          'address': '31.52040, 74.35870',
          'city': 'Lahore',
          'province': 'Punjab',
          'latitude': 31.5204,
          'longitude': 74.3587,
          'tableCount': 4,
          'isVerified': true,
        });

        await tester.pumpWidget(
          _wrapWithTheme(
            visualTheme: ArmSphereVisualTheme.forgedMythic,
            overrides: const [],
            child: Scaffold(
              body: RadarCarouselCard(
                pin: venuePin,
                isSelected: true,
                isOwned: false,
                referenceCenter: const LatLng(31.5100, 74.3500),
                onTapCard: () {},
                onPrimaryAction: () {},
                onDirections: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('VERIFIED VENUE'), findsOneWidget);
        expect(find.text('Iron Grip Armwrestling Club'), findsOneWidget);
        expect(find.text('Lahore, Punjab'), findsOneWidget);
        expect(find.text('4 Pro Tables'), findsOneWidget);
        expect(find.textContaining('km'), findsOneWidget);
        expect(find.text('Get Directions'), findsOneWidget);
        expect(find.text('View Details'), findsOneWidget);
        // Raw coordinates MUST NEVER appear on user-facing cards.
        expect(find.textContaining('31.52040'), findsNothing);
        expect(find.textContaining('74.35870'), findsNothing);
      },
    );

    testWidgets(
      'RadarFilterSheet and DropBeaconSheet use opaque modal surfaces with zero BackdropFilter',
      (tester) async {
        await tester.pumpWidget(
          _wrapWithTheme(
            visualTheme: ArmSphereVisualTheme.forgedMythic,
            overrides: const [],
            child: const Scaffold(
              body: RadarFilterSheet(initialFilter: RadarFilterState()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byKey(const ValueKey('radar_filter_sheet_surface')),
            findsOneWidget);
        expect(find.text('Venues & Clubs'), findsOneWidget);

        await tester.pumpWidget(
          _wrapWithTheme(
            visualTheme: ArmSphereVisualTheme.forgedMythic,
            overrides: const [],
            child: const Scaffold(
              body: DropBeaconSheet(
                initialLatitude: 31.5204,
                initialLongitude: 74.3587,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byKey(const ValueKey('drop_beacon_sheet_surface')),
            findsOneWidget);

        // Advance to Step 2 and verify privacy reminder is visible with zero raw coordinates.
        await tester.tap(find.text('CONTINUE TO DETAILS'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('drop_beacon_privacy_note')),
            findsOneWidget);
        expect(find.textContaining('31.5204'), findsNothing);
      },
    );

    test(
      'RadarNotifier.dropBeacon queues offline spatial mutation cleanly when device is offline',
      () async {
        final hive = _FakeHiveStorage();
        final offlineSync = _FakeOfflineSyncManager(hive);
        final radarRepo = _FakeRadarRepository(hive, failCreateOffline: true);

        final container = ProviderContainer(
          overrides: [
            hiveStorageProvider.overrideWithValue(hive),
            authProvider.overrideWith((_) => _FakeAuthNotifier(_athleteAuth)),
            radarRepositoryProvider.overrideWithValue(radarRepo),
            offlineSyncManagerProvider.overrideWithValue(offlineSync),
          ],
        );
        addTearDown(container.dispose);

        final result = await container.read(radarProvider.notifier).dropBeacon(
              beaconType: 'SPARRING',
              title: 'Offline Table Session',
              latitude: 31.5204,
              longitude: 74.3587,
              weightClass: '85kg',
              armPreference: 'RIGHT',
              durationHours: 6,
            );

        expect(result.queuedOffline, isTrue);
        expect(result.pin.isPendingOffline, isTrue);
        expect(offlineSync.spatialMutations.length, 1);
        expect(offlineSync.spatialMutations.first['actionType'],
            'CREATE_RADAR_BEACON');
        expect(container.read(radarProvider).visiblePins.length, 1);
      },
    );
  });

  group('MYTH-06B Training Venues & Pickup Meetups — Dual Theme & Truthfulness', () {
    for (final visualTheme in ArmSphereVisualTheme.values) {
      testWidgets(
        'VenueDirectoryScreen renders arenaBackdrop, sanitized addresses, table count, and clearable Region filter (${visualTheme.name})',
        (tester) async {
          final hive = _FakeHiveStorage();
          final venueRepo = _RecordingVenueRepository(
            hive,
            venues: _sampleVenues(),
          );

          await tester.pumpWidget(
            _wrapWithTheme(
              visualTheme: visualTheme,
              overrides: [
                hiveStorageProvider.overrideWithValue(hive),
                venueRepositoryProvider.overrideWithValue(venueRepo),
                venueFilterProvider.overrideWith(
                  (_) => const VenueFilter(province: 'Punjab'),
                ),
              ],
              child: const VenueDirectoryScreen(),
            ),
          );
          await tester.pumpAndSettle();

          final scaffold = tester.widget<MythicBackdropScaffold>(
            find.byType(MythicBackdropScaffold),
          );
          expect(scaffold.visualSlot, ArmSphereVisualSlot.arenaBackdrop);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byKey(const ValueKey('venue_directory_create_button')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('venue_active_filter_bar')),
              findsOneWidget);
          expect(find.text('Iron Grip Armwrestling Club'), findsOneWidget);
          expect(find.text('CERTIFIED TABLES'), findsOneWidget);
          expect(find.text('4 PRO TABLES'), findsOneWidget);
          // Sanitized address: zero raw lat/lng leaked!
          expect(find.textContaining('31.52040'), findsNothing);
          expect(find.textContaining('Gulberg III, Lahore, Punjab'),
              findsOneWidget);
        },
      );

      testWidgets(
        'InformalEventDirectoryScreen renders arenaBackdrop, sanitized location, and preserved HOST MEETUP action (${visualTheme.name})',
        (tester) async {
          final hive = _FakeHiveStorage();
          final meetupRepo = _FakeInformalEventRepository(
            hive,
            events: _sampleMeetups(),
          );

          await tester.pumpWidget(
            _wrapWithTheme(
              visualTheme: visualTheme,
              overrides: [
                hiveStorageProvider.overrideWithValue(hive),
                informalEventRepositoryProvider.overrideWithValue(meetupRepo),
              ],
              child: const InformalEventDirectoryScreen(),
            ),
          );
          await tester.pumpAndSettle();

          final scaffold = tester.widget<MythicBackdropScaffold>(
            find.byType(MythicBackdropScaffold),
          );
          expect(scaffold.visualSlot, ArmSphereVisualSlot.arenaBackdrop);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(
            find.byKey(
              const ValueKey('informal_event_directory_create_button'),
            ),
            findsOneWidget,
          );
          expect(
            find.text('Friday Night Strap & Toproll Pull'),
            findsOneWidget,
          );
          expect(find.text('6 PULLERS JOINED'), findsOneWidget);
          expect(find.text('LAHORE'), findsOneWidget);
        },
      );
    }
  });
}
