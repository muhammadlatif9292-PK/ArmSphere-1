import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/motion/armsphere_glass_reflection.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/forged_surface_card.dart';
import 'package:mobile/features/tournament/widgets/full_interactive_bracket_modal.dart';

void main() {
  group('GlassReflectionPainter & ForgedSurfaceCard hover', () {
    testWidgets(
      'renders reflective glass sheen on pointer hover with zero BackdropFilter in both themes',
      (tester) async {
        for (final visualTheme in ArmSphereVisualTheme.values) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeFor(visualTheme),
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 260,
                    height: 120,
                    child: ForgedSurfaceCard(
                      onTap: () {},
                      child: const Center(child: Text('Glass Card')),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final gesture =
              await tester.createGesture(kind: PointerDeviceKind.mouse);
          await gesture.addPointer(location: Offset.zero);

          final center = tester.getCenter(find.byType(ForgedSurfaceCard));
          await gesture.moveTo(center + const Offset(2, 2));
          await gesture.moveTo(center + const Offset(8, 0));
          await tester.pumpAndSettle();

          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is CustomPaint && w.painter is GlassReflectionPainter,
            ),
            findsOneWidget,
          );
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);
          await gesture.removePointer();
          await tester.pump();
        }
      },
    );
  });

  group('FullInteractiveBracketModal zoom controls', () {
    testWidgets(
      'double-tapping zooms in, shows reset pill, and tapping reset returns to 100%',
      (tester) async {
        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const Scaffold(
              body: FullInteractiveBracketModal(
                tournament: <String, dynamic>{'division': '85kg Right Arm'},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final resetFinder =
            find.byKey(const ValueKey<String>('bracket_zoom_reset_btn'));
        expect(resetFinder, findsNothing);

        final viewerCenter =
            tester.getCenter(find.byType(InteractiveViewer));
        await tester.tapAt(viewerCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(viewerCenter);
        await tester.pumpAndSettle();

        expect(resetFinder, findsOneWidget);
        expect(find.text('180% • RESET'), findsOneWidget);

        await tester.tap(resetFinder);
        await tester.pumpAndSettle();
        expect(resetFinder, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
