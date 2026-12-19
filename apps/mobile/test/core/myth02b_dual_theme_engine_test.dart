import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/constants/asset_paths.dart';
import 'package:mobile/core/providers/visual_theme_provider.dart';
import 'package:mobile/core/providers/theme_entitlements_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/forged_surface_card.dart';
import 'package:mobile/core/widgets/mythic_asset_image.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/core/widgets/mythic_shimmer_placeholder.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/auth/screens/login_screen.dart';
import 'package:mobile/features/auth/screens/splash_screen.dart';
import 'package:mobile/features/auth/screens/welcome_screen.dart';
import 'package:mobile/features/settings/widgets/arena_theme_switcher_card.dart';

Future<void> _setViewport(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('MYTH-02B ArmSphereThemeTokens (Presets, Contrast, copyWith & lerp)', () {
    test('classicArena and forgedMythic presets instantiate cleanly with WCAG-AA contrast', () {
      final classic = ArmSphereThemeTokens.classicArena();
      final mythic = ArmSphereThemeTokens.forgedMythic();

      expect(classic.visualTheme, equals(ArmSphereVisualTheme.classicArena));
      expect(mythic.visualTheme, equals(ArmSphereVisualTheme.forgedMythic));
      expect(classic.isClassicArena, isTrue);
      expect(classic.isForgedMythic, isFalse);
      expect(mythic.isForgedMythic, isTrue);
      expect(mythic.isClassicArena, isFalse);

      // Cinematic Clarity: Warm volcanic obsidian Forged Mythic + neutral titanium-obsidian Classic Arena
      expect(mythic.canvas, equals(const Color(0xFF090705)));
      expect(mythic.cardSurface, equals(const Color(0xC7140E0A)));
      expect(mythic.denseCardSurface, equals(const Color(0xE016100C)));
      expect(mythic.recessedSurface, equals(const Color(0xD90E0A07)));
      expect(mythic.actionBarSurface, equals(const Color(0xF5120D09)));
      expect(mythic.modalSurface, equals(const Color(0xF5120D09)));
      expect(mythic.warmEmberAccent, equals(const Color(0xFF2A180D)));
      expect(mythic.primaryAccentLight, equals(const Color(0xFFF2CE7E)));
      expect(mythic.primaryAccent, equals(const Color(0xFFD4AF5A)));
      expect(mythic.primaryAccentDeep, equals(const Color(0xFF9E7424)));
      expect(mythic.combatCrimson, equals(const Color(0xFFDC2626)));
      expect(mythic.combatSteelBlue, equals(const Color(0xFF38BDF8)));

      expect(classic.canvas, equals(const Color(0xFF060608)));
      expect(classic.cardSurface, equals(const Color(0xC7101116)));
      expect(classic.denseCardSurface, equals(const Color(0xE013141A)));
      expect(classic.recessedSurface, equals(const Color(0xD90A0B0F)));
      expect(classic.actionBarSurface, equals(const Color(0xF50E0F14)));
      expect(classic.modalSurface, equals(const Color(0xF50E0F14)));

      // Both dark themes maintain grounded smoked-glass separation, opaque modals/action bars (>= 0.94),
      // zero cold navy-blue slab tints, and >= 4.5:1 WCAG-AA text contrast over composited surfaces.
      for (final tokens in <ArmSphereThemeTokens>[classic, mythic]) {
        expect(tokens.brightness, equals(Brightness.dark));
        expect(tokens.isLight, isFalse);
        expect(tokens.cardSurface.a, inInclusiveRange(0.72, 0.85));
        expect(tokens.denseCardSurface.a, inInclusiveRange(0.84, 0.94));
        expect(tokens.modalSurface.a, greaterThanOrEqualTo(0.94));
        expect(tokens.actionBarSurface.a, greaterThanOrEqualTo(0.94));
        final compositedCard =
            Color.alphaBlend(tokens.cardSurface, tokens.canvas);
        final compositedModal =
            Color.alphaBlend(tokens.modalSurface, tokens.canvas);
        expect(AppTheme.meetsWcagAa(tokens.textPrimary, tokens.canvas), isTrue);
        expect(AppTheme.meetsWcagAa(tokens.textPrimary, compositedCard), isTrue);
        expect(AppTheme.meetsWcagAa(tokens.textPrimary, compositedModal), isTrue);
        expect(AppTheme.meetsWcagAa(tokens.textSecondary, tokens.canvas), isTrue);
        expect(AppTheme.meetsWcagAa(tokens.textSecondary, compositedCard), isTrue);
        expect(AppTheme.meetsWcagAa(tokens.textSecondary, compositedModal), isTrue);
      }

      // Independently designed warm-stone Light Arena theme meets WCAG-AA contrast across all surfaces.
      final light = ArmSphereThemeTokens.lightArena();
      expect(light.brightness, equals(Brightness.light));
      expect(light.isLight, isTrue);
      expect(AppTheme.lightTheme.brightness, equals(Brightness.light));
      final lightCard = Color.alphaBlend(light.cardSurface, light.canvas);
      expect(AppTheme.meetsWcagAa(light.textPure, light.canvas), isTrue);
      expect(AppTheme.meetsWcagAa(light.textPrimary, lightCard), isTrue);
      expect(AppTheme.meetsWcagAa(light.textSecondary, lightCard), isTrue);
      expect(AppTheme.meetsWcagAa(light.textMuted, lightCard), isTrue);
      expect(AppTheme.meetsWcagAa(light.primaryAccent, lightCard), isTrue);
      expect(AppTheme.meetsWcagAa(light.semanticEmerald, lightCard), isTrue);
    });

    test('supports copyWith and lerp across classicArena <-> forgedMythic', () {
      final classic = ArmSphereThemeTokens.classicArena();
      final mythic = ArmSphereThemeTokens.forgedMythic();

      final copied = classic.copyWith(
        primaryAccent: const Color(0xFFFFD700),
        emberVignetteOpacity: 0.42,
      );
      expect(copied.primaryAccent, equals(const Color(0xFFFFD700)));
      expect(copied.emberVignetteOpacity, closeTo(0.42, 0.0001));
      expect(copied.canvas, equals(classic.canvas));

      final midLow = classic.lerp(mythic, 0.25);
      final midHigh = classic.lerp(mythic, 0.75);
      expect(midLow.visualTheme, equals(ArmSphereVisualTheme.classicArena));
      expect(midHigh.visualTheme, equals(ArmSphereVisualTheme.forgedMythic));
      expect(midLow.canvas, equals(Color.lerp(classic.canvas, mythic.canvas, 0.25)));
      expect(
        midHigh.primaryAccent,
        equals(Color.lerp(classic.primaryAccent, mythic.primaryAccent, 0.75)),
      );
      expect(classic.lerp(null, 0.5), same(classic));
    });
  });

  group('MYTH-02B ArmSphereAssetResolver & Graceful Fallback', () {
    test('resolves all ArmSphereVisualSlots cleanly in both themes', () {
      final expectedClassic = <ArmSphereVisualSlot, String>{
        ArmSphereVisualSlot.arenaBackdrop: ArmSphereAssets.stageArena9x16,
        ArmSphereVisualSlot.roleHeroGrip: ArmSphereAssets.heroWelcomeGrip,
        ArmSphereVisualSlot.championshipBelt:
            ArmSphereAssets.stageChampionshipBelts9x16,
        ArmSphereVisualSlot.taleOfTapeRift:
            ArmSphereAssets.stageHeadToHead9x16,
        ArmSphereVisualSlot.passportSanctum:
            ArmSphereAssets.stagePassportVault9x16,
        ArmSphereVisualSlot.trainingForge:
            ArmSphereAssets.stageTrainingLab9x16,
        ArmSphereVisualSlot.leaderboardPodium:
            ArmSphereAssets.stageRankings9x16,
        ArmSphereVisualSlot.defaultFighterAvatar:
            ArmSphereAssets.avatarNeutralDark,
        ArmSphereVisualSlot.landmarkIslamabad:
            ArmSphereAssets.stageDiscover9x16,
        ArmSphereVisualSlot.landmarkLahore:
            ArmSphereAssets.stageCommunity9x16,
        ArmSphereVisualSlot.refereeTable: ArmSphereAssets.stageReferee9x16,
        ArmSphereVisualSlot.adminCommand:
            ArmSphereAssets.stageAdminGovernance9x16,
        ArmSphereVisualSlot.organizationArena: ArmSphereAssets.stageArena9x16,
      };

      final expectedMythic = <ArmSphereVisualSlot, String>{
        ArmSphereVisualSlot.arenaBackdrop:
            'assets/mythic/bg_arena_mythic_obsidian.webp',
        ArmSphereVisualSlot.roleHeroGrip:
            'assets/mythic/hero_role_grip_forged.webp',
        ArmSphereVisualSlot.championshipBelt:
            'assets/mythic/bg_championship_belt_forged.webp',
        ArmSphereVisualSlot.taleOfTapeRift:
            'assets/mythic/bg_tale_of_tape_rift.webp',
        ArmSphereVisualSlot.passportSanctum:
            'assets/mythic/bg_passport_sanctum_halo.webp',
        ArmSphereVisualSlot.trainingForge:
            'assets/mythic/bg_training_iron_forge.webp',
        ArmSphereVisualSlot.leaderboardPodium:
            'assets/mythic/bg_podium_champions_obsidian.webp',
        ArmSphereVisualSlot.defaultFighterAvatar:
            'assets/mythic/avatar_forged_silhouette_default.webp',
        ArmSphereVisualSlot.landmarkIslamabad:
            'assets/mythic/landmark_islamabad_faisal.webp',
        ArmSphereVisualSlot.landmarkLahore:
            'assets/mythic/landmark_lahore_minar.webp',
        ArmSphereVisualSlot.refereeTable:
            'assets/mythic/bg_referee_table_forged.webp',
        ArmSphereVisualSlot.adminCommand:
            'assets/mythic/bg_admin_command_forged.webp',
        ArmSphereVisualSlot.organizationArena:
            'assets/mythic/bg_arena_mythic_obsidian.webp',
      };

      for (final slot in ArmSphereVisualSlot.values) {
        expect(
          ArmSphereAssetResolver.resolve(slot, ArmSphereVisualTheme.classicArena),
          equals(expectedClassic[slot]),
        );
        expect(
          ArmSphereAssetResolver.resolve(slot, ArmSphereVisualTheme.forgedMythic),
          equals(expectedMythic[slot]),
        );
      }

      // Auth classic override is respected in Classic Arena and ignored in Forged Mythic
      expect(
        ArmSphereAssetResolver.resolve(
          ArmSphereVisualSlot.arenaBackdrop,
          ArmSphereVisualTheme.classicArena,
          classicOverride: ArmSphereAssets.stageAuthWalkout,
        ),
        equals(ArmSphereAssets.stageAuthWalkout),
      );
      expect(
        ArmSphereAssetResolver.resolve(
          ArmSphereVisualSlot.arenaBackdrop,
          ArmSphereVisualTheme.forgedMythic,
          classicOverride: ArmSphereAssets.stageAuthWalkout,
        ),
        equals('assets/mythic/bg_arena_mythic_obsidian.webp'),
      );
    });

    testWidgets(
      'missing forgedMythic .webp assets trigger obsidian-ember gradient fallback with zero exception',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const MythicBackdropScaffold(
              backgroundAsset: 'assets/mythic/non_existent_probe_slot.webp',
              enableEmberVignette: true,
              body: Center(
                child: ForgedSurfaceCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Safe Fallback Content'),
                      SizedBox(height: 8),
                      MythicShimmerPlaceholder.line(width: 120),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.text('Safe Fallback Content'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('mythic_asset_gradient_fallback')),
          findsOneWidget,
        );
      },
    );
  });

  group('MYTH-02B Theme Persistence, Instant Switching & Isolation', () {
    testWidgets(
      'toggling Classic Arena <-> Forged Mythic updates live tokens, persists preference, preserves GoRouter route, and never mutates OfflineQrPassCache',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(412, 915));

        final memoryStore = MemoryVisualThemeStore(
          initial: ArmSphereVisualTheme.forgedMythic,
        );

        // Seed an active OfflineQrPassCache credential to prove zero mutation on theme switch.
        final qrPayload = OfflineQrPassPayload(
          userId: 'ath_777',
          displayName: 'Sheraz Khan',
          qrPayload: 'ARMSPHERE:ATHLETE:ath_777',
          verificationLabel: 'VERIFIED ATHLETE',
          officialEventEligible: true,
          cachedAt: DateTime.now().toUtc(),
          expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
        );
        await OfflineQrPassCache.save(null, qrPayload);
        addTearDown(() async => OfflineQrPassCache.revokeAndClear(null));

        final router = GoRouter(
          initialLocation: '/settings/theme-probe',
          routes: [
            GoRoute(
              path: '/settings/theme-probe',
              builder: (context, state) {
                final tokens = ArmSphereThemeTokens.of(context);
                return Scaffold(
                  backgroundColor: tokens.canvas,
                  body: SafeArea(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text(
                          'ACTIVE:${tokens.visualTheme.name}',
                          key: const ValueKey<String>('active_theme_probe'),
                        ),
                        const ArenaThemeSwitcherCard(),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              visualThemeStoreProvider.overrideWithValue(memoryStore),
              themeEntitlementsProvider.overrideWith(
                (ref) => ThemeEntitlementsNotifier.fixed(
                  ref: ref,
                  initialState: ThemeEntitlementsState.forTesting(
                    hasForgedMythic: true,
                    cohort: 'founder_50',
                    founderNumber: 1,
                  ),
                ),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                final activeTheme = ref.watch(visualThemeProvider);
                return MaterialApp.router(
                  theme: AppTheme.themeFor(activeTheme),
                  routerConfig: router,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('ACTIVE:forgedMythic'), findsOneWidget);
        expect(
          router.routeInformationProvider.value.uri.toString(),
          equals('/settings/theme-probe'),
        );

        // Tap Classic Arena option inside ArenaThemeSwitcherCard
        await tester.tap(
          find.byKey(const ValueKey<String>('theme_option_classicArena')),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('ACTIVE:classicArena'), findsOneWidget);
        expect(memoryStore.rawStoredValue, equals('classicArena'));
        expect(memoryStore.writeCount, equals(1));
        expect(
          router.routeInformationProvider.value.uri.toString(),
          equals('/settings/theme-probe'),
        );

        // Verify OfflineQrPassCache remained completely untouched
        final loadedQr = OfflineQrPassCache.load(
          null,
          expectedUserId: 'ath_777',
        );
        expect(loadedQr, isNotNull);
        expect(loadedQr!.qrPayload, equals('ARMSPHERE:ATHLETE:ath_777'));

        // Toggle back to Forged Mythic instantaneously
        await tester.tap(
          find.byKey(const ValueKey<String>('theme_option_forgedMythic')),
        );
        await tester.pumpAndSettle();

        expect(find.text('ACTIVE:forgedMythic'), findsOneWidget);
        expect(memoryStore.rawStoredValue, equals('forgedMythic'));
        expect(memoryStore.writeCount, equals(2));

        // Verify fresh notifier boots synchronously with persisted value
        final rebootNotifier = VisualThemeNotifier(memoryStore);
        expect(rebootNotifier.state, equals(ArmSphereVisualTheme.forgedMythic));
        rebootNotifier.dispose();
      },
    );

    testWidgets(
      'MYTH-02 surfaces (SplashScreen, WelcomeScreen, LoginScreen) respond dynamically to Classic Arena vs Forged Mythic',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(360, 800));

        // 1. SplashScreen in Classic Arena uses classic canvas (#0B0F19)
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: const SplashScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          equals(ArmSphereThemeTokens.classicArena().canvas),
        );

        // 2. LoginScreen resolves stageAuthWalkout in Classic Arena
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
              home: const LoginScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final loginBackdropFinder = find.byType(MythicBackdropScaffold);
        final loginBackdrop =
            tester.widget<MythicBackdropScaffold>(loginBackdropFinder);
        expect(
          loginBackdrop.resolvedBackgroundAsset(
            tester.element(loginBackdropFinder),
          ),
          equals(ArmSphereAssets.stageAuthWalkout),
        );

        // 3. WelcomeScreen resolves heroWelcomeGrip in Classic Arena with zero clipping
        //    (WelcomeScreen is a ConsumerStatefulWidget since POLISH-02 — it
        //    watches savedDeviceAccountsProvider — so it needs a ProviderScope).
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
              home: const WelcomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final heroFinder = find.byType(MythicAssetImage).first;
        final heroWidget = tester.widget<MythicAssetImage>(heroFinder);
        expect(
          heroWidget.resolvedAssetPath(tester.element(heroFinder)),
          equals(ArmSphereAssets.heroWelcomeGrip),
        );
      },
    );
  });

  group('MYTH-02B Settings ArenaThemeSwitcherCard Layout', () {
    for (final scale in const <double>[1.0, 1.25]) {
      testWidgets(
        'renders cleanly with zero RenderFlex overflow at 360x800 and ${scale}x text scale',
        (WidgetTester tester) async {
          await _setViewport(tester, const Size(360, 800));

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                visualThemeStoreProvider.overrideWithValue(
                  MemoryVisualThemeStore(),
                ),
                themeEntitlementsProvider.overrideWith(
                  (ref) => ThemeEntitlementsNotifier.fixed(
                    ref: ref,
                    initialState: ThemeEntitlementsState.forTesting(
                      hasForgedMythic: true,
                      cohort: 'founder_50',
                      founderNumber: 7,
                    ),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    disableAnimations: true,
                  ),
                  child: child!,
                ),
                home: const Scaffold(
                  body: SafeArea(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.all(16),
                      child: ArenaThemeSwitcherCard(),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('Arena Theme'), findsOneWidget);
          expect(find.text('Classic Arena'), findsOneWidget);
          expect(find.text('Original Titanium Luxe'), findsOneWidget);
          expect(find.text('Forged Mythic'), findsWidgets);
          expect(find.text('Warm Mythic Edition'), findsOneWidget);
          expect(
            find.textContaining('Official QR credentials'),
            findsOneWidget,
          );
        },
      );
    }
  });
}
