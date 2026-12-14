import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/constants/asset_paths.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/live_matches_provider.dart';
import 'package:mobile/core/providers/messaging_provider.dart';
import 'package:mobile/core/providers/notification_provider.dart';
import 'package:mobile/core/providers/rankings_provider.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/visual_preferences_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/athlete/models/arena_athlete_summary.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/athlete/widgets/next_competition_card.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';

class _TestAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _TestAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  final Map<String, dynamic> _profile;
  _FakeAthleteProfileNotifier(this._profile);

  @override
  Future<Map<String, dynamic>> build() async => _profile;
}

class _FakeLiveMatchesNotifier extends LiveMatchesNotifier {
  final List<Map<String, dynamic>> _matches;
  _FakeLiveMatchesNotifier([this._matches = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _matches;
}

class _FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> _items;
  _FakeTournamentNotifier([this._items = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;
}

class _FakeRankingsNotifier extends RankingsNotifier {
  final List<Map<String, dynamic>> _items;
  _FakeRankingsNotifier([this._items = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;
}

class _FakeMyTeamsNotifier extends MyTeamsNotifier {
  final List<Map<String, dynamic>> _teams;
  _FakeMyTeamsNotifier([this._teams = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _teams;
}

class _FakeConversationsNotifier extends ConversationsNotifier {
  final List<Map<String, dynamic>> _convos;
  _FakeConversationsNotifier([this._convos = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _convos;
}

class _FakeNotificationNotifier extends NotificationNotifier {
  final List<Map<String, dynamic>> _items;
  _FakeNotificationNotifier([this._items = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;
}

class _FakeVisualPreferencesNotifier extends VisualPreferencesNotifier {
  _FakeVisualPreferencesNotifier(super.ref, VisualPreferencesState initialState) {
    state = initialState;
  }
}

void main() {
  group('MYTH-03 Pure Domain Resolvers', () {
    test('resolveArenaAthleteSummary computes truthful team captaincy & never invents stats', () {
      final nonCaptainSummary = resolveArenaAthleteSummary(
        authProfile: {
          'id': 'usr_1',
          'displayName': 'Tariq Malik',
        },
        athleteProfile: {
          'id': 'ath_1',
          'userId': 'usr_1',
          'rightArmElo': 1760,
          'leftArmElo': 1680,
          'wins': 0,
          'losses': 0,
        },
        myTeams: [
          {
            'id': 'team_1',
            'name': 'Lahore Lions',
            'captainId': 'ath_999',
            'myRole': 'MEMBER',
          },
        ],
      );

      expect(nonCaptainSummary.displayName, 'Tariq Malik');
      expect(nonCaptainSummary.isTeamCaptain, isFalse);
      expect(nonCaptainSummary.hasTeamAffiliation, isTrue);
      expect(nonCaptainSummary.primaryTeamName, 'Lahore Lions');
      expect(nonCaptainSummary.hasRank, isFalse);
      expect(nonCaptainSummary.rankLabel, 'Unranked');
      expect(nonCaptainSummary.winRateLabel, isNull);
      expect(nonCaptainSummary.hasRealPhoto, isFalse);

      final captainSummary = resolveArenaAthleteSummary(
        authProfile: {'id': 'usr_1'},
        athleteProfile: {'id': 'ath_1', 'displayName': 'Tariq Malik'},
        myTeams: [
          {
            'id': 'team_1',
            'name': 'Lahore Lions',
            'captainId': 'ath_1',
          },
        ],
      );
      expect(captainSummary.isTeamCaptain, isTrue);
    });

    test('resolveArenaTrainingPreview formats 9-lift PRs and activity count cleanly', () {
      final now = DateTime.utc(2026, 5, 20, 12);
      final preview = resolveArenaTrainingPreview(
        trainingLogs: [
          {'id': 'log_1', 'date': now.toIso8601String()},
          {'id': 'log_2', 'date': now.subtract(const Duration(days: 2)).toIso8601String()},
        ],
        prs: [
          {'exerciseType': 'PRONATION_LIFT', 'weightKg': 42.5, 'arm': 'RIGHT'},
          {'exerciseType': 'BACK_PRESSURE', 'weightKg': 55.0, 'arm': 'RIGHT'},
        ],
        now: now,
      );

      expect(preview.loggedSessionCount, 2);
      expect(preview.loggedSessionsCount, 2);
      expect(preview.lastLoggedLabel, 'Today');
      expect(preview.lastSessionLabel, 'Today');
      expect(preview.totalPrCount, 2);
      expect(preview.peakPr?.exerciseLabel, 'Back Pressure');
      expect(preview.peakPr?.formattedWeight, '55 kg');
    });

    test('resolveActiveRegistrationSummaries sorts LIVE first, nearest date next, and excludes inactive/closed', () {
      final now = DateTime.utc(2026, 5, 10, 10);
      final summaries = resolveActiveRegistrationSummaries(
        now: now,
        tournaments: [
          {
            'id': 'evt_later',
            'name': 'Karachi Cup',
            'status': 'REGISTRATION_OPEN',
            'startDate': now.add(const Duration(days: 8)).toIso8601String(),
          },
          {
            'id': 'evt_live',
            'name': 'Islamabad Open',
            'status': 'LIVE',
            'startDate': now.add(const Duration(days: 3)).toIso8601String(),
          },
          {
            'id': 'evt_closed',
            'name': 'Old Championship',
            'status': 'COMPLETED',
            'startDate': now.subtract(const Duration(days: 10)).toIso8601String(),
          },
        ],
        registrations: [
          {
            'id': 'reg_withdrawn',
            'eventId': 'evt_later',
            'status': 'WITHDRAWN',
          },
          {
            'id': 'reg_later',
            'eventId': 'evt_later',
            'status': 'REGISTERED',
            'arm': 'RIGHT',
          },
          {
            'id': 'reg_live',
            'eventId': 'evt_live',
            'status': 'CHECKED_IN',
            'arm': 'LEFT',
          },
          {
            'id': 'reg_closed',
            'eventId': 'evt_closed',
            'status': 'REGISTERED',
          },
        ],
      );

      expect(summaries.length, 2);
      expect(summaries[0].eventId, 'evt_live');
      expect(summaries[0].registrationId, 'reg_live');
      expect(summaries[0].isLive, isTrue);
      expect(summaries[0].statusChipLabel, 'REGISTERED • LIVE');
      expect(summaries[1].eventId, 'evt_later');
      expect(summaries[1].registrationId, 'reg_later');
    });

    test('mergeAthleteRegistrationsForArena achieves parity with Competitions for PUBLISHED events', () {
      final now = DateTime.utc(2026, 5, 10, 10);
      final tournaments = <Map<String, dynamic>>[
        {
          'id': 'evt_sher',
          'name': 'Sher',
          'status': 'PUBLISHED',
          'startDate': now.add(const Duration(days: 5)).toIso8601String(),
          'myRegistration': {
            'id': 'reg_sher_1',
            'status': 'REGISTERED',
            'registeredWeightLabel': '70 KG',
            'registeredArm': 'RIGHT',
          },
        },
      ];

      final merged = mergeAthleteRegistrationsForArena(
        myRegistrations: const [],
        tournaments: tournaments,
      );
      final next = resolveNextCompetitionSummary(
        registrations: merged,
        tournaments: tournaments,
        now: now,
      );

      expect(next.kind, NextCompetitionStateKind.registered);
      expect(next.eventId, 'evt_sher');
      expect(next.registrationId, 'reg_sher_1');
      expect(next.title, 'Sher');
      expect(next.statusChipLabel, 'REGISTERED');
      expect(next.divisionSummary, contains('70 KG'));
      expect(next.divisionSummary, contains('Right Arm'));
    });
  });

  group('MYTH-03 Dual-Theme AthleteDashboardScreen Verification', () {
    Future<void> pumpArena(
      WidgetTester tester, {
      required ArmSphereVisualTheme visualTheme,
      double width = 360,
      double height = 800,
      double textScale = 1.0,
      bool disableAnimations = true,
      bool withUnreadInbox = false,
      bool withUnreadAlerts = false,
      List<Map<String, dynamic>> registrations = const [],
      List<Map<String, dynamic>> tournaments = const [],
      List<Map<String, dynamic>> matches = const [],
      List<Map<String, dynamic>> rankings = const [],
      GoRouter? router,
      String? customPortrait,
    }) async {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final profile = <String, dynamic>{
        'id': 'ath_1',
        'userId': 'usr_1',
        'displayName': 'Hamza "Iron Wrist" Jatt',
        'rank': '2',
        'rightArmElo': 1840,
        'leftArmElo': 1765,
        'armDominance': 'RIGHT',
        'weightKg': 94.5,
        'winRate': 82.0,
        'isVerified': true,
      };

      final child = router == null
          ? MaterialApp(
              theme: AppTheme.themeFor(visualTheme),
              builder: (context, inner) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(textScale),
                  disableAnimations: disableAnimations,
                ),
                child: inner!,
              ),
              home: const AthleteDashboardScreen(),
            )
          : MaterialApp.router(
              theme: AppTheme.themeFor(visualTheme),
              routerConfig: router,
              builder: (context, inner) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(textScale),
                  disableAnimations: disableAnimations,
                ),
                child: inner!,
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
                  userProfile: {
                    'id': 'usr_1',
                    'displayName': 'Hamza "Iron Wrist" Jatt',
                    'role': 'ATHLETE',
                  },
                ),
              ),
            ),
            athleteProfileProvider
                .overrideWith(() => _FakeAthleteProfileNotifier(profile)),
            liveMatchesProvider
                .overrideWith(() => _FakeLiveMatchesNotifier(matches)),
            tournamentProvider
                .overrideWith(() => _FakeTournamentNotifier(tournaments)),
            myRegistrationsProvider.overrideWith((ref) async => registrations),
            myTeamsProvider.overrideWith(() => _FakeMyTeamsNotifier()),
            conversationsProvider.overrideWith(
              () => _FakeConversationsNotifier(
                withUnreadInbox
                    ? [
                        {'id': 'c_1', 'unreadCount': 2},
                      ]
                    : const [],
              ),
            ),
            notificationProvider.overrideWith(
              () => _FakeNotificationNotifier(
                withUnreadAlerts
                    ? [
                        {'id': 'n_1', 'isRead': false},
                      ]
                    : const [],
              ),
            ),
            rankingsProvider
                .overrideWith(() => _FakeRankingsNotifier(rankings)),
            trainingLogProvider('ath_1').overrideWith((ref) async => const []),
            trainingLogPRsProvider('ath_1').overrideWith((ref) async => const []),
            if (customPortrait != null)
              visualPreferencesProvider.overrideWith(
                (ref) => _FakeVisualPreferencesNotifier(
                  ref,
                  VisualPreferencesState(customPortraitImage: customPortrait),
                ),
              ),
          ],
          child: child,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
    }

    for (final visualTheme in ArmSphereVisualTheme.values) {
      testWidgets(
        'renders AthleteDashboardScreen cleanly in ${visualTheme.name} with zero BackdropFilter and correct silhouette gating',
        (tester) async {
          await pumpArena(
            tester,
            visualTheme: visualTheme,
            width: 360,
            height: 800,
            textScale: 1.4,
            withUnreadInbox: true,
            withUnreadAlerts: true,
          );

          expect(tester.takeException(), isNull);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.text('ARMSPHERE'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('arena_header_inbox_button')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('arena_header_notifications_button')),
            findsOneWidget,
          );

          // Forged Mythic renders silhouette placeholder when photo is absent;
          // Classic Arena preserves backdrop composition unless custom photo provided.
          if (visualTheme == ArmSphereVisualTheme.forgedMythic) {
            expect(
              find.byKey(const ValueKey('arena_hero_default_avatar')),
              findsOneWidget,
            );
          } else {
            expect(
              find.byKey(const ValueKey('arena_hero_default_avatar')),
              findsNothing,
            );
          }

          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
      );
    }

    testWidgets('ELO arm switch updates active rating and reduced motion stays exception-free', (tester) async {
      await pumpArena(
        tester,
        visualTheme: ArmSphereVisualTheme.forgedMythic,
        disableAnimations: true,
      );

      expect(find.text('1840'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('arena_arm_pill_left')));
      await tester.tap(find.byKey(const ValueKey('arena_arm_pill_left')));
      await tester.pump();
      expect(find.text('1765'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('multi-registration selector switches active competition and binds QR pass params', (tester) async {
      String? capturedEventId;
      String? capturedRegId;

      final registrations = [
        {
          'eventId': 'evt_1',
          'registrationId': 'reg_1',
          'title': 'Islamabad Clash',
          'locationLabel': 'Jinnah Arena',
          'statusChipLabel': 'REGISTERED',
        },
        {
          'eventId': 'evt_2',
          'registrationId': 'reg_2',
          'title': 'Lahore Showdown',
          'locationLabel': 'Nishtar Park',
          'statusChipLabel': 'CHECKED IN',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: Scaffold(
            body: ArenaNextCompetitionCard(
              summary: NextCompetitionSummary(
                kind: NextCompetitionStateKind.registered,
                eventId: 'evt_1',
                registrationId: 'reg_1',
                title: 'Islamabad Clash',
                locationLabel: 'Jinnah Arena',
                statusChipLabel: 'REGISTERED',
              ),
              activeRegistrations: [
                for (final r in registrations)
                  NextCompetitionSummary(
                    kind: NextCompetitionStateKind.registered,
                    eventId: r['eventId'],
                    registrationId: r['registrationId'],
                    title: r['title']!,
                    locationLabel: r['locationLabel']!,
                    statusChipLabel: r['statusChipLabel']!,
                  ),
              ],
              onOpenQrPass: (eventId, regId) {
                capturedEventId = eventId;
                capturedRegId = regId;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('next_comp_selector_1')));
      await tester.pumpAndSettle();
      expect(find.text('Lahore Showdown'), findsOneWidget);

      await tester.tap(find.text('WEIGH-IN QR'));
      await tester.pumpAndSettle();
      expect(capturedEventId, 'evt_2');
      expect(capturedRegId, 'reg_2');
    });

    testWidgets('Recent Bouts and Global Top 3 rows push real detail and rankings routes', (tester) async {
      final visited = <String>[];
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, __) => const AthleteDashboardScreen(),
          ),
          GoRoute(
            path: '/matches/:id',
            builder: (_, state) {
              visited.add(state.uri.toString());
              return const Scaffold(body: Text('Match Detail Target'));
            },
          ),
          GoRoute(
            path: '/rankings',
            builder: (_, state) {
              visited.add(state.uri.toString());
              return const Scaffold(body: Text('Rankings Target'));
            },
          ),
        ],
      );

      await pumpArena(
        tester,
        visualTheme: ArmSphereVisualTheme.forgedMythic,
        router: router,
        matches: [
          {
            'id': 'match_target_42',
            'status': 'VERIFIED',
            'winnerId': 'ath_1',
            'athleteAId': 'ath_1',
            'athleteBName': 'Kamran Shah',
            'winMethod': 'PIN',
            'arm': 'RIGHT',
            'eloDelta': 18,
          },
        ],
        rankings: [
          {
            'athleteId': 'ath_top_1',
            'athleteName': 'Bilal Champion',
            'eloRating': 2240,
            'clubName': 'Punjab Iron',
          },
        ],
      );

      await tester.ensureVisible(find.text('vs Kamran Shah'));
      await tester.tap(find.text('vs Kamran Shah'));
      await tester.pumpAndSettle();
      expect(visited, contains('/matches/match_target_42'));

      router.pop();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Global Top 3'));
      await tester.tap(find.text('Global Top 3'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Bilal Champion'));
      await tester.tap(find.text('Bilal Champion'));
      await tester.pumpAndSettle();
      expect(visited.any((p) => p.startsWith('/rankings')), isTrue);
    });
  });
}
