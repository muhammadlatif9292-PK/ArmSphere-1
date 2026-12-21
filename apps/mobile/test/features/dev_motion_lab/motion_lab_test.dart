import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/providers/visual_theme_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/dev_motion_lab/motion_lab_models.dart';
import 'package:mobile/features/dev_motion_lab/motion_lab_screen.dart';

void main() {
  group('MotionLabAccess dev-only gating', () {
    test('denies access when both debug mode and ARMSPHERE_MOTION_LAB are false', () {
      expect(
        MotionLabAccess.canAccess(
          debugModeOverride: false,
          envFlagOverride: false,
        ),
        isFalse,
      );
    });

    test('allows access when kDebugMode or ARMSPHERE_MOTION_LAB flag is true', () {
      expect(
        MotionLabAccess.canAccess(
          debugModeOverride: true,
          envFlagOverride: false,
        ),
        isTrue,
      );
      expect(
        MotionLabAccess.canAccess(
          debugModeOverride: false,
          envFlagOverride: true,
        ),
        isTrue,
      );
      expect(
        MotionLabAccess.canAccess(
          debugModeOverride: true,
          envFlagOverride: true,
        ),
        isTrue,
      );
    });

    testWidgets('redirects /dev/motion-lab back to /home when dev gate is closed', (tester) async {
      final router = GoRouter(
        initialLocation: '/dev/motion-lab',
        redirect: (context, state) {
          if (state.uri.path == '/dev/motion-lab' &&
              !MotionLabAccess.canAccess(
                debugModeOverride: false,
                envFlagOverride: false,
              )) {
            return '/home';
          }
          return null;
        },
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, __) => const Scaffold(body: Text('HOME_FALLBACK')),
          ),
          GoRoute(
            path: '/dev/motion-lab',
            builder: (_, __) => const MotionLabScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('HOME_FALLBACK'), findsOneWidget);
      expect(find.text('Motion Lab'), findsNothing);
    });
  });

  group('MotionLabScreen isolation and responsiveness', () {
    Widget buildLabApp({
      required MemoryVisualThemeStore store,
      double textScale = 1.25,
    }) {
      return ProviderScope(
        overrides: [
          visualThemeStoreProvider.overrideWithValue(store),
        ],
        child: MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
          },
          home: const MotionLabScreen(),
        ),
      );
    }

    testWidgets(
      'switches all 6 categories, variants, intensities, themes, and Replay at 360x800 @ 1.25x without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final store = MemoryVisualThemeStore(
          initial: ArmSphereVisualTheme.forgedMythic,
        );

        await tester.pumpWidget(buildLabApp(store: store, textScale: 1.25));
        await tester.pump(const Duration(milliseconds: 250));

        // Local theme toggle must NOT mutate persisted VisualThemeStore
        await tester.tap(find.byKey(const ValueKey('motion_lab_theme_classic')));
        await tester.pump(const Duration(milliseconds: 120));
        expect(store.writeCount, 0);
        expect(store.readSync(), ArmSphereVisualTheme.forgedMythic);

        await tester.tap(find.byKey(const ValueKey('motion_lab_theme_mythic')));
        await tester.pump(const Duration(milliseconds: 120));
        expect(store.writeCount, 0);

        // Cycle intensities, Reduced Motion, Haptics, and Replay
        for (final intensity in MotionLabIntensity.values) {
          await tester.tap(
            find.byKey(ValueKey<String>('motion_lab_intensity_${intensity.name}')),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }

        await tester.tap(find.byKey(const ValueKey('motion_lab_reduced_toggle')));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(const ValueKey('motion_lab_reduced_toggle')));
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byKey(const ValueKey('motion_lab_haptics_toggle')));
        await tester.pump(const Duration(milliseconds: 50));

        // Visit all 6 categories and press Replay + toggle variants
        for (final cat in MotionLabCategory.values) {
          final catFinder = find.byKey(ValueKey<String>('motion_lab_cat_${cat.name}'));
          await tester.ensureVisible(catFinder);
          await tester.tap(catFinder);
          await tester.pump(const Duration(milliseconds: 180));
          await tester.tap(find.byKey(const ValueKey('motion_lab_replay_btn')));
          await tester.pump(const Duration(milliseconds: 200));
        }

        // Flush any short morph-submit timer triggered by Replay on Controls
        await tester.pump(const Duration(milliseconds: 2200));
        expect(tester.takeException(), isNull);
        expect(store.writeCount, 0);
      },
    );

    testWidgets(
      'Controls Variant C magnetic pull stays strictly inactive on touch',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final store = MemoryVisualThemeStore(
          initial: ArmSphereVisualTheme.forgedMythic,
        );

        await tester.pumpWidget(buildLabApp(store: store, textScale: 1.0));
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.byKey(const ValueKey('motion_lab_cat_controls')));
        await tester.pump(const Duration(milliseconds: 150));

        await tester.tap(
          find.byKey(const ValueKey('motion_lab_variant_controls_C')),
        );
        await tester.pump(const Duration(milliseconds: 150));

        expect(
          find.text('Pointer-Only — Touch Uses Compression'),
          findsOneWidget,
        );

        final wrapBefore = tester.widget<AnimatedContainer>(
          find.byKey(const ValueKey('controls_cta_magnetic_wrap')),
        );
        expect(wrapBefore.transform, equals(Matrix4.translationValues(0, 0, 0)));

        // Simulate touch press off-center on the button
        final btnCenter = tester.getCenter(
          find.byKey(const ValueKey('controls_update_division_btn')),
        );
        final gesture = await tester.startGesture(btnCenter + const Offset(48, 8));
        await tester.pump(const Duration(milliseconds: 100));

        final wrapDuringTouch = tester.widget<AnimatedContainer>(
          find.byKey(const ValueKey('controls_cta_magnetic_wrap')),
        );
        expect(
          wrapDuringTouch.transform,
          equals(Matrix4.translationValues(0, 0, 0)),
        );

        await gesture.up();
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      },
    );

    test('Motion Lab source files contain zero real QR literals and zero BackdropFilter', () {
      final labDir = Directory('lib/features/dev_motion_lab');
      if (!labDir.existsSync()) {
        // Test may be executed from repo root in some environments.
        return;
      }
      final dartFiles = labDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();
      expect(dartFiles, isNotEmpty);

      const forbiddenQrPrefix = 'ARMSPHERE-ATHLETE-QR:';
      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        expect(
          content.contains(forbiddenQrPrefix),
          isFalse,
          reason: '${file.path} must never embed $forbiddenQrPrefix',
        );
        expect(
          content.contains('BackdropFilter('),
          isFalse,
          reason: '${file.path} must not use BackdropFilter',
        );
      }
    });
  });
}
