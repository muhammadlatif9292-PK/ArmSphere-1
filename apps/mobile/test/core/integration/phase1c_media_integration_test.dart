import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/constants/asset_paths.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/armsphere_image.dart';
import 'package:mobile/core/widgets/mythic_asset_image.dart';
import 'package:mobile/features/auth/screens/splash_screen.dart';
import 'package:mobile/features/auth/screens/welcome_screen.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/live_matches_provider.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/rankings_provider.dart';

class _FakeAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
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

class _FakeLiveMatchesNotifier extends LiveMatchesNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

class _FakeTournamentNotifier extends TournamentNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

class _FakeRankingsNotifier extends RankingsNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 1C Batch 1: Controlled Screen Media Integration Tests', () {
    testWidgets('SplashScreen integrates ArmSphereAssets.iconGold via ArmSphereImage', (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: SplashScreen(),
          ),
        ),
      );

      // Verify that ArmSphereImage is present and points to the official iconGold asset
      final imageFinder = find.byWidgetPredicate(
        (widget) => widget is ArmSphereImage && widget.assetPath == ArmSphereAssets.iconGold,
      );
      expect(imageFinder, findsOneWidget);

      // Verify branding typography and federation subtitle remain intact
      expect(find.text('ArmSphere'), findsOneWidget);
      expect(find.text('THE COMPETITIVE ARMWRESTLING ECOSYSTEM'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('WelcomeScreen integrates unobstructed ArmSphereAssets.heroWelcomeGrip and stageAuthWalkout via ArmSphereImage', (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: WelcomeScreen(),
          ),
        ),
      );

      await tester.pump();

      // Verify heroWelcomeGrip environmental anchor is present at 100% opacity as the sole visual artwork
      final gripHeroFinder = find.byWidgetPredicate(
        (widget) =>
            widget is ArmSphereImage &&
            widget.assetPath == ArmSphereAssets.heroWelcomeGrip &&
            widget.excludeFromSemantics == true,
      );
      expect(gripHeroFinder, findsOneWidget);

      // Verify stageAuthWalkout is NOT rendered behind heroWelcomeGrip on WelcomeScreen (zero double-background bleed)
      final walkoutStageFinder = find.byWidgetPredicate(
        (widget) =>
            widget is ArmSphereImage &&
            widget.assetPath == ArmSphereAssets.stageAuthWalkout,
      );
      expect(walkoutStageFinder, findsNothing);

      // Verify circular iconGold seal overlay is removed so the locked grip is 100% unobstructed
      final emblemFinder = find.byWidgetPredicate(
        (widget) =>
            widget is ArmSphereImage &&
            widget.assetPath == ArmSphereAssets.iconGold,
      );
      expect(emblemFinder, findsNothing);

      // Verify core action buttons are present and interactive
      expect(find.text('ENTER ARENA'), findsOneWidget);
      expect(find.text('I ALREADY HAVE AN ACCOUNT'), findsOneWidget);
      expect(find.text('SELECT YOUR ROLE IN THE ARENA'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('AthleteDashboardScreen integrates dual-theme Arena backdrops and MYTH-03 command center', (WidgetTester tester) async {
      // 1. Classic Arena preserves ArmSphereAssets.stageArena9x16 environmental anchor
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => _FakeAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {'id': 'test_ath_1', 'displayName': 'Tariq Iron Grip', 'role': 'ATHLETE'},
                  ),
                )),
            athleteProfileProvider.overrideWith(() => _FakeAthleteProfileNotifier({
                  'id': 'test_ath_1',
                  'rightArmElo': 1750,
                  'leftArmElo': 1690,
                })),
            liveMatchesProvider.overrideWith(() => _FakeLiveMatchesNotifier()),
            tournamentProvider.overrideWith(() => _FakeTournamentNotifier()),
            rankingsProvider.overrideWith(() => _FakeRankingsNotifier()),
            trainingLogProvider('test_ath_1').overrideWith((ref) async => <Map<String, dynamic>>[]),
            trainingLogPRsProvider('test_ath_1').overrideWith((ref) async => <Map<String, dynamic>>[]),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
            home: const AthleteDashboardScreen(),
          ),
        ),
      );

      await tester.pump();

      final arenaStageFinder = find.byWidgetPredicate(
        (widget) =>
            widget is ArmSphereImage &&
            widget.assetPath == ArmSphereAssets.stageArena9x16 &&
            widget.alignment == Alignment.topCenter &&
            widget.excludeFromSemantics == true,
      );
      expect(arenaStageFinder, findsAtLeastNWidgets(1));

      // Verify real athlete data is preserved and legacy redundant cards stay removed (MYTH-03)
      expect(find.text('Tariq Iron Grip'), findsOneWidget);
      expect(find.text('COMPETITIVE STANDING'), findsOneWidget);
      expect(find.text('SANCTIONED ARENA RADAR'), findsNothing);
      expect(find.text('QUICK COMMANDS'), findsOneWidget);
      expect(find.text('Switch to Referee Mode'), findsNothing);

      // 2. Forged Mythic activates MythicAssetImage slots (bg_arena_mythic_obsidian.webp + defaultFighterAvatar)
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => _FakeAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {'id': 'test_ath_1', 'displayName': 'Tariq Iron Grip', 'role': 'ATHLETE'},
                  ),
                )),
            athleteProfileProvider.overrideWith(() => _FakeAthleteProfileNotifier({
                  'id': 'test_ath_1',
                  'rightArmElo': 1750,
                  'leftArmElo': 1690,
                })),
            liveMatchesProvider.overrideWith(() => _FakeLiveMatchesNotifier()),
            tournamentProvider.overrideWith(() => _FakeTournamentNotifier()),
            rankingsProvider.overrideWith(() => _FakeRankingsNotifier()),
            trainingLogProvider('test_ath_1').overrideWith((ref) async => <Map<String, dynamic>>[]),
            trainingLogPRsProvider('test_ath_1').overrideWith((ref) async => <Map<String, dynamic>>[]),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const AthleteDashboardScreen(),
          ),
        ),
      );

      await tester.pump();

      // MaterialApp animates theme changes over ~200ms; ArmSphereThemeTokens
      // switches visualTheme at t=0.5 of that lerp, so settle the transition
      // before asserting the forged-mythic backdrop slots.
      await tester.pump(const Duration(milliseconds: 300));

      final mythicBackdropFinder = find.byWidgetPredicate(
        (widget) =>
            widget is MythicAssetImage &&
            widget.visualSlot == ArmSphereVisualSlot.arenaBackdrop,
      );
      expect(mythicBackdropFinder, findsAtLeastNWidgets(1));
      expect(find.byKey(const ValueKey('arena_hero_default_avatar')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
