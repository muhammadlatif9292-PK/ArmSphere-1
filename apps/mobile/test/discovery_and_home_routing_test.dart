import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/referee/screens/referee_screens.dart';
import 'package:mobile/features/governance/screens/governance_screens.dart';
import 'package:mobile/features/tournament/screens/tournament_operator_dashboard_screen.dart';
import 'package:mobile/features/home/screens/discover_screen.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/live_matches_provider.dart';
import 'package:mobile/core/providers/messaging_provider.dart';
import 'package:mobile/core/providers/notification_provider.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/rankings_provider.dart';
import 'package:mobile/core/providers/dispute_provider.dart';
import 'package:mobile/core/providers/referee_provider.dart';
import 'package:mobile/core/providers/discover_provider.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/providers/venue_provider.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';

class TestAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  TestAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  final Map<String, dynamic> _profile;
  FakeAthleteProfileNotifier(this._profile);

  @override
  Future<Map<String, dynamic>> build() async => _profile;
}

class FakeLiveMatchesNotifier extends LiveMatchesNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

class FakeDisputeNotifier extends DisputeNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

class FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> _items;
  FakeTournamentNotifier([this._items = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;
}

class FakeRankingsNotifier extends RankingsNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

class FakeDiscoverFeedNotifier extends DiscoverFeedNotifier {
  final Map<String, dynamic> _feed;
  FakeDiscoverFeedNotifier(this._feed);

  @override
  Future<DiscoverFeed> build() async => DiscoverFeed.fromMap(_feed);
}

class FakeVenueListNotifier extends VenueListNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

class FakeConversationsNotifier extends ConversationsNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

class FakeNotificationNotifier extends NotificationNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

class FakeMyTeamsNotifier extends MyTeamsNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

/// The athlete dashboard also watches inbox, notifications, teams, event
/// registrations and verification status. Without these overrides the real
/// providers issue live Dio requests whose timers outlive the disposed widget
/// tree and trip the flutter_test pending-timer invariant.
final List<Override> dashboardNetworkOverrides = [
  myRegistrationsProvider
      .overrideWith((ref) async => <Map<String, dynamic>>[]),
  myTeamsProvider.overrideWith(() => FakeMyTeamsNotifier()),
  conversationsProvider.overrideWith(() => FakeConversationsNotifier()),
  notificationProvider.overrideWith(() => FakeNotificationNotifier()),
  verificationStatusProvider.overrideWith(
    (ref) async => VerificationStatusSummary.unverified(),
  ),
];

void main() {
  group('RoleAwareHomeScreen Personalized Dashboard Routing Tests', () {
    testWidgets('Renders AthleteDashboardScreen for ATHLETE role', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...dashboardNetworkOverrides,
            authProvider.overrideWith((ref) => TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {'id': 'profile_1', 'displayName': 'Ali Khan', 'role': 'ATHLETE'},
                  ),
                )),
            athleteProfileProvider.overrideWith(() => FakeAthleteProfileNotifier({
                  'id': 'profile_1',
                  'rightArmElo': 1500,
                  'leftArmElo': 1480,
                  'weightClass': '78kg',
                })),
            liveMatchesProvider.overrideWith(() => FakeLiveMatchesNotifier()),
            tournamentProvider.overrideWith(() => FakeTournamentNotifier()),
            rankingsProvider.overrideWith(() => FakeRankingsNotifier()),
            trainingLogProvider('profile_1').overrideWith((ref) async => <Map<String, dynamic>>[]),
            trainingLogPRsProvider('profile_1').overrideWith((ref) async => <Map<String, dynamic>>[]),
            trainingLogPRsProvider('user_1').overrideWith((ref) async => <Map<String, dynamic>>[]),
          ],
          child: const MaterialApp(
            home: Scaffold(body: RoleAwareHomeScreen()),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(AthleteDashboardScreen), findsOneWidget);
      expect(find.byType(RefereeDashboardScreen), findsNothing);
      expect(find.byType(TournamentOperatorDashboardScreen), findsNothing);
      expect(find.byType(GovernanceDashboardScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('Renders RefereeDashboardScreen for REFEREE role', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {'id': 'user_2', 'displayName': 'Referee Ahmed', 'role': 'REFEREE'},
                  ),
                )),
            refereeCertificationsProvider.overrideWith((ref) async => <Map<String, dynamic>>[]),
            refereeClubWarAssignmentsProvider.overrideWith(
              (ref) async => const <String, dynamic>{'invited': <dynamic>[], 'accepted': <dynamic>[]},
            ),
            tournamentProvider.overrideWith(() => FakeTournamentNotifier()),
          ],
          child: const MaterialApp(
            home: Scaffold(body: RoleAwareHomeScreen()),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(RefereeDashboardScreen), findsOneWidget);
      expect(find.byType(AthleteDashboardScreen), findsNothing);
      expect(find.byType(TournamentOperatorDashboardScreen), findsNothing);
      expect(find.byType(GovernanceDashboardScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('Decouples TOURNAMENT_OPERATOR and routes consumer home to AthleteDashboardScreen', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...dashboardNetworkOverrides,
            authProvider.overrideWith((ref) => TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {'id': 'user_3', 'displayName': 'Director Usman', 'role': 'TOURNAMENT_OPERATOR'},
                  ),
                )),
            athleteProfileProvider.overrideWith(() => FakeAthleteProfileNotifier({
                  'id': 'user_3',
                  'rightArmElo': 1200,
                  'leftArmElo': 1200,
                })),
            liveMatchesProvider.overrideWith(() => FakeLiveMatchesNotifier()),
            tournamentProvider.overrideWith(() => FakeTournamentNotifier()),
            rankingsProvider.overrideWith(() => FakeRankingsNotifier()),
            trainingLogProvider('user_3').overrideWith((ref) async => <Map<String, dynamic>>[]),
            trainingLogPRsProvider('user_3').overrideWith((ref) async => <Map<String, dynamic>>[]),
            disputeProvider.overrideWith(() => FakeDisputeNotifier()),
          ],
          child: const MaterialApp(
            home: Scaffold(body: RoleAwareHomeScreen()),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(AthleteDashboardScreen), findsOneWidget);
      expect(find.byType(TournamentOperatorDashboardScreen), findsNothing);
      expect(find.byType(RefereeDashboardScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('Decouples ORGANIZATION_LEADER and routes consumer home to AthleteDashboardScreen', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...dashboardNetworkOverrides,
            authProvider.overrideWith((ref) => TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'ORGANIZATION_LEADER',
                    verifiedRoles: const ['ATHLETE'],
                    userProfile: {'id': 'user_4', 'displayName': 'Leader B', 'role': 'ORGANIZATION_LEADER'},
                  ),
                )),
            athleteProfileProvider.overrideWith(() => FakeAthleteProfileNotifier({
                  'id': 'user_4',
                  'rightArmElo': 1200,
                  'leftArmElo': 1200,
                })),
            liveMatchesProvider.overrideWith(() => FakeLiveMatchesNotifier()),
            tournamentProvider.overrideWith(() => FakeTournamentNotifier()),
            rankingsProvider.overrideWith(() => FakeRankingsNotifier()),
            trainingLogProvider('user_4').overrideWith((ref) async => <Map<String, dynamic>>[]),
            trainingLogPRsProvider('user_4').overrideWith((ref) async => <Map<String, dynamic>>[]),
            disputeProvider.overrideWith(() => FakeDisputeNotifier()),
          ],
          child: const MaterialApp(
            home: Scaffold(body: RoleAwareHomeScreen()),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(AthleteDashboardScreen), findsOneWidget);
      expect(find.byType(TournamentOperatorDashboardScreen), findsNothing);
      expect(find.byType(RefereeDashboardScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('Renders AthleteDashboardScreen by default when role is absent', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...dashboardNetworkOverrides,
            authProvider.overrideWith((ref) => TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {'id': 'profile_4', 'displayName': 'Guest User'},
                  ),
                )),
            athleteProfileProvider.overrideWith(() => FakeAthleteProfileNotifier({
                  'id': 'profile_4',
                  'rightArmElo': 1200,
                  'leftArmElo': 1200,
                })),
            liveMatchesProvider.overrideWith(() => FakeLiveMatchesNotifier()),
            tournamentProvider.overrideWith(() => FakeTournamentNotifier()),
            rankingsProvider.overrideWith(() => FakeRankingsNotifier()),
            trainingLogProvider('profile_4').overrideWith((ref) async => <Map<String, dynamic>>[]),
            trainingLogPRsProvider('profile_4').overrideWith((ref) async => <Map<String, dynamic>>[]),
            trainingLogPRsProvider('user_4').overrideWith((ref) async => <Map<String, dynamic>>[]),
          ],
          child: const MaterialApp(
            home: Scaffold(body: RoleAwareHomeScreen()),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(AthleteDashboardScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });

  group('Discover Screen Architecture Verification', () {
    test('DiscoverScreen is a valid ConsumerStatefulWidget', () {
      const screen = DiscoverScreen();
      expect(screen, isA<ConsumerStatefulWidget>());
    });

    testWidgets('Renders 2x2 Federation Hub portals, framed sections, and compact empty states', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            discoverFeedProvider.overrideWith(() => FakeDiscoverFeedNotifier({
                  'liveMatches': <Map<String, dynamic>>[],
                  'announcements': <Map<String, dynamic>>[],
                  'upcomingTournaments': <Map<String, dynamic>>[],
                  'topAthletes': [
                    {
                      'id': 'ath_1',
                      'rank': 1,
                      'displayName': 'Muhammad Latif',
                      'division': 'SENIOR',
                      'eloRating': 1000,
                    },
                  ],
                  'recentCompletedMatches': <Map<String, dynamic>>[],
                })),
            tournamentProvider.overrideWith(() => FakeTournamentNotifier()),
            venueListProvider.overrideWith(() => FakeVenueListNotifier()),
          ],
          child: const MaterialApp(
            home: DiscoverScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify all 4 Federation Directory portals render simultaneously in the 2x2 bento grid
      expect(find.text('Federation Directory'), findsOneWidget);
      expect(find.text('Training Venues'), findsWidgets);
      expect(find.text('Pickup Meetups'), findsOneWidget);
      expect(find.text('Federations'), findsOneWidget);
      expect(find.text('ELO Rankings'), findsOneWidget);

      // Verify active Top Rankings Leaderboard section is prioritized above empty sections
      expect(find.text('Top Rankings'), findsOneWidget);
      expect(find.text('Muhammad Latif'), findsOneWidget);
      expect(find.text('1000 ELO'), findsOneWidget);

      // Curated sections render on the All tab only when populated, so with
      // empty tournament data the framed empty state lives on the dedicated
      // Tournaments category tab.
      await tester
          .tap(find.byKey(const ValueKey<String>('discover_category_tournaments')));
      await tester.pumpAndSettle();

      // Verify framed empty state banner renders cleanly on the Tournaments tab
      expect(find.text('Tournaments'), findsOneWidget);
      expect(find.text('No upcoming tournaments'), findsOneWidget);
    });
  });
}

