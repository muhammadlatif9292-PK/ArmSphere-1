import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_theme.dart';
import '../../features/auth/screens/splash_screen.dart';
import '../../features/auth/screens/welcome_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/register_screen.dart';
import '../../features/auth/screens/forgot_password_screen.dart';
import '../../features/auth/screens/reset_password_screen.dart';
import '../../features/auth/screens/mfa_setup_screen.dart';
import '../../features/auth/screens/mfa_verification_screen.dart';
import '../../features/auth/screens/recovery_codes_screen.dart';
import '../../features/athlete/screens/onboarding_screen.dart';
import '../../features/athlete/screens/athlete_screens.dart';
import '../../features/athlete/screens/public_profile_screen.dart';
import '../../features/athlete/screens/training_log_screen.dart';
import '../../features/athlete/screens/followers_list_screen.dart';
import '../../features/athlete/screens/rankings_screen.dart';
import '../../features/home/screens/discover_screen.dart';
import '../../features/referee/screens/referee_screens.dart';
import '../../features/tournament/screens/tournament_screens.dart';
import '../../features/tournament/screens/tournament_operations_screen.dart';
import '../../features/tournament/screens/tournament_operator_dashboard_screen.dart';
import '../../features/tournament/screens/tournament_weigh_in_screen.dart';
import '../../features/tournament/screens/event_registration_screen.dart';
import '../../features/governance/screens/governance_screens.dart';
import '../../features/governance/screens/submit_complaint_screen.dart';
import '../../features/notifications/screens/notification_screens.dart';
import '../../features/session/screens/session_screens.dart';
import '../../features/championship/screens/championship_screens.dart';
import '../../features/championship/screens/tournament_awards_ceremony_screen.dart';
import '../../features/match/screens/head_to_head_screen.dart';
import '../../features/match/screens/match_detail_screen.dart';
import '../../features/messaging/screens/messaging_screens.dart';
import '../../features/messaging/screens/announcement_screens.dart';
import '../../features/settings/screens/settings_screens.dart';
import '../../features/settings/screens/payment_methods_screen.dart';
import '../../features/settings/screens/settings_hub_screens.dart';
import '../../features/settings/screens/account_roles_screen.dart';
import '../../features/settings/screens/apply_role_screen.dart';
import '../../features/team/screens/team_screens.dart';
import '../../features/team/screens/team_challenge_screens.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/search/screens/search_screen.dart';
import '../../features/community/screens/community_feed_screen.dart';
import '../../features/community/screens/post_comments_screen.dart';
import '../../features/community/screens/create_post_screen.dart';
import '../../features/venue/screens/venue_directory_screen.dart';
import '../../features/venue/screens/venue_detail_screen.dart';
import '../../features/venue/screens/submit_venue_screen.dart';
import '../../features/nomination/screens/my_nominations_screen.dart';
import '../../features/nomination/screens/nominate_talent_screen.dart';
import '../../features/informal_event/screens/informal_event_directory_screen.dart';
import '../../features/informal_event/screens/informal_event_detail_screen.dart';
import '../../features/informal_event/screens/create_informal_event_screen.dart';
import '../../features/support/screens/support_screens.dart';
import '../../features/admin/screens/admin_command_screen.dart';
import '../../features/admin/screens/admin_roster_screen.dart';
import '../../features/admin/screens/admin_arena_ops_screen.dart';
import '../../features/admin/screens/admin_governance_screen.dart';
import '../../features/admin/screens/admin_dossier_screen.dart';
import '../../features/organization/screens/organization_profile_screen.dart';
import '../../features/organization/screens/create_organization_screen.dart';
import '../../features/organization/screens/organization_portal_entry_screen.dart';
import '../../features/organization/screens/organization_onboarding_screen.dart';
import '../../features/organization/screens/organization_deck_screen.dart';
import '../../features/organization/screens/organization_certifications_screen.dart';
import '../../features/tournament/screens/my_competitions_screen.dart';
import '../../features/radar/screens/radar_screen.dart';
import '../../features/verification/screens/phone_verification_screen.dart';
import '../../features/verification/screens/identity_verification_screen.dart';
import '../../features/dev_motion_lab/motion_lab_models.dart';
import '../../features/dev_motion_lab/motion_lab_screen.dart';
import '../../features/training/screens/techniques_coming_soon_screen.dart';
import '../providers/organization_session_provider.dart';
import '../security/admin_permissions.dart';
import '../widgets/main_shell_screen.dart';
import 'page_transitions.dart';

/// Roles that route to the referee / official dashboard.
bool _isRefereeLandingRole(String? role) {
  const refereeRoles = {'REFEREE'};
  return role != null && refereeRoles.contains(role);
}

/// Roles that have permission to access Referee routes.
bool _canAccessReferee(String? role) {
  const accessRoles = {
    'REFEREE',
    'PROVINCIAL_DIRECTOR',
    'NATIONAL_DIRECTOR',
    'SYSTEM_ADMIN',
  };
  return role != null && accessRoles.contains(role);
}

/// Roles that have permission to access Governance routes.
bool _canAccessGovernance(String? role) {
  const accessRoles = {
    'TOURNAMENT_OPERATOR',
    'ORGANIZATION',
    'COMPLIANCE_OFFICER',
    'SUPPORT_AGENT',
    'ORGANIZATION_LEADER',
    'PROVINCIAL_DIRECTOR',
    'NATIONAL_DIRECTOR',
    'SYSTEM_ADMIN',
  };
  return role != null && accessRoles.contains(role);
}

String _resolveEffectiveUserRole(AuthState authState) {
  final profileRole = authState.userProfile?['role']?.toString();
  final rawRole = authState.activeRole?.toUpperCase() ??
      (authState.verifiedRoles.length == 1
          ? authState.verifiedRoles.first.toUpperCase()
          : (profileRole?.toUpperCase() ?? 'ATHLETE'));
  return AdminPermissions.sanitizePersonalRole(rawRole);
}

/// Role-aware personalized home dispatcher widget (Tab 0: `/home`).
/// Renders the appropriate role-specific dashboard inside the persistent main shell.
/// Strictly dispatches between Admin, Referee, and Athlete personal workspaces.
class RoleAwareHomeScreen extends ConsumerWidget {
  const RoleAwareHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userRole = _resolveEffectiveUserRole(ref.watch(authProvider));

    if (AdminPermissions.isAdminWorkspaceRole(userRole)) {
      return const AdminCommandScreen();
    }
    if (_isRefereeLandingRole(userRole)) {
      return const RefereeDashboardScreen();
    }
    return const AthleteDashboardScreen();
  }
}

/// Role-aware Tab 1 (`/discover`): `AdminRosterScreen` in Admin Mode, `DiscoverScreen` in Athlete Mode.
class RoleAwareDiscoverScreen extends ConsumerWidget {
  const RoleAwareDiscoverScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userRole = _resolveEffectiveUserRole(ref.watch(authProvider));
    if (AdminPermissions.isAdminWorkspaceRole(userRole)) {
      return const AdminRosterScreen();
    }
    return const DiscoverScreen();
  }
}

/// Role-aware Tab 2 (`/tournaments`): `AdminArenaOpsScreen` in Admin Mode, `TournamentsListScreen` in Athlete Mode.
class RoleAwareTournamentsScreen extends ConsumerWidget {
  const RoleAwareTournamentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userRole = _resolveEffectiveUserRole(ref.watch(authProvider));
    if (AdminPermissions.isAdminWorkspaceRole(userRole)) {
      return const AdminArenaOpsScreen();
    }
    return const TournamentsListScreen();
  }
}

/// Role-aware Tab 3 (`/techniques`): `AdminGovernanceScreen` in Admin Mode, `TechniquesComingSoonScreen` in Athlete Mode.
class RoleAwareTechniquesScreen extends ConsumerWidget {
  const RoleAwareTechniquesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userRole = _resolveEffectiveUserRole(ref.watch(authProvider));
    if (AdminPermissions.isAdminWorkspaceRole(userRole)) {
      return const AdminGovernanceScreen();
    }
    return const TechniquesComingSoonScreen();
  }
}

/// Legacy alias kept so any external references to Tab 3 resolve cleanly.
class RoleAwareCommunityScreen extends ConsumerWidget {
  const RoleAwareCommunityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userRole = _resolveEffectiveUserRole(ref.watch(authProvider));
    if (AdminPermissions.isAdminWorkspaceRole(userRole)) {
      return const AdminGovernanceScreen();
    }
    return const CommunityFeedScreen();
  }
}

/// Role-aware Tab 4 (`/athlete/profile`): `AdminDossierScreen` in Admin Mode, `AthleteProfileScreen` in Athlete Mode.
class RoleAwareProfileScreen extends ConsumerWidget {
  const RoleAwareProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userRole = _resolveEffectiveUserRole(ref.watch(authProvider));
    if (AdminPermissions.isAdminWorkspaceRole(userRole)) {
      return const AdminDossierScreen();
    }
    return const AthleteProfileScreen();
  }
}

/// Navigator keys for the 5 persistent bottom-navigation shell branches.
/// Used to deterministically pop any pushed sub-routes across all branches
/// whenever the user switches active roles/personas.
final List<GlobalKey<NavigatorState>> shellBranchNavigatorKeys =
    List<GlobalKey<NavigatorState>>.generate(
  5,
  (index) => GlobalKey<NavigatorState>(debugLabel: 'shellBranch_$index'),
);

/// Pops all 5 shell branch navigators back to their root route (`isFirst`).
void resetAllShellBranchStacks() {
  for (final key in shellBranchNavigatorKeys) {
    try {
      key.currentState?.popUntil((route) => route.isFirst);
    } catch (_) {}
  }
}

/// Cold-start journey enforced by [redirect]:
///   splash → welcome → register/login → role intent → athlete onboarding → home
///
/// Auth-state changes are delivered through [GoRouter.refreshListenable] so a
/// sign-in/out never rebuilds the route table itself.
final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = ValueNotifier<int>(0);
  ref.listen<AuthState>(authProvider, (previous, next) {
    refreshNotifier.value++;
  });
  ref.onDispose(refreshNotifier.dispose);

  final router = GoRouter(
    initialLocation: '/',
    refreshListenable: refreshNotifier,
    observers: [appRouteObserver],
    errorBuilder: (context, state) {
      final tokens = ArmSphereThemeTokens.of(context);
      return Scaffold(
        backgroundColor: tokens.canvas,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.sports_mma_rounded,
                  size: 40,
                  color: tokens.primaryAccent,
                ),
                const SizedBox(height: 12),
                Text(
                  'Returning to Arena...',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPure,
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => GoRouter.of(context).go('/home'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.primaryAccent,
                    side: BorderSide(color: tokens.primaryAccent),
                  ),
                  child: const Text('Go to Arena'),
                ),
              ],
            ),
          ),
        ),
      );
    },
    redirect: (context, state) {
      final authState = ref.read(authProvider);
      final status = authState.status;
      final location = state.uri.toString();
      final path = state.uri.path;

      // Hold everyone on the splash until session restore resolves.
      if (status == AuthStatus.unknown) {
        return path == '/' ? null : '/';
      }

      const publicRoutes = <String>{
        '/welcome',
        '/login',
        '/register',
        '/forgot-password',
        '/reset-password',
        '/organization/portal',
        '/organization/onboarding',
        '/organization/deck',
        '/organization/certifications',
      };

      final orgSession = ref.read(organizationSessionProvider);
      final isOrgAuthenticated = orgSession.isAuthenticated;

      switch (status) {
        case AuthStatus.unauthenticated:
          if (publicRoutes.contains(path) || path.startsWith('/organization/')) {
            return null;
          }
          if (isOrgAuthenticated &&
              (path.startsWith('/tournament') || path.startsWith('/weigh-in'))) {
            return null;
          }
          return '/welcome';

        case AuthStatus.mfaRequired:
          return path.startsWith('/mfa/verify') ? null : '/mfa/verify';

        case AuthStatus.onboardingRequired:
          return path == '/onboarding' ? null : '/onboarding';

        case AuthStatus.authenticated:
          const entryRoutes = <String>{
            '/',
            '/welcome',
            '/login',
            '/register',
            '/forgot-password',
            '/reset-password',
            '/role-intent',
            '/onboarding',
          };
          final atEntry =
              path == '/' || entryRoutes.contains(path) || path.startsWith('/mfa/verify');
          
          if (atEntry) {
            // Check active client persona first; if only 1 role exists use that, otherwise default to ATHLETE
            final rawActiveRole = authState.activeRole?.toUpperCase() ??
                (authState.verifiedRoles.length == 1
                    ? authState.verifiedRoles.first.toUpperCase()
                    : 'ATHLETE');
            final activeRole = AdminPermissions.sanitizePersonalRole(rawActiveRole);

            if (_isRefereeLandingRole(activeRole)) {
              return '/referee/dashboard';
            }
            // All Athlete and Admin roles land inside MainShellScreen at '/home'
            // so the 5-tab bottom navigation dock (Athlete or Admin Mode) is always active.
            return '/home';
          }
          
          // Enforce server-side role-based boundary protection for non-entry routes:
          final activeRole = authState.activeRole != null
              ? AdminPermissions.sanitizePersonalRole(authState.activeRole)
              : null;
          final profileRole = authState.userProfile?['role'] != null
              ? AdminPermissions.sanitizePersonalRole(authState.userProfile?['role']?.toString())
              : null;
          final effectiveRole = activeRole ?? profileRole ?? 'ATHLETE';
          final allUserRoles = <String>{
            ...authState.verifiedRoles.map((r) => r.toUpperCase()),
            effectiveRole,
          };

          final hasRefereeAccess = allUserRoles.any((r) => _canAccessReferee(r));
          final hasGovernanceAccess = allUserRoles.any((r) => _canAccessGovernance(r));

          if (_isRefereeLandingRole(effectiveRole) &&
              (path == '/home' || path == '/athlete/dashboard')) {
            return '/referee/dashboard';
          }
          if (location.startsWith('/referee') && !hasRefereeAccess) {
            return '/home';
          }
          if (location.startsWith('/governance') && !hasGovernanceAccess) {
            return '/home';
          }
          if (path == '/dev/motion-lab' && !MotionLabAccess.canAccess()) {
            return '/home';
          }

          // Invariant 3: Route-Level Redirect Guards for Tournament Operations & Weigh-In
          // If the user's ACTIVE role is ATHLETE, they are strictly blocked from entering
          // /operations or /weigh-in routes, even if they hold another role in verifiedRoles.
          final isOperationsRoute = location.endsWith('/operations') ||
              location.contains('/operations?');
          final isWeighInRoute = location.endsWith('/weigh-in') ||
              location.contains('/weigh-in?');
          if (!isOrgAuthenticated &&
              (isOperationsRoute || isWeighInRoute) &&
              (effectiveRole == 'ATHLETE' ||
                  (!AdminPermissions.isOperatorRole(effectiveRole) &&
                      !(isWeighInRoute && effectiveRole == 'REFEREE')))) {
            final match = RegExp(r'^/tournaments?/([^/]+)/(?:operations|weigh-in)').firstMatch(location);
            if (match != null) {
              return '/tournament/${match.group(1)}';
            }
            return '/tournaments';
          }

          return null; // Already at an authorized non-entry route — allow navigation

        case AuthStatus.unknown:
          return location == '/' ? null : '/';
      }
    },
    routes: [
      GoRoute(
        path: '/',
        name: 'splash',
        pageBuilder: (context, state) => SplashCrossfadePage(
          key: state.pageKey,
          child: const SplashScreen(),
        ),
      ),
      GoRoute(
        path: '/welcome',
        name: 'welcome',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const WelcomeScreen(),
        ),
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        pageBuilder: (context, state) {
          final queryEmail = state.uri.queryParameters['email'];
          final extraEmail = state.extra is Map
              ? (state.extra as Map)['email']?.toString()
              : null;
          return AppTransitionPage(
            key: state.pageKey,
            child: LoginScreen(
              initialEmail: queryEmail ?? extraEmail,
            ),
          );
        },
      ),
      GoRoute(
        path: '/register',
        name: 'register',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const RegisterScreen(),
        ),
      ),
      GoRoute(
        path: '/forgot-password',
        name: 'forgot_password',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const ForgotPasswordScreen(),
        ),
      ),
      GoRoute(
        path: '/reset-password',
        name: 'reset_password',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const ResetPasswordScreen(),
        ),
      ),
      GoRoute(
        path: '/mfa/setup',
        name: 'mfa_setup',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const MfaSetupScreen(),
        ),
      ),
      GoRoute(
        path: '/mfa/verify',
        name: 'mfa_verify',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, String>?;
          return AppTransitionPage(
            key: state.pageKey,
            child: MfaVerificationScreen(
              email: extra?['email'],
              password: extra?['password'],
            ),
          );
        },
      ),
      GoRoute(
        path: '/recovery-codes',
        name: 'recovery_codes',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const RecoveryCodesScreen(),
        ),
      ),
      GoRoute(
        path: '/role-intent',
        name: 'role_intent',
        redirect: (_, __) => '/onboarding',
      ),
      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const OnboardingScreen(),
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          final userRole = _resolveEffectiveUserRole(ref.read(authProvider));
          return MainShellScreen(
            navigationShell: navigationShell,
            activeRole: userRole,
            isAdminModeOverride:
                AdminPermissions.isAdminWorkspaceRole(userRole),
          );
        },
        branches: [
          StatefulShellBranch(
            navigatorKey: shellBranchNavigatorKeys[0],
            routes: [
              GoRoute(
                path: '/home',
                name: 'home',
                builder: (context, state) => const RoleAwareHomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: shellBranchNavigatorKeys[1],
            routes: [
              GoRoute(
                path: '/discover',
                name: 'discover',
                builder: (context, state) => const RoleAwareDiscoverScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: shellBranchNavigatorKeys[2],
            routes: [
              GoRoute(
                path: '/tournaments',
                name: 'tournaments_tab',
                builder: (context, state) => const RoleAwareTournamentsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: shellBranchNavigatorKeys[3],
            routes: [
              GoRoute(
                path: '/techniques',
                name: 'techniques',
                builder: (context, state) => const RoleAwareTechniquesScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: shellBranchNavigatorKeys[4],
            routes: [
              GoRoute(
                path: '/athlete/profile',
                name: 'athlete_profile_tab',
                builder: (context, state) => const RoleAwareProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/community/feed',
        name: 'community_feed',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const CommunityFeedScreen(),
        ),
      ),
      GoRoute(
        path: '/community',
        name: 'community',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const CommunityFeedScreen(),
        ),
      ),
      GoRoute(
        path: '/athlete/dashboard',
        name: 'athlete_dashboard',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const AthleteDashboardScreen(),
        ),
      ),
      GoRoute(
        path: '/referee/dashboard',
        name: 'referee_dashboard',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const RefereeDashboardScreen(),
        ),
      ),
      GoRoute(
        path: '/governance',
        name: 'governance',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const GovernanceDashboardScreen(),
        ),
      ),
      GoRoute(
        path: '/rankings',
        name: 'rankings',
        pageBuilder: (context, state) => ShowcaseZoomPage(
          key: state.pageKey,
          child: const RankingsScreen(),
        ),
      ),
      GoRoute(
        path: '/tournament/dashboard',
        name: 'tournament_dashboard_tab',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const TournamentsListScreen(),
        ),
      ),
      GoRoute(
        path: '/tournament/operator',
        name: 'tournament_operator_screen',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const TournamentOperatorDashboardScreen(),
        ),
      ),
      GoRoute(
        path: '/search',
        name: 'search',
        pageBuilder: (context, state) => ArenaModalRisePage(
          key: state.pageKey,
          child: const GlobalSearchScreen(),
        ),
      ),
      GoRoute(
        path: '/athlete/achievements',
        name: 'athlete_achievements',
        pageBuilder: (context, state) {
          final athleteId = state.uri.queryParameters['athleteId'] ??
              (state.extra is String ? state.extra as String? : null);
          return AppTransitionPage(
            key: state.pageKey,
            child: AthleteAchievementsScreen(athleteId: athleteId),
          );
        },
      ),
      GoRoute(
        path: '/athlete/competitions',
        name: 'athlete_competitions_hub',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const MyCompetitionsScreen(),
        ),
      ),
      GoRoute(
        path: '/athlete/passport',
        redirect: (context, state) => '/athlete/competitions',
      ),
      GoRoute(
        path: '/athlete/passports',
        redirect: (context, state) => '/athlete/competitions',
      ),
      GoRoute(
        path: '/athlete/session/:sessionId',
        name: 'active_session_detail',
        pageBuilder: (context, state) {
          final sessionId = state.pathParameters['sessionId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: ActiveSessionControlScreen(sessionId: sessionId),
          );
        },
      ),
      GoRoute(
        path: '/athlete/:athleteId',
        name: 'public_athlete_profile',
        redirect: (context, state) {
          final id = state.pathParameters['athleteId'] ?? '';
          if (id == 'competitions' || id == 'passport' || id == 'passports') {
            return '/athlete/competitions';
          }
          if (id == 'achievements' || id == 'honors') {
            return '/athlete/achievements';
          }
          if (id == 'profile' || id == 'me' || id == 'self' || id == '_') {
            return '/athlete/profile';
          }
          if (id == 'dashboard') {
            return '/athlete/dashboard';
          }
          return null;
        },
        pageBuilder: (context, state) {
          final athleteId = state.pathParameters['athleteId'] ?? '';
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: PublicAthleteProfileScreen(athleteId: athleteId),
          );
        },
      ),
      GoRoute(
        path: '/athlete/public/:athleteId',
        redirect: (context, state) {
          final athleteId = state.pathParameters['athleteId'] ?? '';
          return '/athlete/$athleteId';
        },
      ),
      GoRoute(
        path: '/athletes/:athleteId',
        redirect: (context, state) {
          final athleteId = state.pathParameters['athleteId'] ?? '';
          return '/athlete/$athleteId';
        },
      ),
      GoRoute(
        path: '/athlete/:athleteId/followers',
        name: 'athlete_followers',
        pageBuilder: (context, state) {
          final athleteId = state.pathParameters['athleteId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: FollowersListScreen(athleteId: athleteId),
          );
        },
      ),
      GoRoute(
        path: '/athlete/:athleteId/training-log',
        name: 'athlete_training_log',
        pageBuilder: (context, state) {
          final athleteId = state.pathParameters['athleteId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: AthleteTrainingLogScreen(athleteId: athleteId),
          );
        },
      ),
      GoRoute(
        path: '/athlete/:athleteId/following',
        name: 'athlete_following',
        pageBuilder: (context, state) {
          final athleteId = state.pathParameters['athleteId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: FollowingListScreen(athleteId: athleteId),
          );
        },
      ),
      GoRoute(
        path: '/teams',
        name: 'teams_list',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const TeamsListScreen(),
        ),
      ),
      GoRoute(
        path: '/teams/create',
        name: 'create_team',
        pageBuilder: (context, state) => ArenaModalRisePage(
          key: state.pageKey,
          child: const CreateTeamScreen(),
        ),
      ),
      GoRoute(
        path: '/teams/:teamId/challenge/create',
        name: 'create_team_challenge_from_team',
        pageBuilder: (context, state) {
          final teamId = state.pathParameters['teamId'] ?? '';
          final extra = state.extra is Map
              ? Map<String, dynamic>.from(state.extra as Map)
              : null;
          final opponentTeamId = extra?['opponentTeamId']?.toString() ??
              state.uri.queryParameters['opponentTeamId'];
          final opponentTeam = extra?['opponentTeam'] is Map
              ? Map<String, dynamic>.from(extra!['opponentTeam'] as Map)
              : null;
          return AppTransitionPage(
            key: state.pageKey,
            child: CreateTeamChallengeScreen(
              challengerTeamId: teamId,
              initialOpponentTeamId: opponentTeamId,
              initialOpponentTeam: opponentTeam,
            ),
          );
        },
      ),
      GoRoute(
        path: '/teams/:teamId',
        name: 'team_detail',
        pageBuilder: (context, state) {
          final teamId = state.pathParameters['teamId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TeamDetailScreen(teamId: teamId),
          );
        },
      ),
      GoRoute(
        path: '/team/:teamId',
        redirect: (context, state) {
          final teamId = state.pathParameters['teamId'] ?? '';
          return '/teams/$teamId';
        },
      ),
      GoRoute(
        path: '/team-challenges/create',
        name: 'create_team_challenge',
        pageBuilder: (context, state) {
          final extra = state.extra is Map
              ? Map<String, dynamic>.from(state.extra as Map)
              : null;
          final challengerTeamId = extra?['challengerTeamId']?.toString() ??
              state.uri.queryParameters['challengerTeamId'] ??
              '';
          final opponentTeamId = extra?['opponentTeamId']?.toString() ??
              state.uri.queryParameters['opponentTeamId'];
          final opponentTeam = extra?['opponentTeam'] is Map
              ? Map<String, dynamic>.from(extra!['opponentTeam'] as Map)
              : null;
          return AppTransitionPage(
            key: state.pageKey,
            child: CreateTeamChallengeScreen(
              challengerTeamId: challengerTeamId,
              initialOpponentTeamId: opponentTeamId,
              initialOpponentTeam: opponentTeam,
            ),
          );
        },
      ),
      GoRoute(
        path: '/team-challenges/:challengeId',
        name: 'team_challenge_detail',
        pageBuilder: (context, state) {
          final challengeId = state.pathParameters['challengeId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TeamChallengeDetailScreen(challengeId: challengeId),
          );
        },
      ),
      GoRoute(
        path: '/tournament/:tournamentId',
        name: 'tournament_detail',
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: TournamentDetailScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournament/:tournamentId/register',
        name: 'tournament_registration',
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          final initialEvent = state.extra is Map
              ? Map<String, dynamic>.from(state.extra as Map)
              : null;
          return AppTransitionPage(
            key: state.pageKey,
            child: EventRegistrationScreen(
              tournamentId: tournamentId,
              initialEvent: initialEvent,
            ),
          );
        },
      ),
      GoRoute(
        path: '/tournament/:tournamentId/brackets',
        name: 'tournament_brackets',
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: TournamentBracketsScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournament/:tournamentId/bracket',
        name: 'tournament_bracket_singular',
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentBracketsScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournaments/:tournamentId/brackets',
        name: 'tournaments_brackets_canonical',
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentBracketsScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournaments/:tournamentId/bracket',
        name: 'tournaments_bracket_id_canonical',
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentBracketsScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournaments/bracket',
        name: 'tournaments_bracket_canary',
        pageBuilder: (context, state) {
          final tournamentId = state.uri.queryParameters['tournamentId'] ??
              ((state.extra is Map<String, dynamic>)
                  ? (state.extra as Map<String, dynamic>)['tournamentId']?.toString()
                  : null) ??
              '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentBracketsScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournament/:tournamentId/operations',
        name: 'tournament_operations',
        redirect: (context, state) {
          final auth = ref.read(authProvider);
          final role = _resolveEffectiveUserRole(auth);
          if (!AdminPermissions.isOperatorRole(role)) {
            final id = state.pathParameters['tournamentId'] ?? '';
            return id.isNotEmpty ? '/tournament/$id' : '/tournaments';
          }
          return null;
        },
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentOperationsScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournament/:tournamentId/weigh-in',
        name: 'tournament_weigh_in',
        redirect: (context, state) {
          final auth = ref.read(authProvider);
          final role = _resolveEffectiveUserRole(auth);
          if (!AdminPermissions.isOperatorRole(role) && role != 'REFEREE') {
            final id = state.pathParameters['tournamentId'] ?? '';
            return id.isNotEmpty ? '/tournament/$id' : '/tournaments';
          }
          return null;
        },
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          final regId = state.uri.queryParameters['registrationId'];
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentWeighInScreen(
              tournamentId: tournamentId,
              initialRegistrationId: regId,
            ),
          );
        },
      ),
      GoRoute(
        path: '/tournaments/:tournamentId/weigh-in',
        name: 'tournaments_weigh_in_canonical',
        redirect: (context, state) {
          final auth = ref.read(authProvider);
          final role = _resolveEffectiveUserRole(auth);
          if (!AdminPermissions.isOperatorRole(role) && role != 'REFEREE') {
            final id = state.pathParameters['tournamentId'] ?? '';
            return id.isNotEmpty ? '/tournament/$id' : '/tournaments';
          }
          return null;
        },
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          final regId = state.uri.queryParameters['registrationId'];
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentWeighInScreen(
              tournamentId: tournamentId,
              initialRegistrationId: regId,
            ),
          );
        },
      ),
      GoRoute(
        path: '/weigh-in',
        name: 'weigh_in_canonical',
        pageBuilder: (context, state) {
          final tournamentId = state.uri.queryParameters['tournamentId'] ??
              ((state.extra is Map<String, dynamic>)
                  ? (state.extra as Map<String, dynamic>)['tournamentId']?.toString()
                  : null) ??
              '';
          final regId = state.uri.queryParameters['registrationId'] ??
              ((state.extra is Map<String, dynamic>)
                  ? (state.extra as Map<String, dynamic>)['registrationId']?.toString()
                  : null);
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentWeighInScreen(
              tournamentId: tournamentId,
              initialRegistrationId: regId,
            ),
          );
        },
      ),
      GoRoute(
        path: '/tournaments/weigh-in',
        name: 'tournaments_weigh_in_alias',
        pageBuilder: (context, state) {
          final tournamentId = state.uri.queryParameters['tournamentId'] ??
              ((state.extra is Map<String, dynamic>)
                  ? (state.extra as Map<String, dynamic>)['tournamentId']?.toString()
                  : null) ??
              '';
          final regId = state.uri.queryParameters['registrationId'] ??
              ((state.extra is Map<String, dynamic>)
                  ? (state.extra as Map<String, dynamic>)['registrationId']?.toString()
                  : null);
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentWeighInScreen(
              tournamentId: tournamentId,
              initialRegistrationId: regId,
            ),
          );
        },
      ),
      GoRoute(
        path: '/awards',
        name: 'awards_canonical',
        pageBuilder: (context, state) {
          final tournamentId = state.uri.queryParameters['tournamentId'] ??
              state.uri.queryParameters['id'] ??
              ((state.extra is Map<String, dynamic>)
                  ? (state.extra as Map<String, dynamic>)['tournamentId']?.toString()
                  : null) ??
              '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentAwardsCeremonyScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournaments/awards',
        name: 'tournaments_awards_alias',
        pageBuilder: (context, state) {
          final tournamentId = state.uri.queryParameters['tournamentId'] ??
              state.uri.queryParameters['id'] ??
              ((state.extra is Map<String, dynamic>)
                  ? (state.extra as Map<String, dynamic>)['tournamentId']?.toString()
                  : null) ??
              '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentAwardsCeremonyScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournament/:tournamentId/awards',
        name: 'tournament_awards',
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: TournamentAwardsCeremonyScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournaments/:tournamentId/awards',
        name: 'tournaments_awards_canonical',
        pageBuilder: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: TournamentAwardsCeremonyScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournaments/:tournamentId',
        redirect: (context, state) {
          final tournamentId = state.pathParameters['tournamentId'] ?? '';
          if (tournamentId == 'bracket' ||
              tournamentId == 'weigh-in' ||
              tournamentId == 'awards') {
            return null;
          }
          return '/tournament/$tournamentId';
        },
      ),
      GoRoute(
        path: '/matches/head-to-head',
        name: 'match_head_to_head',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: HeadToHeadScreen(
              matchId: state.uri.queryParameters['matchId'],
              athleteId1: state.uri.queryParameters['athleteId1'] ?? state.uri.queryParameters['id1'],
              athleteId2: state.uri.queryParameters['athleteId2'] ?? state.uri.queryParameters['id2'],
              initialMatchData: extra,
            ),
          );
        },
      ),
      GoRoute(
        path: '/compare',
        name: 'compare',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: HeadToHeadScreen(
              matchId: state.uri.queryParameters['matchId'],
              athleteId1: state.uri.queryParameters['athleteId1'] ?? state.uri.queryParameters['id1'],
              athleteId2: state.uri.queryParameters['athleteId2'] ?? state.uri.queryParameters['id2'],
              initialMatchData: extra,
            ),
          );
        },
      ),
      GoRoute(
        path: '/matches/:matchId/head-to-head',
        name: 'match_id_head_to_head',
        pageBuilder: (context, state) {
          final matchId = state.pathParameters['matchId'];
          final extra = state.extra as Map<String, dynamic>?;
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: HeadToHeadScreen(
              matchId: matchId,
              initialMatchData: extra,
            ),
          );
        },
      ),
      GoRoute(
        path: '/matches/h2h',
        name: 'matches_h2h_alias',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: HeadToHeadScreen(
              matchId: state.uri.queryParameters['matchId'],
              athleteId1: state.uri.queryParameters['athleteId1'],
              athleteId2: state.uri.queryParameters['athleteId2'],
              initialMatchData: extra,
            ),
          );
        },
      ),
      GoRoute(
        path: '/matches/:matchId/live',
        name: 'match_detail_live',
        pageBuilder: (context, state) {
          final matchId = state.pathParameters['matchId'] ?? '';
          final extra = state.extra is Map
              ? Map<String, dynamic>.from(state.extra as Map)
              : null;
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: MatchDetailScreen(
              matchId: matchId,
              initialMatchData: extra,
            ),
          );
        },
      ),
      GoRoute(
        path: '/matches/:matchId',
        name: 'match_detail',
        pageBuilder: (context, state) {
          final matchId = state.pathParameters['matchId'] ?? '';
          final extra = state.extra is Map
              ? Map<String, dynamic>.from(state.extra as Map)
              : null;
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: MatchDetailScreen(
              matchId: matchId,
              initialMatchData: extra,
            ),
          );
        },
      ),
      GoRoute(
        path: '/match/:matchId',
        name: 'match_detail_singular',
        pageBuilder: (context, state) {
          final matchId = state.pathParameters['matchId'] ?? '';
          final extra = state.extra is Map
              ? Map<String, dynamic>.from(state.extra as Map)
              : null;
          return AppTransitionPage(
            key: state.pageKey,
            child: MatchDetailScreen(
              matchId: matchId,
              initialMatchData: extra,
            ),
          );
        },
      ),
      GoRoute(
        path: '/events/:eventId/register',
        name: 'event_registration_legacy',
        pageBuilder: (context, state) {
          final eventId = state.pathParameters['eventId'] ?? '';
          final initialEvent = state.extra is Map
              ? Map<String, dynamic>.from(state.extra as Map)
              : null;
          return AppTransitionPage(
            key: state.pageKey,
            child: EventRegistrationScreen(
              tournamentId: eventId,
              initialEvent: initialEvent,
            ),
          );
        },
      ),
      GoRoute(
        path: '/tournament/details',
        name: 'tournament_details_legacy',
        pageBuilder: (context, state) {
          final tournament = (state.extra as Map<String, dynamic>?) ?? {};
          final tournamentId = tournament['id']?.toString() ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentDetailScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournament/operations',
        name: 'tournament_operations_legacy',
        pageBuilder: (context, state) {
          final tournament = (state.extra as Map<String, dynamic>?) ?? {};
          final tournamentId = tournament['id']?.toString() ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentOperationsScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/tournament/brackets',
        name: 'tournament_brackets_legacy',
        pageBuilder: (context, state) {
          final tournament = (state.extra as Map<String, dynamic>?) ?? {};
          final tournamentId = tournament['id']?.toString() ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: TournamentBracketsScreen(tournamentId: tournamentId),
          );
        },
      ),
      GoRoute(
        path: '/championship/titles',
        name: 'championship_titles',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const ChampionshipsListScreen(),
        ),
      ),
      GoRoute(
        path: '/championship/:championshipId',
        name: 'championship_detail',
        pageBuilder: (context, state) {
          final championshipId = state.pathParameters['championshipId'] ?? '';
          return ShowcaseZoomPage(
            key: state.pageKey,
            child: ChampionshipDetailScreen(championshipId: championshipId),
          );
        },
      ),
      GoRoute(
        path: '/governance/federation',
        name: 'governance_federation',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const GovernanceDashboardScreen(),
        ),
      ),
      GoRoute(
        path: '/governance/disputes',
        name: 'governance_disputes',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const GovernanceDashboardScreen(),
        ),
      ),
      GoRoute(
        path: '/governance/dispute/:disputeId',
        name: 'governance_dispute_detail',
        pageBuilder: (context, state) {
          final disputeId = state.pathParameters['disputeId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: DisputeDetailScreen(disputeId: disputeId),
          );
        },
      ),
      GoRoute(
        path: '/governance/disputes/detail',
        name: 'governance_dispute_detail_legacy',
        pageBuilder: (context, state) {
          final dispute = (state.extra as Map<String, dynamic>?) ?? {};
          final disputeId = dispute['id']?.toString() ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: DisputeDetailScreen(disputeId: disputeId),
          );
        },
      ),
      GoRoute(
        path: '/governance/submit-complaint',
        name: 'governance_submit_complaint',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const SubmitComplaintScreen(),
        ),
      ),
      GoRoute(
        path: '/messages',
        name: 'conversations_list',
        pageBuilder: (context, state) => ArenaModalRisePage(
          key: state.pageKey,
          child: const ConversationsListScreen(),
        ),
      ),
      GoRoute(
        path: '/messages/:conversationId',
        name: 'messaging_thread',
        pageBuilder: (context, state) {
          final conversationId = state.pathParameters['conversationId'] ?? '';
          String? recipientName;
          if (state.extra is String) {
            recipientName = state.extra as String;
          } else if (state.extra is Map) {
            final extraMap = state.extra as Map;
            recipientName = (extraMap['recipientName'] ??
                    extraMap['displayName'] ??
                    extraMap['name'])
                ?.toString();
          }
          return AppTransitionPage(
            key: state.pageKey,
            child: ChatScreen(
              conversationId: conversationId,
              recipientName: recipientName,
            ),
          );
        },
      ),
      GoRoute(
        path: '/notifications',
        name: 'notifications',
        pageBuilder: (context, state) => ArenaModalRisePage(
          key: state.pageKey,
          child: const NotificationsListScreen(),
        ),
      ),
      GoRoute(
        path: '/announcements',
        name: 'announcements',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const AnnouncementsListScreen(),
        ),
      ),
      GoRoute(
        path: '/session',
        name: 'session',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const ActiveSessionsListScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/payment-methods',
        name: 'payment_methods',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const PaymentMethodsScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/tickets',
        name: 'my_tickets',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const MyTicketsScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/blocked',
        name: 'blocked_users',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const BlockedUsersScreen(),
        ),
      ),
      GoRoute(
        path: '/settings',
        name: 'settings_hub',
        pageBuilder: (context, state) => ArenaModalRisePage(
          key: state.pageKey,
          child: const SettingsHubScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/roles',
        name: 'account_roles',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const AccountRolesScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/roles/apply',
        name: 'apply_role',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const ApplyRoleScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/deletion',
        name: 'account_deletion',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const AccountDeletionScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/terms',
        name: 'terms',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const TermsScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/privacy',
        name: 'privacy_policy',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const PrivacyPolicyScreen(),
        ),
      ),
      GoRoute(
        path: '/dev/motion-lab',
        name: 'dev_motion_lab',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const MotionLabScreen(),
        ),
      ),
      GoRoute(
        path: '/community/posts/:postId/comments',
        name: 'post_comments',
        pageBuilder: (context, state) {
          final postId = state.pathParameters['postId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: PostCommentsScreen(postId: postId),
          );
        },
      ),
      GoRoute(
        path: '/community/post/:postId/comments',
        name: 'post_comments_alternate',
        pageBuilder: (context, state) {
          final postId = state.pathParameters['postId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: PostCommentsScreen(postId: postId),
          );
        },
      ),
      GoRoute(
        path: '/community/create',
        name: 'create_post',
        pageBuilder: (context, state) => ArenaModalRisePage(
          key: state.pageKey,
          child: CreatePostScreen(
            initialCategory: state.uri.queryParameters['category'],
          ),
        ),
      ),
      GoRoute(
        path: '/community/post/create',
        name: 'create_post_alternate',
        pageBuilder: (context, state) => ArenaModalRisePage(
          key: state.pageKey,
          child: CreatePostScreen(
            initialCategory: state.uri.queryParameters['category'],
          ),
        ),
      ),
      GoRoute(
        path: '/venues',
        name: 'venues',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const VenueDirectoryScreen(),
        ),
      ),
      GoRoute(
        path: '/venues/submit',
        name: 'submit_venue',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const SubmitVenueScreen(),
        ),
      ),
      GoRoute(
        path: '/venues/:venueId',
        name: 'venue_detail',
        pageBuilder: (context, state) {
          final venueId = state.pathParameters['venueId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: VenueDetailScreen(venueId: venueId),
          );
        },
      ),
      GoRoute(
        path: '/venues/detail/:venueId',
        name: 'venue_detail_legacy',
        pageBuilder: (context, state) {
          final venueId = state.pathParameters['venueId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: VenueDetailScreen(venueId: venueId),
          );
        },
      ),
      GoRoute(
        path: '/nominations/my',
        name: 'my_nominations',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const MyNominationsScreen(),
        ),
      ),
      GoRoute(
        path: '/nominations/submit',
        name: 'submit_nomination',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const NominateTalentScreen(),
        ),
      ),
      GoRoute(
        path: '/nominate',
        name: 'submit_nomination_alternate',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const NominateTalentScreen(),
        ),
      ),
      GoRoute(
        path: '/informal-events',
        name: 'informal_events',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const InformalEventDirectoryScreen(),
        ),
      ),
      GoRoute(
        path: '/informal-events/create',
        name: 'create_informal_event',
        pageBuilder: (context, state) => ArenaModalRisePage(
          key: state.pageKey,
          child: const CreateInformalEventScreen(),
        ),
      ),
      GoRoute(
        path: '/informal-events/:eventId',
        name: 'informal_event_detail',
        pageBuilder: (context, state) {
          final eventId = state.pathParameters['eventId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: InformalEventDetailScreen(eventId: eventId),
          );
        },
      ),
      GoRoute(
        path: '/informal-events/detail/:eventId',
        name: 'informal_event_detail_legacy',
        pageBuilder: (context, state) {
          final eventId = state.pathParameters['eventId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: InformalEventDetailScreen(eventId: eventId),
          );
        },
      ),
      GoRoute(
        path: '/referee/certifications',
        name: 'referee_certifications',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const RefereeCertificationsScreen(),
        ),
      ),
      GoRoute(
        path: '/referee/scorepad',
        name: 'referee_scorepad',
        pageBuilder: (context, state) {
          final match = state.extra as Map<String, dynamic>?;
          return AppTransitionPage(
            key: state.pageKey,
            child: MatchSubmissionScreen(match: match),
          );
        },
      ),
      GoRoute(
        path: '/referee/submit-scorepad',
        name: 'referee_submit_scorepad',
        pageBuilder: (context, state) {
          final match = state.extra as Map<String, dynamic>?;
          return AppTransitionPage(
            key: state.pageKey,
            child: MatchSubmissionScreen(match: match),
          );
        },
      ),
      GoRoute(
        path: '/referee/search-athletes',
        name: 'referee_search_athletes',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const AthleteSearchScreen(),
        ),
      ),
      GoRoute(
        path: '/referee/upload-evidence',
        name: 'referee_upload_evidence',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const EvidenceUploadScreen(),
        ),
      ),
      GoRoute(
        path: '/achievements',
        name: 'achievements',
        pageBuilder: (context, state) {
          final athleteId = state.uri.queryParameters['athleteId'] ??
              (state.extra is String ? state.extra as String? : null);
          return AppTransitionPage(
            key: state.pageKey,
            child: AthleteAchievementsScreen(athleteId: athleteId),
          );
        },
      ),
      GoRoute(
        path: '/support',
        name: 'support_tickets',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const SupportTicketsScreen(),
        ),
      ),
      GoRoute(
        path: '/support/create',
        name: 'create_support_ticket',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const CreateSupportTicketScreen(),
        ),
      ),
      GoRoute(
        path: '/support/:ticketId',
        name: 'support_ticket_detail',
        pageBuilder: (context, state) {
          final ticketId = state.pathParameters['ticketId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: SupportTicketDetailScreen(ticketId: ticketId),
          );
        },
      ),
      GoRoute(
        path: '/organizations',
        name: 'organizations_directory',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const OrganizationsDirectoryScreen(),
        ),
      ),
      GoRoute(
        path: '/organizations/create',
        name: 'create_organization',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const CreateOrganizationScreen(),
        ),
      ),
      GoRoute(
        path: '/organization/portal',
        name: 'organization_portal_entry',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const OrganizationPortalEntryScreen(),
        ),
      ),
      GoRoute(
        path: '/organization/onboarding',
        name: 'organization_onboarding',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const OrganizationOnboardingScreen(),
        ),
      ),
      GoRoute(
        path: '/organization/edit',
        name: 'organization_edit',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const OrganizationOnboardingScreen(isEditMode: true),
        ),
      ),
      GoRoute(
        path: '/organization/deck',
        name: 'organization_deck',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const OrganizationDeckScreen(),
        ),
      ),
      GoRoute(
        path: '/organization/certifications',
        name: 'organization_certifications',
        pageBuilder: (context, state) => AppTransitionPage(
          key: state.pageKey,
          child: const OrganizationCertificationsScreen(),
        ),
      ),
      GoRoute(
        path: '/organizations/:organizationId',
        name: 'organization_profile',
        pageBuilder: (context, state) {
          final orgId = state.pathParameters['organizationId'] ?? '';
          return AppTransitionPage(
            key: state.pageKey,
            child: OrganizationProfileScreen(organizationId: orgId),
          );
        },
      ),
      GoRoute(
        path: '/radar',
        name: 'radar',
        pageBuilder: (context, state) {
          final scope = state.uri.queryParameters['scope']?.toLowerCase();
          return AppTransitionPage(
            key: state.pageKey,
            child: RadarScreen(
              personalBeaconsOnly: scope == 'mine' || scope == 'personal',
            ),
          );
        },
      ),
      GoRoute(
        path: '/verification',
        name: 'athlete_verification',
        pageBuilder: (context, state) {
          final returnTo = state.uri.queryParameters['returnTo'];
          return AppTransitionPage(
            key: state.pageKey,
            child: IdentityVerificationScreen(returnTo: returnTo),
          );
        },
      ),
      GoRoute(
        path: '/verification/phone',
        name: 'athlete_phone_verification',
        pageBuilder: (context, state) {
          final returnTo = state.uri.queryParameters['returnTo'];
          return AppTransitionPage(
            key: state.pageKey,
            child: PhoneVerificationScreen(returnTo: returnTo),
          );
        },
      ),
      GoRoute(
        path: '/verification/identity',
        name: 'athlete_identity_verification',
        pageBuilder: (context, state) {
          final returnTo = state.uri.queryParameters['returnTo'];
          return AppTransitionPage(
            key: state.pageKey,
            child: IdentityVerificationScreen(returnTo: returnTo),
          );
        },
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});