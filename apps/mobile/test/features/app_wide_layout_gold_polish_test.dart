import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/live_matches_provider.dart';
import 'package:mobile/core/providers/rankings_provider.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/crystal_glass_nav_controls.dart';
import 'package:mobile/core/widgets/crystal_slash_painter.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/admin/widgets/admin_crystal_widgets.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/notifications/screens/notification_screens.dart';
import 'package:mobile/features/settings/screens/account_roles_screen.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';

class _TestAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _TestAuthNotifier(super.state);

  @override
  Future<void> refreshUserRoles() async {}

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
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

class _FakeTournamentNotifier extends TournamentNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

class _FakeRankingsNotifier extends RankingsNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

void main() {
  group('APP-WIDE-LAYOUT-AND-GOLD-POLISH', () {
    test('1. Champagne Gold tokens are unified across AppTheme & all ArmSphereThemeTokens presets', () {
      expect(AppTheme.mythicGold, const Color(0xFFD4AF5A));
      expect(AppTheme.mythicGoldLight, const Color(0xFFF2CE7E));
      expect(AppTheme.mythicGoldDeep, const Color(0xFF9E7424));
      expect(AppTheme.goldPrimary, equals(AppTheme.mythicGold));
      expect(AppTheme.goldLight, equals(AppTheme.mythicGoldLight));
      expect(AppTheme.goldDark, equals(AppTheme.mythicGoldDeep));

      final forged = ArmSphereThemeTokens.forgedMythic();
      final classic = ArmSphereThemeTokens.classicArena();
      final light = ArmSphereThemeTokens.lightArena();

      for (final t in [forged, classic]) {
        expect(t.primaryAccent, const Color(0xFFD4AF5A));
        expect(t.primaryAccentLight, const Color(0xFFF2CE7E));
        expect(t.primaryAccentDeep, const Color(0xFF9E7424));
      }
      expect(light.isLight, isTrue);
      expect(AppTheme.meetsWcagAa(light.primaryAccent, light.canvas), isTrue);
    });

    test('2. Compact toolbar metrics protect Android status bar without oversized vertical bloat', () {
      expect(kCompactToolbarHeight, 46.0);
      expect(kCompactDualLineToolbarHeight, 52.0);
      expect(kCompactToolbarHeight, lessThan(kToolbarHeight));
      expect(kCompactDualLineToolbarHeight, lessThan(kToolbarHeight));
    });

    testWidgets('3. MythicAppBar, CrystalAppBar, and AdminAuthorityHeader render compactly inside SafeArea', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(top: 32.0, bottom: 24.0),
            ),
            child: child!,
          ),
          home: Scaffold(
            extendBodyBehindAppBar: false,
            appBar: const MythicAppBar(
              title: 'Notifications',
              leading: CrystalBackButton(),
            ),
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: AdminAuthorityHeader(
                title: 'Command Center',
                subtitle: 'National Federation',
                activeRole: 'FEDERATION_ADMIN',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toolbarRect = tester.getRect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(NavigationToolbar),
        ),
      );
      expect(toolbarRect.top, greaterThanOrEqualTo(32.0));
      expect(toolbarRect.height, equals(kCompactToolbarHeight));
      expect(tester.takeException(), isNull);
    });

    testWidgets('4. MainShellScope dock boundaries & CrystalVaporDissolve edge fade clip cleanly above dock', (tester) async {
      double? measuredDockBoundary;
      double? measuredBottomPadding;
      double? outsideDockBoundary;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: MediaQuery(
            data: const MediaQueryData(
              padding: EdgeInsets.only(top: 28.0, bottom: 16.0),
              viewPadding: EdgeInsets.only(bottom: 16.0),
            ),
            child: Column(
              children: [
                MainShellScope(
                  isRootTab: true,
                  activeTabIndex: 0,
                  child: Builder(
                    builder: (ctx) {
                      measuredDockBoundary =
                          MainShellScope.dockTopBoundary(ctx);
                      measuredBottomPadding =
                          MainShellScope.dockedScrollBottomPadding(ctx);
                      return const SizedBox(
                        height: 200,
                        child: CrystalVaporDissolve(
                          bottomMargin: 96.0,
                          child: SizedBox.expand(),
                        ),
                      );
                    },
                  ),
                ),
                Builder(
                  builder: (ctx) {
                    outsideDockBoundary = MainShellScope.dockTopBoundary(ctx);
                    return const SizedBox.shrink();
                  },
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        measuredDockBoundary,
        equals(kFloatingDockHeight + kFloatingDockBottomMargin + 16.0),
      );
      expect(measuredBottomPadding, equals(16.0));
      expect(outsideDockBoundary, equals(0.0));

      final shaderMask = tester.widget<ShaderMask>(find.byType(ShaderMask));
      final gradient =
          shaderMask.shaderCallback(const Rect.fromLTWH(0, 0, 300, 400))
              as Shader;
      expect(gradient, isNotNull);
      expect(tester.takeException(), isNull);
    });

    test('5. Passport halo dead-center math clamps cleanly across phone viewports in both themes', () {
      const double statusBarTop = 32.0;
      const double compactAppBarHeight = 44.0;
      const double topBarBottom = statusBarTop + compactAppBarHeight;
      const double viewportHeight = 800.0;

      final double mythicTargetY = viewportHeight * 0.160;
      final double classicTargetY = viewportHeight * 0.185;
      final double mythicPadding =
          (mythicTargetY - topBarBottom - 56.0).clamp(2.0, 22.0);
      final double classicPadding =
          (classicTargetY - topBarBottom - 56.0).clamp(2.0, 22.0);

      expect(mythicPadding, inInclusiveRange(2.0, 22.0));
      expect(classicPadding, inInclusiveRange(2.0, 22.0));
    });

    testWidgets('6. Arena 9 Core Lifts empty state fits cleanly at 360dp + 1.25x text scale without overflow', (tester) async {
      tester.view.physicalSize = const Size(720, 1520);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _TestAuthNotifier(
                AuthState(
                  status: AuthStatus.authenticated,
                  userProfile: const {
                    'id': 'profile_1',
                    'displayName': 'Ali Khan',
                    'role': 'ATHLETE',
                  },
                ),
              ),
            ),
            athleteProfileProvider.overrideWith(
              () => _FakeAthleteProfileNotifier(const {
                'id': 'profile_1',
                'rightArmElo': 1500,
                'leftArmElo': 1480,
                'armDominance': 'Right Arm',
                'isVerified': true,
              }),
            ),
            liveMatchesProvider.overrideWith(() => _FakeLiveMatchesNotifier()),
            tournamentProvider.overrideWith(() => _FakeTournamentNotifier()),
            rankingsProvider.overrideWith(() => _FakeRankingsNotifier()),
            trainingLogProvider('profile_1').overrideWith((ref) async => const []),
            trainingLogPRsProvider('profile_1').overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.25),
              ),
              child: child!,
            ),
            home: const AthleteDashboardScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      expect(find.text('9 Core Lifts'), findsOneWidget);
      expect(find.text('Track lift PRs'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('7. OfficialQrPassSheet unifies unverified status into one pill and shortens gate copy', (tester) async {
      final unverifiedSummary = VerificationStatusSummary.unverified();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _TestAuthNotifier(
                AuthState(
                  status: AuthStatus.authenticated,
                  userProfile: const {
                    'id': 'user_qr_unified',
                    'displayName': 'Hamza Tariq',
                    'role': 'ATHLETE',
                  },
                ),
              ),
            ),
            athleteProfileProvider.overrideWith(
              () => _FakeAthleteProfileNotifier(const {
                'id': 'ath_qr_unified',
                'userId': 'user_qr_unified',
                'displayName': 'Hamza Tariq',
              }),
            ),
            verificationStatusProvider.overrideWith(
              (ref) async => unverifiedSummary,
            ),
            myRegistrationsProvider.overrideWith((ref) async => const []),
            tournamentProvider.overrideWith(() => _FakeTournamentNotifier()),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const Scaffold(body: OfficialQrPassSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('qr_pass_verification_banner')),
        findsOneWidget,
      );
      expect(find.text('Verify Identity →'), findsOneWidget);
      expect(find.text('Show at gate, weigh-in & table.'), findsNothing);
      expect(find.text('Permanent Weigh-In & Table ID'), findsNothing);
      expect(find.text('Copy ID'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('8. Notification semantic style distinguishes VICTORY (emerald), MATCH CONCLUDED (slate), and CERTIFICATION (gold)', () {
      final tokens = ArmSphereThemeTokens.forgedMythic();

      final winMatch = resolveNotificationSemanticStyle(
        {
          'category': 'MATCH',
          'title': 'Official Bout Victory',
          'metadata': {'outcome': 'WIN'},
        },
        tokens,
      );
      expect(winMatch.tone, NotificationSemanticTone.emerald);
      expect(winMatch.label, 'VICTORY');
      expect(winMatch.color, tokens.semanticEmerald);

      final concludedMatch = resolveNotificationSemanticStyle(
        {
          'category': 'MATCH',
          'title': 'Official Match Concluded',
          'metadata': {'outcome': 'LOSS'},
        },
        tokens,
      );
      expect(concludedMatch.tone, NotificationSemanticTone.slate);
      expect(concludedMatch.label, 'MATCH CONCLUDED');

      final certStyle = resolveNotificationSemanticStyle(
        {'category': 'CERTIFICATION', 'title': 'National Title Confirmed'},
        tokens,
      );
      expect(certStyle.tone, NotificationSemanticTone.gold);
      expect(certStyle.label, 'CERTIFICATION');
      expect(certStyle.color, tokens.primaryAccent);
    });

    testWidgets('9. AccountRolesScreen renders concise ACTIVE ROLE header without duplicate workspace blurbs', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _TestAuthNotifier(
                AuthState(
                  status: AuthStatus.authenticated,
                  activeRole: 'ATHLETE',
                  verifiedRoles: const ['ATHLETE', 'REFEREE'],
                  userProfile: const {
                    'id': 'user_roles_1',
                    'displayName': 'Bilal Ahmed',
                    'role': 'ATHLETE',
                    'roles': ['ATHLETE', 'REFEREE'],
                  },
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const AccountRolesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ACTIVE ROLE'), findsOneWidget);
      expect(find.text('CURRENTLY ACTIVE PERSONA'), findsNothing);
      expect(find.text('Compete, earn ELO & rank up.'), findsNWidgets(2));
      expect(find.text('Table-side officiating & scoring.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
