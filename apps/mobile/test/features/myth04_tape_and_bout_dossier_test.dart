import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/cache/mythic_swr_cache.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/live_matches_provider.dart';
import 'package:mobile/core/providers/messaging_provider.dart';
import 'package:mobile/core/providers/notification_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/armsphere_image.dart';
import 'package:mobile/core/widgets/mythic_swr_banner.dart';
import 'package:mobile/core/widgets/mythic_typography.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/match/models/match_dossier_models.dart';
import 'package:mobile/features/match/screens/head_to_head_screen.dart';
import 'package:mobile/features/match/screens/match_detail_screen.dart';
import 'package:mobile/features/notifications/screens/notification_screens.dart';

class _TestAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _TestAuthNotifier(super.state);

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

class _FakeAthleteComparisonNotifier extends AthleteComparisonNotifier {
  final Map<String, dynamic> _data;
  _FakeAthleteComparisonNotifier(this._data);

  @override
  Future<Map<String, dynamic>> build(AthleteComparisonArgs arg) async => _data;
}

class _FakeMatchDetailNotifier extends MatchDetailNotifier {
  final Map<String, dynamic> _data;
  _FakeMatchDetailNotifier(this._data);

  @override
  Future<Map<String, dynamic>> build(String arg) async => _data;

  @override
  Future<void> refresh({bool forceRefresh = true}) async {}
}

class _FakeConversationsNotifier extends ConversationsNotifier {
  String? lastParticipantId;

  @override
  Future<List<Map<String, dynamic>>> build() async => const [];

  @override
  Future<Map<String, dynamic>?> getOrCreateConversation(
    String participantId,
  ) async {
    lastParticipantId = participantId;
    return <String, dynamic>{'id': 'conv_opp_1'};
  }
}

class _FakeNotificationNotifier extends NotificationNotifier {
  final List<Map<String, dynamic>> _items;
  String? lastMarkedReadId;

  _FakeNotificationNotifier(this._items);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;

  @override
  Future<void> markAsRead(String notificationId) async {
    lastMarkedReadId = notificationId;
  }
}

class _FakeAthleteRepository implements AthleteRepository {
  final List<Map<String, dynamic>> searchResults;

  _FakeAthleteRepository({this.searchResults = const []});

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
    if (query.isEmpty) return searchResults;
    final q = query.toLowerCase();
    return searchResults
        .where(
          (a) => (a['displayName'] ?? '').toString().toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMatchRepository implements MatchRepository {
  Map<String, dynamic> nextResponse;
  bool shouldThrow;
  int callCount = 0;

  _FakeMatchRepository({
    required this.nextResponse,
    this.shouldThrow = false,
  });

  @override
  Future<Map<String, dynamic>> getMatchById(
    String matchId, {
    CancelToken? cancelToken,
    bool forceRefresh = false,
  }) async {
    callCount++;
    if (shouldThrow) {
      throw Exception('Simulated offline failure');
    }
    return nextResponse;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    MythicSwrStore.clearGlobalMemoryCache();
    BoutCelebrationTracker.clearMemory();
  });

  group('MYTH-04 Pure Domain & Tracker Tests', () {
    test('resolveTapeComparisonFavorability handles exact ELO ties symmetrically', () {
      final even = resolveTapeComparisonFavorability(
        redElo: 1850,
        blueElo: 1850,
        redName: 'Red Athlete',
        blueName: 'Blue Athlete',
      );

      expect(even.isEven, isTrue);
      expect(even.redFavored, isFalse);
      expect(even.blueFavored, isFalse);
      expect(even.eloDiff, 0);
      expect(even.headline, 'EVEN MATCHUP');
      expect(even.badgeLabel, 'DEAD HEAT');
      expect(even.combinedLabel, 'EVEN MATCHUP • DEAD HEAT');

      final redLead = resolveTapeComparisonFavorability(
        redElo: 2010,
        blueElo: 1990,
        redName: 'Tariq',
        blueName: 'Bilal',
      );
      expect(redLead.isEven, isFalse);
      expect(redLead.redFavored, isTrue);
      expect(redLead.blueFavored, isFalse);

      final blueLead = resolveTapeComparisonFavorability(
        redElo: 1780,
        blueElo: 1920,
        redName: 'Tariq',
        blueName: 'Bilal',
      );
      expect(blueLead.isEven, isFalse);
      expect(blueLead.redFavored, isFalse);
      expect(blueLead.blueFavored, isTrue);
    });

    test('resolveBilateralBarDominance never grants tie highlight to Red Corner', () {
      final physicalTie = resolveBilateralBarDominance(
        redVal: 42.0,
        blueVal: 42.0,
        isPhysical: true,
      );
      expect(physicalTie.isTie, isTrue);
      expect(physicalTie.redLeads, isFalse);
      expect(physicalTie.blueLeads, isFalse);

      final eloTie = resolveBilateralBarDominance(
        redVal: 1500.0,
        blueVal: 1500.0,
        isPhysical: false,
      );
      expect(eloTie.isTie, isTrue);
      expect(eloTie.redLeads, isFalse);
      expect(eloTie.blueLeads, isFalse);
    });

    test('resolveBoutDossierPresentation gates winner highlights and Pin Dominance strictly', () {
      final verified = resolveBoutDossierPresentation({
        'id': 'm_verified',
        'status': 'VERIFIED',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'winnerId': 'ath_a',
        'scoreLine': '3-1',
        'parsedScoreA': 3,
        'parsedScoreB': 1,
        'resultMethod': 'SCORE_LINE',
        'scoreOrientationStatus': 'CONSISTENT',
        'scoreWinnerMismatch': false,
        'pinDominanceAvailable': false,
      });
      expect(verified.canHighlightWinner, isTrue);
      expect(verified.isAWinner, isTrue);
      expect(verified.isBWinner, isFalse);
      expect(verified.showWinnerBanner, isTrue);
      expect(verified.showPinDominanceModule, isFalse);

      for (final blockedStatus in <String>[
        'PENDING_VERIFICATION',
        'SCHEDULED',
        'LIVE',
        'IN_PROGRESS',
        'DISPUTED',
        'VOID',
      ]) {
        final blocked = resolveBoutDossierPresentation({
          'id': 'm_$blockedStatus',
          'status': blockedStatus,
          'athleteAId': 'ath_a',
          'athleteBId': 'ath_b',
          'winnerId': 'ath_a',
          'scoreLine': '3-0',
          'parsedScoreA': 3,
          'parsedScoreB': 0,
          'resultMethod': 'SCORE_LINE',
          'scoreOrientationStatus': 'CONSISTENT',
          'scoreWinnerMismatch': false,
        });
        expect(
          blocked.canHighlightWinner,
          isFalse,
          reason: '$blockedStatus must stay neutral',
        );
        expect(blocked.isAWinner, isFalse);
        expect(blocked.showWinnerBanner, isFalse);
      }

      final conflicted = resolveBoutDossierPresentation({
        'id': 'm_conflict',
        'status': 'VERIFIED',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'winnerId': 'ath_a',
        'scoreLine': '1-3',
        'parsedScoreA': 1,
        'parsedScoreB': 3,
        'scoreOrientationStatus': 'CONFLICT',
        'scoreWinnerMismatch': true,
        'pinDominanceAvailable': true,
        'pinCountA': 3,
        'pinCountB': 1,
      });
      expect(conflicted.canHighlightWinner, isFalse);
      expect(conflicted.showWinnerBanner, isFalse);
      expect(conflicted.showPinDominanceModule, isFalse);

      final withRealPins = resolveBoutDossierPresentation({
        'id': 'm_pins',
        'status': 'COMPLETED',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'winnerId': 'ath_b',
        'scoreLine': '1-3',
        'parsedScoreA': 1,
        'parsedScoreB': 3,
        'scoreOrientationStatus': 'CONSISTENT',
        'scoreWinnerMismatch': false,
        'pinDominanceAvailable': true,
        'pinCountA': 1,
        'pinCountB': 3,
      });
      expect(withRealPins.showPinDominanceModule, isTrue);
      expect(withRealPins.pinCountA, 1);
      expect(withRealPins.pinCountB, 3);
      expect(withRealPins.isBWinner, isTrue);
    });

    test('BoutCelebrationTracker isolates by user & matchId and blocks revisits/archived/reopened/reducedMotion', () async {
      final fakeHive = _FakeHiveStorage();
      final tracker = BoutCelebrationTracker(hiveStorage: fakeHive);

      final eligible = resolveBoutDossierPresentation({
        'id': 'm_100',
        'status': 'VERIFIED',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'winnerId': 'ath_a',
        'challengerEloDelta': 18,
      });

      expect(
        tracker.shouldAnimateReveal(
          userScope: 'usr_1',
          matchId: 'm_100',
          presentation: eligible,
          reducedMotion: false,
        ),
        isTrue,
      );

      // Reduced motion suppresses reveal
      expect(
        tracker.shouldAnimateReveal(
          userScope: 'usr_1',
          matchId: 'm_100',
          presentation: eligible,
          reducedMotion: true,
        ),
        isFalse,
      );

      await tracker.markSeen(userScope: 'usr_1', matchId: 'm_100');

      // Same user revisit is static
      expect(
        tracker.shouldAnimateReveal(
          userScope: 'usr_1',
          matchId: 'm_100',
          presentation: eligible,
          reducedMotion: false,
        ),
        isFalse,
      );

      // Different user still gets first-view reveal
      expect(
        tracker.shouldAnimateReveal(
          userScope: 'usr_2',
          matchId: 'm_100',
          presentation: eligible,
          reducedMotion: false,
        ),
        isTrue,
      );

      // Archived or reopened bouts never reveal
      final archived = resolveBoutDossierPresentation({
        'id': 'm_arch',
        'status': 'VERIFIED',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'winnerId': 'ath_a',
        'isArchived': true,
        'challengerEloDelta': 12,
      });
      expect(
        tracker.shouldAnimateReveal(
          userScope: 'usr_3',
          matchId: 'm_arch',
          presentation: archived,
          reducedMotion: false,
        ),
        isFalse,
      );

      final reopened = resolveBoutDossierPresentation({
        'id': 'm_reopen',
        'status': 'VERIFIED',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'winnerId': 'ath_a',
        'isReopened': true,
        'challengerEloDelta': 12,
      });
      expect(
        tracker.shouldAnimateReveal(
          userScope: 'usr_3',
          matchId: 'm_reopen',
          presentation: reopened,
          reducedMotion: false,
        ),
        isFalse,
      );
    });
  });

  for (final visualTheme in ArmSphereVisualTheme.values) {
    final themeTag = visualTheme.displayName;

    group('MYTH-04 HeadToHeadScreen Dual-Theme ($themeTag)', () {
      Future<void> pumpTape(
        WidgetTester tester, {
        required Map<String, dynamic> comparisonData,
        String id1 = 'ath_red',
        String id2 = 'ath_blue',
        double width = 360,
        double height = 800,
        double textScale = 1.0,
        bool disableAnimations = true,
        GoRouter? router,
        _FakeConversationsNotifier? fakeConversations,
        _FakeAthleteRepository? fakeRepo,
      }) async {
        tester.view.physicalSize = Size(width, height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final app = router == null
            ? MaterialApp(
                theme: AppTheme.themeFor(visualTheme),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(textScale),
                    disableAnimations: disableAnimations,
                  ),
                  child: child!,
                ),
                home: HeadToHeadScreen(athleteId1: id1, athleteId2: id2),
              )
            : MaterialApp.router(
                theme: AppTheme.themeFor(visualTheme),
                routerConfig: router,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(textScale),
                    disableAnimations: disableAnimations,
                  ),
                  child: child!,
                ),
              );

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {'id': 'usr_self', 'role': 'ATHLETE'},
                  ),
                ),
              ),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier({
                  'id': id1,
                  'userId': 'usr_self',
                }),
              ),
              athleteComparisonProvider.overrideWith(
                () => _FakeAthleteComparisonNotifier(comparisonData),
              ),
              conversationsProvider.overrideWith(
                () => fakeConversations ?? _FakeConversationsNotifier(),
              ),
              if (fakeRepo != null)
                athleteRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: app,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }

      testWidgets('exact ELO ties render EVEN MATCHUP • DEAD HEAT on both Right and Left arms with zero BackdropFilter', (tester) async {
        final tiedData = <String, dynamic>{
          'athlete1': {
            'id': 'ath_red',
            'userId': 'usr_self',
            'displayName': 'Hamza "Iron Forearm" Qureshi Khan',
            'province': 'Punjab',
            'weightClass': '-95 KG',
            'rightArmElo': 1750,
            'leftArmElo': 1690,
            'eloRating': 1750,
            'wins': 8,
            'losses': 2,
            'measurements': {'forearmCircumference': 42.0},
          },
          'athlete2': {
            'id': 'ath_blue',
            'userId': 'usr_opp',
            'displayName': 'Bilal "Titan Grip" Raza Malik',
            'province': 'Sindh',
            'weightClass': '-95 KG',
            'rightArmElo': 1750,
            'leftArmElo': 1690,
            'eloRating': 1750,
            'wins': 8,
            'losses': 2,
            'measurements': {'forearmCircumference': 42.0},
          },
          'headToHead': {
            'totalEncounters': 2,
            'rightArmAthlete1Wins': 1,
            'rightArmAthlete2Wins': 1,
            'leftArmAthlete1Wins': 1,
            'leftArmAthlete2Wins': 1,
          },
        };

        await pumpTape(
          tester,
          comparisonData: tiedData,
          textScale: 1.4,
        );

        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(StaticSafeNameText), findsWidgets);
        expect(find.byType(TabularMetricText), findsWidgets);
        expect(find.textContaining('EVEN MATCHUP'), findsOneWidget);
        expect(find.text('DEAD HEAT'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Left Arm — exact tie must remain symmetrical!
        await tester.tap(find.text('LEFT'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.textContaining('EVEN MATCHUP'), findsOneWidget);
        expect(find.text('DEAD HEAT'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('null-safe biometrics prioritize populated rows, keep unrecorded collapsed without 0.0 cm, and route Complete Your Tape', (tester) async {
        String? navigatedLocation;
        final router = GoRouter(
          initialLocation: '/matches/head-to-head',
          routes: [
            GoRoute(
              path: '/matches/head-to-head',
              builder: (_, __) => const HeadToHeadScreen(
                athleteId1: 'ath_red',
                athleteId2: 'ath_blue',
              ),
            ),
            GoRoute(
              path: '/athlete/profile',
              builder: (_, state) {
                navigatedLocation = state.matchedLocation;
                return const Scaffold(body: Text('Profile Target'));
              },
            ),
          ],
        );

        final partialData = <String, dynamic>{
          'athlete1': {
            'id': 'ath_red',
            'userId': 'usr_self',
            'displayName': 'Athlete One',
            'rightArmElo': 1800,
            'measurements': {'forearmCircumference': 43.0},
          },
          'athlete2': {
            'id': 'ath_blue',
            'userId': 'usr_opp',
            'displayName': 'Athlete Two',
            'rightArmElo': 1740,
            'measurements': <String, dynamic>{},
          },
        };

        await pumpTape(
          tester,
          comparisonData: partialData,
          router: router,
        );

        expect(find.text('FOREARM CIRCUMFERENCE'), findsOneWidget);
        expect(find.textContaining('0.0 cm'), findsNothing);

        final drawerFinder = find.byKey(const ValueKey('tape_unrecorded_drawer'));
        await tester.scrollUntilVisible(drawerFinder, 300);
        expect(drawerFinder, findsOneWidget);
        expect(find.textContaining('Unrecorded Measurements'), findsOneWidget);

        // Expand unrecorded disclosure
        await tester.tap(find.byKey(const ValueKey('tape_unrecorded_toggle')));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('HIDE'), findsOneWidget);

        // Tap Complete Your Tape CTA
        final ctaFinder =
            find.byKey(const ValueKey('tape_complete_profile_cta'));
        await tester.scrollUntilVisible(ctaFinder, 200);
        await tester.tap(ctaFinder);
        await tester.pumpAndSettle();
        expect(navigatedLocation, '/athlete/profile');
      });

      testWidgets('Swap Red/Blue picker opens opaque sheet and Message Opponent creates conversation', (tester) async {
        final fakeConversations = _FakeConversationsNotifier();
        final fakeRepo = _FakeAthleteRepository(
          searchResults: [
            {
              'id': 'ath_new_opp',
              'displayName': 'Usman "Steel Hook" Jatt',
              'weightClass': '-95 KG',
              'province': 'Punjab',
              'rightArmElo': 1915,
            },
          ],
        );
        String? pushedMessageRoute;

        final router = GoRouter(
          initialLocation: '/matches/head-to-head',
          routes: [
            GoRoute(
              path: '/matches/head-to-head',
              builder: (_, __) => const HeadToHeadScreen(
                athleteId1: 'ath_red',
                athleteId2: 'ath_blue',
              ),
            ),
            GoRoute(
              path: '/messages/:id',
              builder: (_, state) {
                pushedMessageRoute = '/messages/${state.pathParameters['id']}';
                return const Scaffold(body: Text('Chat Thread'));
              },
            ),
          ],
        );

        final matchData = <String, dynamic>{
          'athlete1': {
            'id': 'ath_red',
            'userId': 'usr_self',
            'displayName': 'Red Contender',
            'rightArmElo': 1850,
          },
          'athlete2': {
            'id': 'ath_blue',
            'userId': 'usr_opp_99',
            'displayName': 'Blue Contender',
            'rightArmElo': 1820,
          },
        };

        await pumpTape(
          tester,
          comparisonData: matchData,
          router: router,
          fakeConversations: fakeConversations,
          fakeRepo: fakeRepo,
        );

        // 1. Open Swap Blue modal picker
        final swapBlueFinder = find.byKey(const ValueKey('tape_swap_blue_button'));
        await tester.scrollUntilVisible(swapBlueFinder, 300);
        await tester.ensureVisible(swapBlueFinder);
        await tester.pumpAndSettle();
        await tester.tap(swapBlueFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('SELECT BLUE CORNER CONTENDER'), findsOneWidget);
        expect(find.text('Usman "Steel Hook" Jatt'), findsOneWidget);

        // Dismiss picker sheet cleanly
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();

        // 2. Tap Message Opponent
        final msgBtn = find.byKey(const ValueKey('tape_message_opponent_button'));
        await tester.scrollUntilVisible(msgBtn, 200);
        await tester.ensureVisible(msgBtn);
        await tester.pumpAndSettle();
        await tester.tap(msgBtn);
        await tester.pumpAndSettle();

        expect(fakeConversations.lastParticipantId, 'usr_opp_99');
        expect(pushedMessageRoute, '/messages/conv_opp_1');
      });
    });

    group('MYTH-04 MatchDetailScreen Dual-Theme ($themeTag)', () {
      Future<void> pumpBout(
        WidgetTester tester, {
        required String matchId,
        required Map<String, dynamic> matchData,
        double width = 360,
        double height = 800,
        double textScale = 1.0,
        bool disableAnimations = true,
      }) async {
        tester.view.physicalSize = Size(width, height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {'id': 'usr_1', 'role': 'ATHLETE'},
                  ),
                ),
              ),
              matchDetailProvider.overrideWith(
                () => _FakeMatchDetailNotifier(matchData),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(visualTheme),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(textScale),
                  disableAnimations: disableAnimations,
                ),
                child: child!,
              ),
              home: MatchDetailScreen(matchId: matchId),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }

      testWidgets('verified mismatch-free bout renders crown & banner, omits inferred 3-0 pins, handles missing eventName, zero BackdropFilter/overflow', (tester) async {
        await pumpBout(
          tester,
          matchId: 'match_ver_1',
          textScale: 1.4,
          matchData: {
            'id': 'match_ver_1',
            'status': 'VERIFIED',
            'athleteAId': 'ath_a',
            'athleteBId': 'ath_b',
            'athleteAName': 'Sultan "Iron Elbow" Mahmood',
            'athleteBName': 'Faisal "Anchor" Tariq',
            'winnerId': 'ath_a',
            'scoreLine': '3-0',
            'parsedScoreA': 3,
            'parsedScoreB': 0,
            'resultMethod': 'SCORE_LINE',
            'scoreOrientationStatus': 'CONSISTENT',
            'scoreWinnerMismatch': false,
            'pinDominanceAvailable': false,
            'eventName': null,
            'challengerElo': 1920,
            'opponentElo': 1840,
            'challengerEloDelta': 16,
            'opponentEloDelta': -16,
          },
        );

        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(StaticSafeNameText), findsWidgets);
        expect(find.byType(TabularMetricText), findsWidgets);
        expect(find.byType(ArmSphereImage), findsWidgets);

        expect(
          find.byKey(const ValueKey('bout_winner_crown_badge')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('bout_official_winner_banner')),
          findsOneWidget,
        );
        expect(find.text('PIN DOMINANCE'), findsNothing);
        expect(
          find.byKey(const ValueKey('pin_dominance_module')),
          findsNothing,
        );
        expect(
          find.text('Sanctioned Open / Independent Match'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('PENDING_VERIFICATION, DISPUTED, and CONFLICT bouts stay strictly neutral with zero crown or OFFICIAL WINNER banner', (tester) async {
        for (final entry in <String, Map<String, dynamic>>{
          'pending': {
            'id': 'm_pend',
            'status': 'PENDING_VERIFICATION',
            'athleteAId': 'a',
            'athleteBId': 'b',
            'athleteAName': 'Alpha',
            'athleteBName': 'Beta',
            'winnerId': 'a',
            'scoreLine': '3-0',
            'parsedScoreA': 3,
            'parsedScoreB': 0,
            'scoreOrientationStatus': 'CONSISTENT',
            'scoreWinnerMismatch': false,
          },
          'disputed': {
            'id': 'm_disp',
            'status': 'DISPUTED',
            'athleteAId': 'a',
            'athleteBId': 'b',
            'athleteAName': 'Alpha',
            'athleteBName': 'Beta',
            'winnerId': 'a',
            'scoreLine': '3-1',
            'parsedScoreA': 3,
            'parsedScoreB': 1,
            'scoreOrientationStatus': 'CONSISTENT',
            'scoreWinnerMismatch': false,
          },
          'conflict': {
            'id': 'm_conf',
            'status': 'VERIFIED',
            'athleteAId': 'a',
            'athleteBId': 'b',
            'athleteAName': 'Alpha',
            'athleteBName': 'Beta',
            'winnerId': 'a',
            'scoreLine': '1-3',
            'parsedScoreA': 1,
            'parsedScoreB': 3,
            'scoreOrientationStatus': 'CONFLICT',
            'scoreWinnerMismatch': true,
          },
        }.entries) {
          await pumpBout(
            tester,
            matchId: entry.value['id'] as String,
            matchData: entry.value,
          );
          expect(
            find.byKey(const ValueKey('bout_winner_crown_badge')),
            findsNothing,
            reason: '${entry.key} must not show crown badge',
          );
          expect(
            find.byKey(const ValueKey('bout_official_winner_banner')),
            findsNothing,
            reason: '${entry.key} must not show official winner banner',
          );
          expect(tester.takeException(), isNull);
        }
      });

      testWidgets('canonical pinDominanceAvailable renders 2-row centered PIN DOMINANCE card cleanly at 360dp and 1.4x scale', (tester) async {
        await pumpBout(
          tester,
          matchId: 'm_pins_real',
          textScale: 1.4,
          matchData: {
            'id': 'm_pins_real',
            'status': 'VERIFIED',
            'athleteAId': 'a',
            'athleteBId': 'b',
            'athleteAName': 'Raza',
            'athleteBName': 'Kamran',
            'winnerId': 'a',
            'scoreLine': '3-1',
            'parsedScoreA': 3,
            'parsedScoreB': 1,
            'scoreOrientationStatus': 'CONSISTENT',
            'scoreWinnerMismatch': false,
            'pinDominanceAvailable': true,
            'pinCountA': 3,
            'pinCountB': 1,
          },
        );

        expect(
          find.byKey(const ValueKey('pin_dominance_module')),
          findsOneWidget,
        );
        expect(find.text('PIN DOMINANCE'), findsOneWidget);
        expect(find.text('3 PINS'), findsOneWidget);
        expect(find.text('1 PINS'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('first-view celebration guard animates once and stays static on revisit', (tester) async {
        final bout = <String, dynamic>{
          'id': 'm_celeb_1',
          'status': 'VERIFIED',
          'athleteAId': 'a',
          'athleteBId': 'b',
          'athleteAName': 'Zain',
          'athleteBName': 'Saad',
          'winnerId': 'a',
          'scoreLine': '3-0',
          'parsedScoreA': 3,
          'parsedScoreB': 0,
          'scoreOrientationStatus': 'CONSISTENT',
          'scoreWinnerMismatch': false,
          'challengerElo': 1820,
          'challengerEloDelta': 22,
          'opponentElo': 1760,
          'opponentEloDelta': -22,
        };

        // First visit with animations enabled -> uses reveal key
        await pumpBout(
          tester,
          matchId: 'm_celeb_1',
          matchData: bout,
          disableAnimations: false,
        );
        expect(
          find.byKey(const ValueKey('elo_delta_m_celeb_1_reveal_22')),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 500));

        // Revisit mounts a fresh screen -> already seen -> static key
        await pumpBout(
          tester,
          matchId: 'm_celeb_1',
          matchData: bout,
          disableAnimations: false,
        );
        expect(
          find.byKey(const ValueKey('elo_delta_m_celeb_1_static_22')),
          findsOneWidget,
        );
      });
    });
  }

  group('MYTH-04 MatchDetailNotifier SWR Cache & Non-Destructive Error Recovery', () {
    testWidgets('shows cached dossier immediately, surfaces non-destructive SWR error banner on refresh fail, and recovers on Retry', (tester) async {
      final memoryBacking = <String, SwrCacheRecord>{};
      final swrStore = MythicSwrStore(memoryBacking: memoryBacking);
      const matchId = 'm_swr_1';

      await swrStore.writeRaw(
        'usr_swr',
        MythicSwrKeys.matchDetail(matchId),
        <String, dynamic>{
          'id': matchId,
          'status': 'VERIFIED',
          'athleteAId': 'a',
          'athleteBId': 'b',
          'athleteAName': 'Cached Red Fighter',
          'athleteBName': 'Cached Blue Fighter',
          'winnerId': 'a',
          'scoreLine': '3-2',
          'parsedScoreA': 3,
          'parsedScoreB': 2,
          'scoreOrientationStatus': 'CONSISTENT',
          'scoreWinnerMismatch': false,
        },
      );

      final fakeRepo = _FakeMatchRepository(
        shouldThrow: true,
        nextResponse: {
          'id': matchId,
          'status': 'VERIFIED',
          'athleteAId': 'a',
          'athleteBId': 'b',
          'athleteAName': 'Fresh Red Fighter',
          'athleteBName': 'Fresh Blue Fighter',
          'winnerId': 'a',
          'scoreLine': '3-2',
          'parsedScoreA': 3,
          'parsedScoreB': 2,
          'scoreOrientationStatus': 'CONSISTENT',
          'scoreWinnerMismatch': false,
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _TestAuthNotifier(
                AuthState(
                  status: AuthStatus.authenticated,
                  userProfile: {'id': 'usr_swr', 'role': 'ATHLETE'},
                ),
              ),
            ),
            mythicSwrStoreProvider.overrideWithValue(swrStore),
            matchRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const MatchDetailScreen(matchId: matchId),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Cached content remains visible alongside the non-destructive error banner
      expect(find.text('Cached Red Fighter'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('mythic_swr_stale_error_banner')),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);

      // Recover on retry
      fakeRepo.shouldThrow = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Fresh Red Fighter'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('mythic_swr_stale_error_banner')),
        findsNothing,
      );
    });
  });

  group('MYTH-04 Notification Deep-Link Routing', () {
    testWidgets('tapping MATCH_RESULT alert with matchId + teamId + eventId navigates directly to /matches/:matchId', (tester) async {
      String? pushedRoute;
      final fakeNotif = _FakeNotificationNotifier([
        {
          'id': 'notif_1',
          'category': 'MATCH_RESULT',
          'status': 'UNREAD',
          'title': 'Official Match Result Posted',
          'content': 'Your bout against Tariq has been finalized.',
          'metadata': {
            'matchId': 'match_deep_77',
            'teamId': 'team_should_not_override',
            'eventId': 'event_should_not_override',
          },
        },
      ]);

      final router = GoRouter(
        initialLocation: '/notifications',
        routes: [
          GoRoute(
            path: '/notifications',
            builder: (_, __) => const NotificationsListScreen(),
          ),
          GoRoute(
            path: '/matches/:id',
            builder: (_, state) {
              pushedRoute = '/matches/${state.pathParameters['id']}';
              return const Scaffold(body: Text('Bout Dossier Target'));
            },
          ),
          GoRoute(
            path: '/teams/:id',
            builder: (_, state) {
              pushedRoute = '/teams/${state.pathParameters['id']}';
              return const Scaffold(body: Text('Team Target'));
            },
          ),
          GoRoute(
            path: '/tournament/:id',
            builder: (_, state) {
              pushedRoute = '/tournament/${state.pathParameters['id']}';
              return const Scaffold(body: Text('Tournament Target'));
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _TestAuthNotifier(
                AuthState(
                  status: AuthStatus.authenticated,
                  userProfile: {'id': 'usr_1', 'role': 'ATHLETE'},
                ),
              ),
            ),
            notificationProvider.overrideWith(() => fakeNotif),
          ],
          child: MaterialApp.router(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            routerConfig: router,
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('Official Match Result Posted'));
      await tester.pumpAndSettle();

      expect(fakeNotif.lastMarkedReadId, 'notif_1');
      expect(pushedRoute, '/matches/match_deep_77');
    });
  });
}
