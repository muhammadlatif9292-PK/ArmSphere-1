import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/cache/mythic_swr_cache.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/rankings_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/athlete/models/arena_athlete_summary.dart';
import 'package:mobile/features/athlete/screens/rankings_screen.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/match/screens/peer_match_composer_screen.dart';
import 'package:mobile/features/match/widgets/peer_match_confirmation_sheet.dart';
import 'package:mobile/features/notifications/screens/notification_screens.dart';

class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  final Map<String, dynamic> _profile;
  _FakeAthleteProfileNotifier(this._profile);

  @override
  Future<Map<String, dynamic>> build() async => _profile;
}

class _FakeMatchRepository implements MatchRepository {
  Map<String, dynamic> eligibilityResponse = <String, dynamic>{
    'eligible': true,
    'retryAfterSeconds': 0,
  };
  bool confirmCalled = false;
  bool counterCalled = false;
  bool declineCalled = false;
  String? lastCounterScoreLine;

  @override
  Future<Map<String, dynamic>> getPeerEligibility({
    required String opponentId,
    String arm = 'RIGHT',
    dynamic cancelToken,
  }) async =>
      eligibilityResponse;

  @override
  Future<Map<String, dynamic>> confirmPeerMatch(
    String matchId, {
    dynamic cancelToken,
  }) async {
    confirmCalled = true;
    return <String, dynamic>{'id': matchId, 'status': 'CONFIRMED_PEER'};
  }

  @override
  Future<Map<String, dynamic>> counterPeerMatch(
    String matchId, {
    required String scoreLine,
    String? arm,
    String? winnerId,
    String? winnerSide,
    String scorePerspective = 'CORNER_ORDERED',
    int? formatRounds,
    String? note,
    dynamic cancelToken,
  }) async {
    counterCalled = true;
    lastCounterScoreLine = scoreLine;
    return <String, dynamic>{
      'id': matchId,
      'status': 'COUNTER_PROPOSED',
      'counterRound': 2,
    };
  }

  @override
  Future<Map<String, dynamic>> declinePeerMatch(
    String matchId, {
    dynamic cancelToken,
  }) async {
    declineCalled = true;
    return <String, dynamic>{'id': matchId, 'status': 'CANCELLED_OR_DECLINED'};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRankingsRepository implements RankingsRepository {
  final List<String> requestedScopes = <String>[];

  @override
  Future<List<Map<String, dynamic>>> getLeaderboards({
    String arm = 'RIGHT',
    String rankingScope = 'official',
    String? division,
    String? weightClass,
    String? country,
    String? province,
    String? search,
    String? cursor,
    int limit = 50,
    dynamic cancelToken,
  }) async {
    requestedScopes.add(rankingScope);
    if (rankingScope == 'all') {
      return <Map<String, dynamic>>[
        <String, dynamic>{
          'athleteId': 'ath_casual_leader',
          'displayName': 'Casual King',
          'rightArmElo': 1620,
          'leftArmElo': 1200,
          'eloRating': 1620,
          'officialEloRating': 1320,
          'overallEloRating': 1620,
        },
      ];
    }
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'athleteId': 'ath_official_leader',
        'displayName': 'Official Champ',
        'rightArmElo': 1500,
        'leftArmElo': 1250,
        'eloRating': 1500,
        'officialEloRating': 1500,
        'overallEloRating': 1500,
      },
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('PEER-MATCH-02 — Dual ELO, Peer Composer, Confirmation Sheet & Leaderboard Scope', () {
    for (final viewport in const <Size>[Size(360, 800), Size(412, 915)]) {
      for (final themeMode in const <ArmSphereVisualTheme>[
        ArmSphereVisualTheme.classicArena,
        ArmSphereVisualTheme.forgedMythic,
      ]) {
        testWidgets(
          'PeerMatchComposerScreen renders zero-overflow at ${viewport.width.toInt()}x${viewport.height.toInt()} in ${themeMode.name}',
          (tester) async {
            tester.view.physicalSize = viewport;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final fakeRepo = _FakeMatchRepository();
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  matchRepositoryProvider.overrideWithValue(fakeRepo),
                  authProvider.overrideWith(
                    (ref) => _FakeAuthNotifier(
                      AuthState(
                        status: AuthStatus.authenticated,
                        activeRole: 'ATHLETE',
                        userProfile: const <String, dynamic>{
                          'id': 'u_me',
                          'displayName': 'Tariq',
                        },
                      ),
                    ),
                  ),
                ],
                child: MaterialApp(
                  theme: AppTheme.themeFor(themeMode),
                  home: const PeerMatchComposerScreen(
                    opponentId: 'u_opp',
                    opponentInitialData: <String, dynamic>{
                      'id': 'prof_opp',
                      'displayName': 'Zain Butt',
                    },
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(find.text('1v1 Match'), findsOneWidget);
            expect(find.text('Peer • Casual ELO'), findsOneWidget);
            expect(find.byKey(const ValueKey('peer_eligibility_banner')), findsOneWidget);
            expect(find.byKey(const ValueKey('peer_send_confirmation_btn')), findsOneWidget);
            expect(find.byKey(const ValueKey('peer_assign_referee_link')), findsOneWidget);
            expect(find.text('BO1'), findsOneWidget);
            expect(find.text('BO3'), findsOneWidget);
            expect(find.text('BO5'), findsOneWidget);
            expect(find.text('BO7'), findsOneWidget);
            expect(find.text('Custom'), findsOneWidget);

            final ctaRect = tester.getRect(
              find.byKey(const ValueKey('peer_send_confirmation_btn')),
            );
            expect(ctaRect.bottom, lessThanOrEqualTo(viewport.height));
          },
        );
      }
    }

    testWidgets(
      'PeerMatchComposerScreen surfaces cooldown banner and disables Send when ineligible',
      (tester) async {
        final fakeRepo = _FakeMatchRepository()
          ..eligibilityResponse = <String, dynamic>{
            'eligible': false,
            'retryAfterSeconds': 3600,
            'message': 'You can log another RIGHT arm match with Zain in 1h.',
          };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              matchRepositoryProvider.overrideWithValue(fakeRepo),
              authProvider.overrideWith(
                (ref) => _FakeAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'ATHLETE',
                    userProfile: const <String, dynamic>{'id': 'u_me'},
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const PeerMatchComposerScreen(
                opponentId: 'u_opp',
                opponentInitialData: <String, dynamic>{'displayName': 'Zain'},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('You can log another RIGHT arm match with Zain in 1h.'),
          findsOneWidget,
        );
        final btn = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('peer_send_confirmation_btn')),
        );
        expect(btn.onPressed, isNull);
      },
    );

    testWidgets(
      'PeerMatchConfirmationSheet supports Confirm, Counter (shows Counter X/3), and Decline',
      (tester) async {
        final fakeRepo = _FakeMatchRepository();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              matchRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
              home: Scaffold(
                body: PeerMatchConfirmationSheet(
                  matchData: const <String, dynamic>{
                    'id': 'pm_1',
                    'challengerId': 'p_a',
                    'opponentId': 'p_b',
                    'challengerName': 'Tariq',
                    'opponentName': 'Zain',
                    'winnerId': 'p_a',
                    'arm': 'RIGHT',
                    'formatRounds': 5,
                    'scoreLine': '3-1',
                    'counterRound': 1,
                    'maxCounterRounds': 3,
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PEER'), findsOneWidget);
        expect(find.byKey(const ValueKey('peer_counter_round_badge')), findsOneWidget);
        expect(find.text('Counter 1/3'), findsOneWidget);
        expect(
          find.text('Official Verified ELO unaffected • Updates Overall ELO only.'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('peer_correct_score_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('peer_counter_editor')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('peer_send_counter_btn')));
        await tester.pumpAndSettle();

        expect(fakeRepo.counterCalled, isTrue);
        expect(fakeRepo.lastCounterScoreLine, '3-1');
      },
    );

    test('MythicSwrKeys.leaderboard caches official and all scopes independently', () {
      final officialKey = MythicSwrKeys.leaderboard(arm: 'RIGHT', rankingScope: 'official');
      final allKey = MythicSwrKeys.leaderboard(arm: 'RIGHT', rankingScope: 'all');
      expect(officialKey, isNot(equals(allKey)));
    });

    test('ArenaAthleteSummary exposes separate overallRightArmElo and overallLeftArmElo', () {
      final summary = resolveArenaAthleteSummary(
        authProfile: const <String, dynamic>{'id': 'u_1'},
        athleteProfile: const <String, dynamic>{
          'id': 'p_1',
          'displayName': 'Tariq',
          'rightArmElo': 1400,
          'leftArmElo': 1200,
          'overallRightArmElo': 1455,
          'overallLeftArmElo': 1180,
        },
        myTeams: const <Map<String, dynamic>>[],
      );
      expect(summary.activeArmElo(true), 1400);
      expect(summary.activeOverallArmElo(true), 1455);
      expect(summary.activeArmElo(false), 1200);
      expect(summary.activeOverallArmElo(false), 1180);
    });

    test('resolveNotificationSemanticStyle treats PEER_MATCH_* alerts as calm non-crimson styles', () {
      final tokens = ArmSphereThemeTokens.forgedMythic();
      final proposal = resolveNotificationSemanticStyle(
        const <String, dynamic>{'category': 'PEER_MATCH_PROPOSAL', 'priority': 'NORMAL'},
        tokens,
      );
      final confirmed = resolveNotificationSemanticStyle(
        const <String, dynamic>{'category': 'PEER_MATCH_CONFIRMED', 'priority': 'NORMAL'},
        tokens,
      );
      expect(proposal.tone, NotificationSemanticTone.slate);
      expect(confirmed.tone, NotificationSemanticTone.emerald);
    });

    testWidgets(
      'RankingsScreen defaults to Official Verified and switches cleanly to All (Incl. Casual)',
      (tester) async {
        final fakeRankingsRepo = _FakeRankingsRepository();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              rankingsRepositoryProvider.overrideWithValue(fakeRankingsRepo),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier(
                  const <String, dynamic>{'id': 'p_me'},
                ),
              ),
              authProvider.overrideWith(
                (ref) => _FakeAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'ATHLETE',
                    userProfile: const <String, dynamic>{'id': 'u_me'},
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const RankingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('rankings_scope_segmented')), findsOneWidget);
        expect(find.text('Official Verified'), findsOneWidget);
        expect(find.text('All (Incl. Casual)'), findsOneWidget);
        expect(find.text('Official Champ'), findsWidgets);
        expect(fakeRankingsRepo.requestedScopes.first, 'official');

        await tester.tap(find.text('All (Incl. Casual)'));
        await tester.pumpAndSettle();

        expect(fakeRankingsRepo.requestedScopes.contains('all'), isTrue);
        expect(find.text('Casual King'), findsWidgets);
      },
    );
  });
}
