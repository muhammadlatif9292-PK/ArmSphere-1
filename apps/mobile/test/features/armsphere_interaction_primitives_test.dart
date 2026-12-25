import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/motion/armsphere_interaction_primitives.dart';
import 'package:mobile/core/theme/app_theme.dart';

Widget _wrap({
  required Widget child,
  ArmSphereVisualTheme theme = ArmSphereVisualTheme.forgedMythic,
  bool disableAnimations = false,
  double width = 360,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: AppTheme.themeFor(theme),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width + 32, 844),
        disableAnimations: disableAnimations,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('ArmOtpDigitInput', () {
    testWidgets(
      'accepts paste with separators, exposes semantics, and fires onCompleted once',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final controller = TextEditingController();
          addTearDown(controller.dispose);
          final completed = <String>[];

          await tester.pumpWidget(
            _wrap(
              child: ArmOtpDigitInput(
                controller: controller,
                fieldKey: const Key('test_otp_input'),
                semanticLabel: 'Enter 6-digit verification code',
                onCompleted: completed.add,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final fieldFinder = find.byKey(const Key('test_otp_input'));
          expect(fieldFinder, findsOneWidget);
          expect(
            find.bySemanticsLabel('Enter 6-digit verification code'),
            findsOneWidget,
          );

          await tester.enterText(fieldFinder, '123-456');
          await tester.pumpAndSettle();

          expect(controller.text, equals('123456'));
          expect(completed, equals(<String>['123456']));

          // Delete one digit and re-enter -> fires cleanly again
          await tester.enterText(fieldFinder, '12345');
          await tester.pumpAndSettle();
          expect(controller.text, equals('12345'));
          expect(completed.length, 1);

          await tester.enterText(fieldFinder, '123459');
          await tester.pumpAndSettle();
          expect(completed, equals(<String>['123456', '123459']));

          // Replacing one complete 6-digit code directly with another fires onCompleted
          await tester.enterText(fieldFinder, '654321');
          await tester.pumpAndSettle();
          expect(completed, equals(<String>['123456', '123459', '654321']));

          // Tapping a middle digit box snaps selection to that box
          final rect = tester.getRect(find.byType(ArmOtpDigitInput));
          await tester.tapAt(
            Offset(rect.left + rect.width * 0.42, rect.center.dy),
          );
          await tester.pumpAndSettle();
          expect(controller.selection.isCollapsed, isTrue);
          expect(controller.selection.baseOffset, inInclusiveRange(2, 4));

          // Wait past double-tap window, then double-tap the code to verify native
          // non-collapsed selection is preserved by _snapSelectionForTap.
          await tester.pump(const Duration(milliseconds: 450));
          final doubleTapPos = Offset(rect.left + 24, rect.center.dy);
          await tester.tapAt(doubleTapPos);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tapAt(doubleTapPos);
          await tester.pumpAndSettle();
          expect(controller.selection.isCollapsed, isFalse);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'renders cleanly in both themes at 320dp width and 2.0x scale with error shake',
      (tester) async {
        final controller = TextEditingController(text: '987');
        addTearDown(controller.dispose);

        for (final visualTheme in ArmSphereVisualTheme.values) {
          int shakeTrigger = 0;
          await tester.pumpWidget(
            _wrap(
              theme: visualTheme,
              width: 320,
              textScale: 2.0,
              child: ArmOtpDigitInput(
                controller: controller,
                hasError: true,
                errorTrigger: shakeTrigger,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          shakeTrigger = 1;
          await tester.pumpWidget(
            _wrap(
              theme: visualTheme,
              width: 320,
              textScale: 2.0,
              child: ArmOtpDigitInput(
                controller: controller,
                hasError: true,
                errorTrigger: shakeTrigger,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('ArmOtpResendRing', () {
    testWidgets(
      'blocks tap during real server cooldown and enables at zero with >=48dp height',
      (tester) async {
        int taps = 0;

        await tester.pumpWidget(
          _wrap(
            child: ArmOtpResendRing(
              buttonKey: const Key('test_resend_ring'),
              remainingSeconds: 45,
              totalSeconds: 60,
              hasRequestedOnce: true,
              onPressed: () => taps++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final finder = find.byKey(const Key('test_resend_ring'));
        expect(find.text('Resend available in 45s'), findsOneWidget);
        expect(tester.getSize(finder).height, greaterThanOrEqualTo(48.0));

        await tester.tap(finder);
        await tester.pump();
        expect(taps, 0);

        await tester.pumpWidget(
          _wrap(
            child: ArmOtpResendRing(
              buttonKey: const Key('test_resend_ring'),
              remainingSeconds: 0,
              totalSeconds: 60,
              hasRequestedOnce: true,
              onPressed: () => taps++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Resend WhatsApp Code'), findsOneWidget);
        await tester.tap(finder);
        await tester.pump();
        expect(taps, 1);
      },
    );
  });

  group('ArmHoldToConfirmButton', () {
    testWidgets(
      'cancels on early release, confirms after full hold, and locks against double submit',
      (tester) async {
        int confirms = 0;

        await tester.pumpWidget(
          _wrap(
            child: ArmHoldToConfirmButton(
              key: const ValueKey<String>('hold_btn'),
              label: 'HOLD TO CERTIFY RESULT',
              holdDuration: const Duration(milliseconds: 600),
              onConfirmed: () => confirms++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final center = tester.getCenter(find.byType(ArmHoldToConfirmButton));

        // Early release after 250ms -> must NOT confirm
        final early = await tester.startGesture(center);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await early.up();
        await tester.pumpAndSettle();
        expect(confirms, 0);

        // Full hold with small drift inside tolerance (12dp) -> confirms once
        final full = await tester.startGesture(center);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await full.moveBy(const Offset(12, 8));
        await tester.pump(const Duration(milliseconds: 450));
        await full.up();
        await tester.pumpAndSettle();
        expect(confirms, 1);
        expect(find.text('CONFIRMED'), findsOneWidget);

        // Second hold after confirm -> MUST stay locked (resetAfterConfirm: false)
        final second = await tester.startGesture(center);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        await second.up();
        await tester.pumpAndSettle();
        expect(confirms, 1);
      },
    );

    testWidgets(
      'cancels when finger drags outside tolerance radius',
      (tester) async {
        int confirms = 0;

        await tester.pumpWidget(
          _wrap(
            child: ArmHoldToConfirmButton(
              label: 'HOLD TO CERTIFY',
              holdDuration: const Duration(milliseconds: 500),
              dragTolerance: 24.0,
              onConfirmed: () => confirms++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final center = tester.getCenter(find.byType(ArmHoldToConfirmButton));
        final gesture = await tester.startGesture(center);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        await gesture.moveBy(const Offset(0, 120));
        await tester.pump(const Duration(milliseconds: 500));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(confirms, 0);
      },
    );

    testWidgets(
      'supports accessible tap confirm path under reduced motion',
      (tester) async {
        int accessibleConfirms = 0;

        await tester.pumpWidget(
          _wrap(
            disableAnimations: true,
            child: ArmHoldToConfirmButton(
              label: 'HOLD TO CERTIFY',
              onConfirmed: () {},
              onAccessibleConfirm: () => accessibleConfirms++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(ArmHoldToConfirmButton));
        await tester.pump();
        expect(accessibleConfirms, 1);
      },
    );

    testWidgets(
      'supports Tab focus and Enter activation when enabled, skipped when disabled',
      (tester) async {
        int accessibleConfirms = 0;

        await tester.pumpWidget(
          _wrap(
            child: ArmHoldToConfirmButton(
              label: 'HOLD TO CERTIFY',
              isEnabled: false,
              onConfirmed: () {},
              onAccessibleConfirm: () => accessibleConfirms++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(accessibleConfirms, 0);

        await tester.pumpWidget(
          _wrap(
            child: ArmHoldToConfirmButton(
              label: 'HOLD TO CERTIFY',
              isEnabled: true,
              onConfirmed: () {},
              onAccessibleConfirm: () => accessibleConfirms++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(accessibleConfirms, 1);

        // Verify web ButtonActivateIntent invokes the same confirmation path
        await tester.pumpWidget(
          _wrap(
            child: ArmHoldToConfirmButton(
              label: 'HOLD TO CERTIFY',
              isEnabled: true,
              onConfirmed: () {},
              onAccessibleConfirm: () => accessibleConfirms++,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final ctx = tester.element(
          find
              .descendant(
                of: find.byType(ArmHoldToConfirmButton),
                matching: find.byType(Semantics),
              )
              .first,
        );
        Actions.maybeInvoke(ctx, const ButtonActivateIntent());
        await tester.pump();
        expect(accessibleConfirms, 2);
      },
    );
  });

  group('ArmQrScanReticle', () {
    testWidgets(
      'renders all states without BackdropFilter and settles deterministically',
      (tester) async {
        for (final visualTheme in ArmSphereVisualTheme.values) {
          for (final state in ArmQrReticleState.values) {
            await tester.pumpWidget(
              _wrap(
                theme: visualTheme,
                child: SizedBox(
                  height: 320,
                  child: ArmQrScanReticle(
                    state: state,
                    errorTrigger: state == ArmQrReticleState.error ? 1 : 0,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.byType(BackdropFilter), findsNothing);
            expect(
              find.byKey(const ValueKey<String>('qr_reticle_locked_badge')),
              state == ArmQrReticleState.locked ? findsOneWidget : findsNothing,
            );
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });
}
