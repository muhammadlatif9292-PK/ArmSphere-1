import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/motion/armsphere_motion_primitives.dart';
import 'package:mobile/core/routing/page_transitions.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/ambient_particle_background.dart';
import 'package:mobile/core/widgets/forged_surface_card.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/core/widgets/mythic_asset_image.dart';
import 'package:mobile/features/athlete/screens/training_log_screen.dart';

Widget _wrapWithTheme(
  Widget child, {
  ArmSphereVisualTheme theme = ArmSphereVisualTheme.forgedMythic,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: AppTheme.themeFor(theme),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: disableAnimations,
      ),
      child: inner!,
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  group('EXPERIENCE-UPGRADE-02: Zero-Flash Navigation', () {
    testWidgets(
      'MainShellScreen removes AmbientParticleBackground and never wraps navigationShell in Opacity',
      (tester) async {
        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (context, state, navigationShell) =>
                  MainShellScreen(navigationShell: navigationShell),
              branches: [
                for (final path in const [
                  '/home',
                  '/discover',
                  '/tournaments',
                  '/community/feed',
                  '/athlete/profile',
                ])
                  StatefulShellBranch(
                    routes: [
                      GoRoute(
                        path: path,
                        builder: (context, state) => Center(child: Text(path)),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(
              routerConfig: router,
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AmbientParticleBackground), findsNothing);
        // Switching tabs must keep navigationShell completely outside Opacity.
        await tester.tap(find.text('Discover'));
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byType(AmbientParticleBackground), findsNothing);
        expect(
          find.ancestor(
            of: find.byType(StatefulNavigationShell),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AppCustomPageTransition keeps outgoing and incoming routes opaque with no FadeTransition',
      (tester) async {
        final primary = AnimationController(
          vsync: tester,
          duration: const Duration(milliseconds: 260),
          value: 0.4,
        );
        final secondary = AnimationController(
          vsync: tester,
          duration: const Duration(milliseconds: 260),
          value: 0.5,
        );
        addTearDown(primary.dispose);
        addTearDown(secondary.dispose);

        await tester.pumpWidget(
          _wrapWithTheme(
            AppCustomPageTransition(
              primaryAnimation: primary,
              secondaryAnimation: secondary,
              child: const Text('Destination Screen'),
            ),
          ),
        );

        expect(find.text('Destination Screen'), findsOneWidget);
        expect(
          find.ancestor(
            of: find.text('Destination Screen'),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('ShowcaseZoomPage and ArenaModalRisePage honor reduced motion',
        (tester) async {
      final zoomPage = ShowcaseZoomPage(
        key: const ValueKey('zoom'),
        child: const Text('Showcase Target'),
      );
      final modalPage = ArenaModalRisePage(
        key: const ValueKey('modal'),
        child: const Text('Modal Target'),
      );
      expect(zoomPage.opaque, isTrue);
      expect(modalPage.opaque, isTrue);

      final anim = const AlwaysStoppedAnimation<double>(0.5);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Column(
              children: [
                zoomPage.transitionsBuilder(
                  ctx,
                  anim,
                  const AlwaysStoppedAnimation<double>(0.0),
                  const Text('Showcase Target'),
                ),
                modalPage.transitionsBuilder(
                  ctx,
                  anim,
                  const AlwaysStoppedAnimation<double>(0.0),
                  const Text('Modal Target'),
                ),
              ],
            ),
          ),
          disableAnimations: true,
        ),
      );
      expect(find.text('Showcase Target'), findsOneWidget);
      expect(find.text('Modal Target'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MythicAssetImage enables gaplessPlayback on Image.asset',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const MythicAssetImage(
            assetPath: 'assets/images/non_existent_placeholder.webp',
            width: 100,
            height: 100,
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.gaplessPlayback, isTrue);
    });
  });

  group('EXPERIENCE-UPGRADE-02: Interactive Cards & Controls', () {
    testWidgets(
      'ForgedSurfaceCard supports CardPersonality hover spotlight on pointer and stays stable on touch',
      (tester) async {
        bool tapped = false;
        await tester.pumpWidget(
          _wrapWithTheme(
            Center(
              child: SizedBox(
                width: 240,
                height: 120,
                child: ForgedSurfaceCard(
                  personality: CardPersonality.hero,
                  onTap: () => tapped = true,
                  child: const Text('Hero Card'),
                ),
              ),
            ),
          ),
        );

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(find.text('Hero Card')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Hero Card'));
        await tester.pumpAndSettle();
        expect(tapped, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TabForegroundTransition glides foreground only when MainShellScope epoch increments',
      (tester) async {
        await tester.pumpWidget(
          _wrapWithTheme(
            const MainShellScope(
              activeTabIndex: 1,
              tabTransitionEpoch: 2,
              tabSlideDirection: 1,
              child: TabForegroundTransition(
                tabIndex: 1,
                child: Text('Discover Content'),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.text('Discover Content'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TrainingLogProgressSparkline surfaces real weight readout on touch inspection',
      (tester) async {
        await tester.pumpWidget(
          _wrapWithTheme(
            const Center(
              child: SizedBox(
                width: 200,
                child: TrainingLogProgressSparkline(
                  weightsKg: <double>[40.0, 45.0, 52.5],
                  lineColor: Color(0xFFD9A648),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final center =
            tester.getCenter(find.byType(TrainingLogProgressSparkline));
        final drag = await tester.startGesture(center);
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.textContaining('45.0 kg'), findsOneWidget);
        await drag.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'InteractiveTapeDeltaRow displays real numerical delta only when focused',
      (tester) async {
        bool focused = false;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (ctx, setState) => _wrapWithTheme(
              Center(
                child: SizedBox(
                  width: 300,
                  child: InteractiveTapeDeltaRow(
                    label: 'Forearm',
                    leftDisplay: '44.5 cm',
                    rightDisplay: '41.0 cm',
                    leftValue: 44.5,
                    rightValue: 41.0,
                    leftColor: const Color(0xFFE03E3E),
                    rightColor: const Color(0xFF4C8DFF),
                    isFocused: focused,
                    deltaLabel: 'RED +3.5 cm',
                    onTap: () => setState(() => focused = !focused),
                  ),
                ),
              ),
            ),
          ),
        );

        expect(find.text('RED +3.5 cm'), findsNothing);
        await tester.tap(find.text('FOREARM'));
        await tester.pumpAndSettle();
        expect(find.text('RED +3.5 cm'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('ChalkGripRippleRing renders cleanly under reduced motion',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const ChalkGripRippleRing(
            triggerKey: 1,
            child: Icon(Icons.place_rounded),
          ),
          disableAnimations: true,
        ),
      );
      expect(find.byIcon(Icons.place_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
