import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/motion/armsphere_motion.dart';
import 'package:mobile/core/motion/armsphere_motion_primitives.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/athlete/screens/training_log_screen.dart';

Widget _wrapWithTheme(
  Widget child, {
  bool forgedMythic = true,
  bool disableAnimations = false,
}) {
  final ThemeData base = AppTheme.themeFor(
    forgedMythic
        ? ArmSphereVisualTheme.forgedMythic
        : ArmSphereVisualTheme.classicArena,
  );
  return MaterialApp(
    theme: base,
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  group('ArmSphereMotion tokens & dual-theme material', () {
    test('clampPointerMagnet strictly caps pointer shift within <= 3.5px', () {
      expect(
        ArmSphereMotion.clampPointerMagnet(const Offset(40, -50)),
        const Offset(3.5, -3.5),
      );
      expect(
        ArmSphereMotion.clampPointerMagnet(const Offset(1.2, -2.1)),
        const Offset(1.2, -2.1),
      );
      expect(
        ArmSphereMotion.clampPointerMagnet(const Offset(10, 10), maxShift: 8.0),
        const Offset(4.0, 4.0),
      );
    });

    test('Classic Arena and Forged Mythic resolve distinct motion materials', () {
      final classicTokens = AppTheme.themeFor(ArmSphereVisualTheme.classicArena)
          .extension<ArmSphereThemeTokens>()!;
      final mythicTokens = AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic)
          .extension<ArmSphereThemeTokens>()!;

      final classic = ArmSphereMotionMaterial.fromTokens(classicTokens);
      final mythic = ArmSphereMotionMaterial.fromTokens(mythicTokens);

      expect(classic.specularHighlight, isNot(equals(mythic.specularHighlight)));
      expect(classic.touchLightWell, isNot(equals(mythic.touchLightWell)));
      expect(classic.chalkMistColor, isNot(equals(mythic.chalkMistColor)));
      expect(classic.activeHighlight, isNot(equals(mythic.activeHighlight)));
    });
  });

  group('StrapCinchToggle', () {
    testWidgets('selects tapped option and honors reduced motion', (tester) async {
      String current = 'RIGHT';
      await tester.pumpWidget(
        _wrapWithTheme(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 280,
              child: StrapCinchToggle<String>(
                items: const ['RIGHT', 'LEFT'],
                selected: current,
                labelBuilder: (s) => '$s ARM',
                onChanged: (next) => setState(() => current = next),
              ),
            ),
          ),
          disableAnimations: true,
        ),
      );

      expect(find.text('RIGHT ARM'), findsOneWidget);
      expect(find.text('LEFT ARM'), findsOneWidget);

      await tester.tap(find.text('LEFT ARM'));
      await tester.pumpAndSettle();

      expect(current, 'LEFT');
    });
  });

  group('BiomechanicalPrimaryButton', () {
    testWidgets('renders idle, loading, success, and error states cleanly',
        (tester) async {
      int taps = 0;
      await tester.pumpWidget(
        _wrapWithTheme(
          SizedBox(
            width: 240,
            child: BiomechanicalPrimaryButton(
              label: 'CONFIRM BOUT',
              onPressed: () => taps++,
            ),
          ),
        ),
      );

      expect(find.text('CONFIRM BOUT'), findsOneWidget);
      await tester.tap(find.text('CONFIRM BOUT'));
      await tester.pumpAndSettle();
      expect(taps, 1);

      await tester.pumpWidget(
        _wrapWithTheme(
          const SizedBox(
            width: 240,
            child: BiomechanicalPrimaryButton(
              label: 'CONFIRM BOUT',
              state: ActionButtonState.loading,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('bio_btn_loading')), findsOneWidget);

      await tester.pumpWidget(
        _wrapWithTheme(
          const SizedBox(
            width: 240,
            child: BiomechanicalPrimaryButton(
              label: 'CONFIRM BOUT',
              state: ActionButtonState.success,
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('bio_btn_success')), findsOneWidget);

      await tester.pumpWidget(
        _wrapWithTheme(
          const SizedBox(
            width: 240,
            child: BiomechanicalPrimaryButton(
              label: 'TRY AGAIN',
              state: ActionButtonState.error,
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pump();
      expect(find.text('TRY AGAIN'), findsOneWidget);
    });

    testWidgets(
      'supports Tab focus and Enter keyboard activation only when interactive',
      (tester) async {
        int taps = 0;

        await tester.pumpWidget(
          _wrapWithTheme(
            SizedBox(
              width: 240,
              child: BiomechanicalPrimaryButton(
                label: 'SUBMIT',
                onPressed: () => taps++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(taps, 1);

        // Keyboard Enter must NOT fire while in success state
        await tester.pumpWidget(
          _wrapWithTheme(
            SizedBox(
              width: 240,
              child: BiomechanicalPrimaryButton(
                label: 'SUBMIT',
                state: ActionButtonState.success,
                onPressed: () => taps++,
              ),
            ),
            disableAnimations: true,
          ),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(taps, 1);
      },
    );

    testWidgets(
      'blocks taps in loading and success states to prevent double submission',
      (tester) async {
        int taps = 0;

        await tester.pumpWidget(
          _wrapWithTheme(
            SizedBox(
              width: 240,
              child: BiomechanicalPrimaryButton(
                label: 'SUBMIT',
                state: ActionButtonState.loading,
                onPressed: () => taps++,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byType(BiomechanicalPrimaryButton));
        await tester.pump();
        expect(taps, 0);

        await tester.pumpWidget(
          _wrapWithTheme(
            SizedBox(
              width: 240,
              child: BiomechanicalPrimaryButton(
                label: 'SUBMIT',
                state: ActionButtonState.success,
                onPressed: () => taps++,
              ),
            ),
            disableAnimations: true,
          ),
        );
        await tester.pump();
        await tester.tap(find.byType(BiomechanicalPrimaryButton));
        await tester.pump();
        expect(taps, 0);

        await tester.pumpWidget(
          _wrapWithTheme(
            SizedBox(
              width: 240,
              child: BiomechanicalPrimaryButton(
                label: 'RETRY',
                state: ActionButtonState.error,
                onPressed: () => taps++,
              ),
            ),
            disableAnimations: true,
          ),
        );
        await tester.pump();
        await tester.tap(find.text('RETRY'));
        await tester.pump();
        expect(taps, 1);
      },
    );

    testWidgets('ignores touch pointer events for magnetic offset',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const SizedBox(
            width: 240,
            child: BiomechanicalPrimaryButton(
              label: 'SUBMIT',
              enablePointerMagnetism: true,
            ),
          ),
        ),
      );
      final gesture =
          await tester.createGesture(kind: PointerDeviceKind.touch);
      await gesture.down(tester.getCenter(find.text('SUBMIT')));
      await gesture.moveBy(const Offset(24, 12));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('SUBMIT'), findsOneWidget);
    });
  });

  group('Design-system motion primitives', () {
    testWidgets('ChalkTraceDivider, WaxSealAuthorityStamp, BrushedChalkMistRelease, HydraulicAccordion render safely under reduced motion',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChalkTraceDivider(thickness: 1.0),
              WaxSealAuthorityStamp(child: Icon(Icons.verified_rounded)),
              BrushedChalkMistRelease(triggerKey: 1),
              HydraulicAccordion(
                isExpanded: true,
                child: Text('Rule section body'),
              ),
              PinLineScrollRail(progress: 0.6, milestones: 5),
              PronationAxisRoll(isRightArm: false, child: Text('1420')),
              TabularRollText('1420 ELO'),
            ],
          ),
          forgedMythic: false,
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
      expect(find.text('Rule section body'), findsOneWidget);
      expect(find.text('1420 ELO'), findsOneWidget);
    });

    testWidgets('ReceiptSealCopyButton triggers copy, notifies onCopiedChanged, and morphs icon to check',
        (tester) async {
      bool copied = false;
      final List<bool> states = <bool>[];
      await tester.pumpWidget(
        _wrapWithTheme(
          ReceiptSealCopyButton(
            onCopy: () => copied = true,
            onCopiedChanged: states.add,
            tooltip: 'Copy IBAN',
          ),
          disableAnimations: true,
        ),
      );

      expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(copied, isTrue);
      expect(states, <bool>[true]);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1500));
      expect(states, <bool>[true, false]);
      expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
    });

    test('WaxSealAuthorityStamp and GripLockCrestAnimation default to silent playHaptic=false', () {
      const stamp = WaxSealAuthorityStamp(child: SizedBox.shrink());
      const crest = GripLockCrestAnimation(child: SizedBox.shrink());
      expect(stamp.playHaptic, isFalse);
      expect(crest.playHaptic, isFalse);
    });

    testWidgets('PronationAxisRoll uses lateral translation without Y-axis rotation',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const PronationAxisRoll(
            isRightArm: true,
            child: Text('RIGHT 1450'),
          ),
        ),
      );
      await tester.pump();

      final transforms = tester.widgetList<Transform>(find.byType(Transform)).toList();
      final bool hasYRotation = transforms.any((t) => t.transform.entry(0, 2) != 0.0);
      expect(hasYRotation, isFalse);
      expect(find.text('RIGHT 1450'), findsOneWidget);

      await tester.pumpWidget(
        _wrapWithTheme(
          const PronationAxisRoll(
            isRightArm: false,
            child: Text('LEFT 1390'),
          ),
        ),
      );
      await tester.pump();
      final nextTransforms = tester.widgetList<Transform>(find.byType(Transform)).toList();
      final double dx = nextTransforms
          .map((t) => t.transform.getTranslation().x)
          .firstWhere((x) => x != 0.0, orElse: () => 0.0);
      expect(dx, lessThan(0.0));
      await tester.pumpAndSettle();
      expect(find.text('LEFT 1390'), findsOneWidget);
    });
  });

  group('TrainingLogProgressSparkline', () {
    testWidgets('returns SizedBox.shrink when fewer than 2 records exist',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const TrainingLogProgressSparkline(
            weightsKg: [42.0],
            lineColor: Color(0xFFD4AF5A),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(TrainingLogProgressSparkline),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
    });

    testWidgets('draws sparkline when 2 or more records exist', (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const SizedBox(
            width: 200,
            child: TrainingLogProgressSparkline(
              weightsKg: [42.0, 45.0, 48.5],
              lineColor: Color(0xFFD4AF5A),
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(TrainingLogProgressSparkline),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );
    });
  });
}
