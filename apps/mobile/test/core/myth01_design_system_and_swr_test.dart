import 'dart:async';
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/cache/mythic_swr_cache.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/utils/reduced_motion.dart';
import 'package:mobile/core/widgets/event_status_badge.dart';
import 'package:mobile/core/widgets/forged_surface_card.dart';
import 'package:mobile/core/widgets/mythic_asset_image.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/core/widgets/mythic_shimmer_placeholder.dart';
import 'package:mobile/core/widgets/mythic_swr_banner.dart';
import 'package:mobile/core/widgets/mythic_typography.dart';

Widget _wrapWithTheme(
  Widget child, {
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: AppTheme.darkTheme,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        disableAnimations: disableAnimations,
      ),
      child: child,
    ),
  );
}

void main() {
  group('MYTH-01 Forged Mythic Slate Theme & Contrast Helpers', () {
    test('canonical tokens and compatibility aliases align without navy-blue tint', () {
      expect(AppTheme.mythicCanvas, const Color(0xFF090705));
      expect(AppTheme.voidBackground, AppTheme.mythicCanvas);
      expect(AppTheme.forgedCard, const Color(0xC7140E0A));
      expect(AppTheme.forgedDenseCard, const Color(0xE016100C));
      expect(AppTheme.forgedModalSurface, const Color(0xF5120D09));
      expect(AppTheme.warmEmber, const Color(0xFF2A180D));
      expect(AppTheme.mythicGoldLight, const Color(0xFFF2CE7E));
      expect(AppTheme.mythicGold, const Color(0xFFD4AF5A));
      expect(AppTheme.mythicGoldDeep, const Color(0xFF9E7424));
      expect(AppTheme.combatEmberCrimson, const Color(0xFFDC2626));
      expect(AppTheme.glacialSteelBlue, const Color(0xFF38BDF8));
      // Verifies P0 blocker resolution for match_detail_screen.dart references.
      expect(AppTheme.amber, const Color(0xFFF59E0B));
      expect(AppTheme.provisionalAmber, AppTheme.amber);
      // Cinematic Clarity: default backdrop uses balanced ambient compositional scrim
      const defaultScaffold = MythicBackdropScaffold(body: SizedBox.shrink());
      expect(defaultScaffold.backdropMode, MythicBackdropMode.ambient);
      expect(defaultScaffold.topScrimOpacity, closeTo(0.74, 0.01));
      expect(defaultScaffold.midScrimOpacity, closeTo(0.42, 0.01));
      expect(defaultScaffold.bottomScrimOpacity, closeTo(0.86, 0.01));
    });

    test('WCAG-AA contrast holds on obsidian canvas, composited smoked-glass card, and modal surfaces', () {
      final compositedCard =
          Color.alphaBlend(AppTheme.forgedCard, AppTheme.mythicCanvas);
      final compositedNav =
          Color.alphaBlend(AppTheme.forgedNavCapsule, AppTheme.mythicCanvas);
      expect(
        AppTheme.meetsWcagAa(AppTheme.textPure, AppTheme.mythicCanvas),
        isTrue,
      );
      expect(
        AppTheme.meetsWcagAa(AppTheme.textPrimary, compositedCard),
        isTrue,
      );
      expect(
        AppTheme.meetsWcagAa(AppTheme.textSecondary, compositedCard),
        isTrue,
      );
      expect(
        AppTheme.meetsWcagAa(AppTheme.mythicGoldLight, compositedCard),
        isTrue,
      );
      expect(
        AppTheme.meetsWcagAa(AppTheme.mythicGold, AppTheme.mythicCanvas),
        isTrue,
      );
      expect(
        AppTheme.meetsWcagAa(AppTheme.forgedNavActiveIcon, compositedNav),
        isTrue,
      );
      expect(
        AppTheme.meetsWcagAa(AppTheme.emerald, compositedCard),
        isTrue,
      );
      expect(
        AppTheme.meetsWcagAa(AppTheme.amber, compositedCard),
        isTrue,
      );
      expect(
        AppTheme.contrastRatio(AppTheme.textPure, AppTheme.mythicCanvas),
        greaterThan(15.0),
      );
    });
  });

  group('MYTH-01 Asset-Safe Image & Backdrop Fallback', () {
    testWidgets('MythicAssetImage renders gradient fallback for null and empty paths',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const Scaffold(
            body: Column(
              children: [
                MythicAssetImage(assetPath: null, width: 120, height: 80),
                MythicAssetImage(assetPath: '   ', width: 120, height: 80),
              ],
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('mythic_asset_gradient_fallback')),
        findsNWidgets(2),
      );
    });

    testWidgets('MythicBackdropScaffold falls back gracefully when .webp asset is absent and uses zero BackdropFilter',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          // Probe with a slot path that is intentionally NOT shipped so the
          // obsidian-ember gradient fallback ladder is exercised for real.
          const MythicBackdropScaffold(
            backgroundAsset: 'assets/mythic/absent_probe_slot.webp',
            enableEmberVignette: true,
            appBar: MythicAppBar(
              title: 'Athlete Arena',
              subtitle: 'Right Arm Active',
            ),
            body: Center(child: Text('Arena Ready')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Athlete Arena'), findsOneWidget);
      expect(find.text('Right Arm Active'), findsOneWidget);
      expect(find.text('Arena Ready'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('mythic_backdrop_scrim')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('mythic_ember_vignette')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('mythic_asset_gradient_fallback')),
        findsOneWidget,
      );
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('MythicAppBar renders harmonized matte AppBar with zero BackdropFilter',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const Scaffold(
            appBar: MythicAppBar(
              title: 'Discover',
              subtitle: 'Verified Events',
            ),
            body: SizedBox.shrink(),
          ),
        ),
      );

      expect(find.text('Discover'), findsOneWidget);
      expect(find.text('Verified Events'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('MYTH-01 Typography, ForgedSurfaceCard & Coordinated Shimmer', () {
    testWidgets('TabularMetricText applies FontFeature.tabularFigures without duplicating',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const Scaffold(
            body: Column(
              children: [
                TabularMetricText('1,842'),
                TabularMetricText(
                  '3-0',
                  style: TextStyle(
                    fontSize: 18,
                    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final firstText = tester.widget<Text>(find.text('1,842'));
      expect(
        firstText.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );

      final secondText = tester.widget<Text>(find.text('3-0'));
      expect(
        secondText.style?.fontFeatures
            ?.where((f) => f == const FontFeature.tabularFigures())
            .length,
        1,
      );
    });

    testWidgets('StaticSafeNameText renders full two-line static names with ellipsis and no marquee',
        (tester) async {
      const longName =
          'Devon "No Limits" Larratt Championship Invitational Heavyweight Division';
      await tester.pumpWidget(
        _wrapWithTheme(
          const Scaffold(
            body: SizedBox(
              width: 180,
              child: StaticSafeNameText(longName),
            ),
          ),
        ),
      );

      final nameText = tester.widget<Text>(find.text(longName));
      expect(nameText.maxLines, 2);
      expect(nameText.softWrap, isTrue);
      expect(nameText.overflow, TextOverflow.ellipsis);
      expect(find.byType(SingleChildScrollView), findsNothing);
    });

    testWidgets('ForgedSurfaceCard renders matte card, edge accent, and handles tap',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrapWithTheme(
          Scaffold(
            body: ForgedSurfaceCard(
              edgeAccentColor: AppTheme.emerald,
              semanticLabel: 'Verified Athlete Card',
              onTap: () => tapped = true,
              child: const Text('Forged Card Content'),
            ),
          ),
        ),
      );

      expect(find.text('Forged Card Content'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      await tester.tap(find.text('Forged Card Content'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });

    testWidgets('MythicShimmerScope coordinates multiple placeholders and honors ReducedMotion',
        (tester) async {
      // Standard motion: animated shimmer scope shares one coordinator.
      await tester.pumpWidget(
        _wrapWithTheme(
          const Scaffold(
            body: MythicShimmerScope(
              child: Column(
                children: [
                  MythicShimmerPlaceholder.card(height: 80),
                  SizedBox(height: 8),
                  MythicShimmerPlaceholder.line(width: 120),
                  SizedBox(height: 8),
                  MythicShimmerPlaceholder.avatar(size: 40),
                ],
              ),
            ),
          ),
          disableAnimations: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(MythicShimmerPlaceholder), findsNWidgets(3));
      expect(tester.takeException(), isNull);

      // Reduced motion: static matte obsidian fallback with zero shimmer AnimatedBuilder.
      await tester.pumpWidget(
        _wrapWithTheme(
          const Scaffold(
            body: MythicShimmerScope(
              child: Column(
                children: [
                  MythicShimmerPlaceholder.card(height: 80),
                  MythicShimmerPlaceholder.line(width: 120),
                ],
              ),
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pump();

      final ctx = tester.element(find.byType(MythicShimmerScope));
      expect(ReducedMotion.isReduced(ctx), isTrue);
      expect(
        ReducedMotion.duration(ctx, const Duration(milliseconds: 300)),
        Duration.zero,
      );
      // Zero shimmer AnimatedBuilders inside the coordinated scope. (The finder
      // is scoped because MaterialApp's own route machinery may legally host
      // its own AnimatedBuilder outside the shimmer subtree.)
      expect(
        find.descendant(
          of: find.byType(MythicShimmerScope),
          matching: find.byType(AnimatedBuilder),
        ),
        findsNothing,
      );
    });
  });

  group('MYTH-01 EventStatusBadge Truthful Backend Enum Mapping', () {
    test('maps every backend status truthfully without false registration claims', () {
      expect(resolveEventStatusStyle('DRAFT').canonicalKey, 'DRAFT');
      expect(resolveEventStatusStyle('DRAFT').label, 'DRAFT');

      // PUBLISHED without registrationOpen flag stays truthfully PUBLISHED.
      final published = resolveEventStatusStyle('PUBLISHED');
      expect(published.canonicalKey, 'PUBLISHED');
      expect(published.label, 'PUBLISHED');

      // PUBLISHED with explicit registrationOpen flags disambiguates cleanly.
      expect(
        resolveEventStatusStyle('PUBLISHED', registrationOpen: true).label,
        'REGISTRATION OPEN',
      );
      expect(
        resolveEventStatusStyle('PUBLISHED', registrationOpen: false).label,
        'REGISTRATION CLOSED',
      );

      expect(
        resolveEventStatusStyle('REGISTRATION_OPEN').label,
        'REGISTRATION OPEN',
      );
      expect(
        resolveEventStatusStyle('REGISTRATION_CLOSED').label,
        'REGISTRATION CLOSED',
      );
      expect(
        resolveEventStatusStyle('WEIGH_IN').label,
        'WEIGH-IN OPEN',
      );

      final ongoing = resolveEventStatusStyle('ONGOING');
      expect(ongoing.canonicalKey, 'LIVE');
      expect(ongoing.label, 'LIVE NOW');
      expect(ongoing.isLive, isTrue);

      expect(resolveEventStatusStyle('COMPLETED').label, 'COMPLETED');
      expect(resolveEventStatusStyle('CANCELLED').label, 'CANCELLED');
    });

    testWidgets('EventStatusBadge renders truthful status text', (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const Scaffold(
            body: Column(
              children: [
                EventStatusBadge(status: 'PUBLISHED'),
                EventStatusBadge(status: 'PUBLISHED', registrationOpen: false),
                EventStatusBadge(status: 'DRAFT'),
              ],
            ),
          ),
        ),
      );

      expect(find.text('PUBLISHED'), findsOneWidget);
      expect(find.text('REGISTRATION CLOSED'), findsOneWidget);
      expect(find.text('DRAFT'), findsOneWidget);
    });
  });

  group('MYTH-01 Account-Scoped Cache-First SWR Core', () {
    test('full SWR lifecycle: initial shimmer -> cached -> background refresh -> non-destructive error -> retry -> fresh', () async {
      final store = MythicSwrStore(memoryBacking: <String, SwrCacheRecord>{});
      var callCount = 0;
      var shouldFail = false;

      final controller = MythicSwrController<Map<String, dynamic>>(
        store: store,
        userScope: 'athlete_1',
        cacheKey: MythicSwrKeys.arenaProfile('athlete_1'),
        fetcher: () async {
          callCount++;
          if (shouldFail) {
            throw Exception('Network timeout');
          }
          return <String, dynamic>{
            'elo': 1500 + (callCount * 25),
            'version': callCount,
          };
        },
      );

      // 1. Initial empty state shows shimmer only when no cache exists.
      expect(controller.state.showInitialShimmer, isTrue);
      expect(controller.state.hasData, isFalse);

      // 2. First load populates cache.
      await controller.load();
      expect(controller.state.status, SwrStatus.cached);
      expect(controller.state.hasData, isTrue);
      expect(controller.state.data!['elo'], 1525);
      expect(controller.state.showInitialShimmer, isFalse);

      // 3. Revisit constructs a new controller and hydrates cache synchronously!
      final revisitCompleter = Completer<Map<String, dynamic>>();
      final revisitController = MythicSwrController<Map<String, dynamic>>(
        store: store,
        userScope: 'athlete_1',
        cacheKey: MythicSwrKeys.arenaProfile('athlete_1'),
        fetcher: () => revisitCompleter.future,
      );
      expect(revisitController.state.hasData, isTrue);
      expect(revisitController.state.showInitialShimmer, isFalse);
      expect(revisitController.state.data!['elo'], 1525);

      // Trigger background refresh: retains cached data while status is refreshing.
      final refreshFuture = revisitController.load();
      expect(revisitController.state.isRefreshingInBackground, isTrue);
      expect(revisitController.state.data!['elo'], 1525);

      revisitCompleter.complete(<String, dynamic>{'elo': 1560, 'version': 2});
      await refreshFuture;
      expect(revisitController.state.status, SwrStatus.cached);
      expect(revisitController.state.data!['elo'], 1560);

      // 4. Refresh failure retains cached data (non-destructive error).
      shouldFail = true;
      await controller.load();
      expect(controller.state.status, SwrStatus.error);
      expect(controller.state.hasNonDestructiveError, isTrue);
      expect(controller.state.hasFatalError, isFalse);
      expect(controller.state.data!['elo'], 1525);

      // 5. Explicit retry recovers and updates cached data.
      shouldFail = false;
      await controller.retry();
      expect(controller.state.status, SwrStatus.cached);
      expect(controller.state.hasNonDestructiveError, isFalse);
      expect(controller.state.data!['elo'], 1575);

      controller.dispose();
      revisitController.dispose();
    });

    test('strict user isolation and logout cache clearing prevent cross-account leakage', () async {
      final store = MythicSwrStore(memoryBacking: <String, SwrCacheRecord>{});

      await store.writeRaw(
        'user_alpha',
        MythicSwrKeys.inboxConversations,
        <Map<String, dynamic>>[
          {'id': 'conv_1', 'secret': 'alpha_private'},
        ],
      );

      // User B must never see User A's cached inbox or private credentials.
      expect(
        store.readRaw('user_beta', MythicSwrKeys.inboxConversations),
        isNull,
      );
      expect(
        store.readRaw('anon', MythicSwrKeys.inboxConversations),
        isNull,
      );
      expect(
        store.readRaw('user_alpha', MythicSwrKeys.inboxConversations),
        isNotNull,
      );

      // Logout clears all user-scoped SWR records immediately.
      await store.clearAll();
      expect(
        store.readRaw('user_alpha', MythicSwrKeys.inboxConversations),
        isNull,
      );
    });

    test('Leaderboard caches Right and Left arm independently without clobbering', () async {
      final store = MythicSwrStore(memoryBacking: <String, SwrCacheRecord>{});
      final rightKey = MythicSwrKeys.leaderboard(arm: 'RIGHT', province: 'Ontario');
      final leftKey = MythicSwrKeys.leaderboard(arm: 'LEFT', province: 'Ontario');

      expect(rightKey, isNot(equals(leftKey)));

      await store.writeRaw('athlete_1', rightKey, <Map<String, dynamic>>[
        {'athlete': 'Right Specialist', 'elo': 1920},
      ]);
      await store.writeRaw('athlete_1', leftKey, <Map<String, dynamic>>[
        {'athlete': 'Left Specialist', 'elo': 1840},
      ]);

      final cachedRight = store.readRaw('athlete_1', rightKey);
      final cachedLeft = store.readRaw('athlete_1', leftKey);

      expect((cachedRight!.payload as List).first['athlete'], 'Right Specialist');
      expect((cachedLeft!.payload as List).first['athlete'], 'Left Specialist');

      // Invalidating Right arm preserves Left arm cache cleanly.
      await store.invalidateKey('athlete_1', rightKey);
      expect(store.readRaw('athlete_1', rightKey), isNull);
      expect(store.readRaw('athlete_1', leftKey), isNotNull);
    });

    testWidgets('MythicSwrStatusBanner renders non-blocking refreshing indicator and non-destructive retry banner',
        (tester) async {
      var retried = false;

      // Refreshing state
      await tester.pumpWidget(
        _wrapWithTheme(
          Scaffold(
            body: MythicSwrStatusBanner(
              meta: const SwrSurfaceMeta(isRefreshing: true),
              onRetry: () => retried = true,
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('mythic_swr_refreshing_banner')),
        findsOneWidget,
      );
      expect(find.text('Refreshing latest data…'), findsOneWidget);

      // Non-destructive error state with Retry action
      await tester.pumpWidget(
        _wrapWithTheme(
          Scaffold(
            body: MythicSwrStatusBanner(
              meta: SwrSurfaceMeta(
                isRefreshing: false,
                staleError: Exception('Offline'),
              ),
              onRetry: () => retried = true,
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('mythic_swr_stale_error_banner')),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(retried, isTrue);
    });
  });
}
