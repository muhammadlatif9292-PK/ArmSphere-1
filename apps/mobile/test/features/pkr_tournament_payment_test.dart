import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/athlete/widgets/next_competition_card.dart';
import 'package:mobile/features/notifications/screens/notification_screens.dart';
import 'package:mobile/features/tournament/screens/tournament_screens.dart';
import 'package:mobile/features/tournament/widgets/pkr_payment_widgets.dart';
import 'package:mobile/features/verification/widgets/verification_status_widgets.dart';

void main() {
  group('PKR Manual Tournament Payment — Pure State & Truthfulness Helpers', () {
    test('formatPkrAmount and normalizePkrReferenceClient behave deterministically', () {
      expect(formatPkrAmount(0), 'FREE');
      expect(formatPkrAmount(1500), 'PKR 1,500');
      expect(formatPkrAmount(25000), 'PKR 25,000');
      expect(normalizePkrReferenceClient(' tid-9845 1234 '), 'TID98451234');
    });

    test('resolveRegistrationPaymentState never marks pending/rejected/awaiting as weigh-in cleared', () {
      final awaiting = resolveRegistrationPaymentState({
        'status': 'PENDING_PAYMENT',
        'paymentStatus': 'AWAITING_SUBMISSION',
        'paymentAmountPkr': 2500,
      });
      expect(awaiting.status, PkrPaymentUiStatus.awaitingSubmission);
      expect(awaiting.isWeighInCleared, isFalse);
      expect(awaiting.chipLabel, 'PAYMENT REQUIRED • PKR 2,500');

      final pendingReview = resolveRegistrationPaymentState({
        'status': 'PENDING_PAYMENT',
        'paymentStatus': 'PENDING_VERIFICATION',
        'paymentAmountPkr': 2500,
      });
      expect(pendingReview.status, PkrPaymentUiStatus.pendingVerification);
      expect(pendingReview.isWeighInCleared, isFalse);
      expect(pendingReview.chipLabel, 'PAYMENT UNDER REVIEW');

      final rejected = resolveRegistrationPaymentState({
        'status': 'PENDING_PAYMENT',
        'paymentStatus': 'REJECTED',
        'paymentAmountPkr': 2500,
        'paymentRejectionReason': 'Blurry receipt image',
      });
      expect(rejected.status, PkrPaymentUiStatus.rejected);
      expect(rejected.isWeighInCleared, isFalse);
      expect(rejected.chipLabel, 'PAYMENT REJECTED — RESUBMIT');
      expect(rejected.rejectionReason, 'Blurry receipt image');

      final cashDue = resolveRegistrationPaymentState({
        'status': 'PENDING_PAYMENT',
        'paymentStatus': 'CASH_DUE_AT_VENUE',
        'paymentAmountPkr': 2500,
      });
      expect(cashDue.status, PkrPaymentUiStatus.cashDueAtVenue);
      expect(cashDue.isWeighInCleared, isTrue);
      expect(cashDue.isPaidConfirmed, isFalse);
      expect(cashDue.chipLabel, 'CASH DUE AT VENUE • PKR 2,500');

      final verified = resolveRegistrationPaymentState({
        'status': 'APPROVED',
        'paymentStatus': 'VERIFIED',
        'paymentAmountPkr': 2500,
        'paymentConfirmedByOrganizer': true,
      });
      expect(verified.status, PkrPaymentUiStatus.verified);
      expect(verified.isWeighInCleared, isTrue);
      expect(verified.isPaidConfirmed, isTrue);
      expect(verified.chipLabel, 'PAID & CONFIRMED');

      final free = resolveRegistrationPaymentState({
        'status': 'APPROVED',
        'paymentStatus': 'FREE',
        'paymentAmountPkr': 0,
      });
      expect(free.status, PkrPaymentUiStatus.free);
      expect(free.isWeighInCleared, isTrue);
    });

    test('isEligibleForWeighInQr blocks unpaid, pending verification, and rejected registrations', () {
      final now = DateTime.utc(2026, 12, 13, 10, 0);
      final event = <String, dynamic>{
        'id': 'evt-pkr-1',
        'status': 'PUBLISHED',
        'entryFeePkr': 2500,
        'startDate': now.add(const Duration(days: 3)).toIso8601String(),
      };

      expect(
        isEligibleForWeighInQr(
          event,
          {'status': 'PENDING_PAYMENT', 'paymentStatus': 'PENDING_VERIFICATION'},
          now: now,
        ),
        isFalse,
      );
      expect(
        isEligibleForWeighInQr(
          event,
          {'status': 'PENDING_PAYMENT', 'paymentStatus': 'REJECTED'},
          now: now,
        ),
        isFalse,
      );
      expect(
        isEligibleForWeighInQr(
          event,
          {'status': 'APPROVED', 'paymentStatus': 'VERIFIED'},
          now: now,
        ),
        isTrue,
      );
    });

    test('resolveNextCompetitionSummary & resolveOfficialQrPassCredential reflect payment truth while preserving QR identity', () {
      final now = DateTime.utc(2026, 12, 13, 10, 0);
      final tournaments = [
        {
          'id': 'evt-pkr-1',
          'name': 'Lahore Open 2026',
          'status': 'PUBLISHED',
          'entryFeePkr': 2500,
          'city': 'Lahore',
          'province': 'Punjab',
          'startDate': now.add(const Duration(days: 4)).toIso8601String(),
        },
      ];
      final pendingRegs = [
        {
          'id': 'reg-1',
          'eventId': 'evt-pkr-1',
          'division': 'SENIOR',
          'weightClass': '85kg',
          'arm': 'RIGHT',
          'status': 'PENDING_PAYMENT',
          'paymentStatus': 'PENDING_VERIFICATION',
          'paymentAmountPkr': 2500,
        },
      ];

      final summary = resolveNextCompetitionSummary(
        registrations: pendingRegs,
        tournaments: tournaments,
        now: now,
      );
      expect(summary.isPaymentCleared, isFalse);
      expect(summary.paymentStatusChipLabel, 'PAYMENT UNDER REVIEW');
      expect(summary.statusChipLabel, 'PAYMENT UNDER REVIEW');

      final qrResult = resolveOfficialQrPassCredential(
        authUserProfile: {
          'id': 'user-uuid-123',
          'fullName': 'Hamza Khan',
        },
        athleteProfile: {'id': 'profile-uuid-999', 'userId': 'user-uuid-123'},
        badge: resolveAthleteVerificationBadge(),
        registrations: pendingRegs,
        tournaments: tournaments,
        hasLiveServerData: true,
        now: now,
      );
      expect(qrResult.payload.qrPayload, 'ARMSPHERE-ATHLETE-QR:user-uuid-123');
      expect(qrResult.payload.activePaymentStatusLabel, 'PAYMENT UNDER REVIEW');
      expect(qrResult.payload.activePaymentCleared, isFalse);
    });

    test('resolveNotificationSemanticStyle maps PAYMENT_VERIFIED to Emerald and PAYMENT_REJECTED to Crimson', () {
      final tokens = ArmSphereThemeTokens.forgedMythic();

      final verifiedStyle = resolveNotificationSemanticStyle({
        'category': 'TOURNAMENT',
        'metadata': {'type': 'PAYMENT_VERIFIED', 'eventId': 'evt-1'},
      }, tokens);
      expect(verifiedStyle.tone, NotificationSemanticTone.emerald);
      expect(verifiedStyle.label, 'PAYMENT VERIFIED');

      final rejectedStyle = resolveNotificationSemanticStyle({
        'category': 'ACTION_REQUIRED',
        'metadata': {'type': 'PAYMENT_REJECTED', 'eventId': 'evt-1'},
      }, tokens);
      expect(rejectedStyle.tone, NotificationSemanticTone.crimson);
      expect(rejectedStyle.label, 'PAYMENT REJECTED');
    });
  });

  group('PkrPaymentSubmissionPanel — Dual-Theme & 360dp / 1.25x Overflow Safety', () {
    final sampleOptions = <String, dynamic>{
      'entryFeePkr': 2500,
      'paymentInstructions': 'Mention full name in remarks.',
      'enabledMethods': [
        {
          'method': 'RAAST',
          'label': 'Raast',
          'requiresReceipt': true,
          'fields': [
            {'label': 'Raast ID', 'value': '03001112222', 'copyable': true},
          ],
        },
        {
          'method': 'CASH_AT_VENUE',
          'label': 'Cash at Venue',
          'requiresReceipt': false,
          'fields': [],
        },
      ],
    };

    for (final visualTheme in ArmSphereVisualTheme.values) {
      testWidgets('renders enabled methods only & zero overflow at 360dp + 1.25x in ${visualTheme.displayName}', (tester) async {
        tester.view.physicalSize = const Size(360, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        PkrPaymentSubmitPayload? submitted;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(visualTheme),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 840),
                textScaler: TextScaler.linear(1.25),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: PkrPaymentSubmissionPanel(
                    entryFeePkr: 2500,
                    paymentOptions: sampleOptions,
                    paymentState: resolveRegistrationPaymentState({
                      'status': 'PENDING_PAYMENT',
                      'paymentStatus': 'AWAITING_SUBMISSION',
                      'paymentAmountPkr': 2500,
                    }),
                    onPickReceipt: () async => PkrPickedReceipt(
                      bytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
                      mimeType: 'image/jpeg',
                      fileName: 'receipt.jpg',
                    ),
                    onSubmitPayment: (p) async => submitted = p,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PKR 2,500'), findsOneWidget);
        expect(find.text('Raast'), findsOneWidget);
        expect(find.text('Cash at Venue'), findsOneWidget);
        expect(find.text('JazzCash'), findsNothing);
        expect(find.text('03001112222'), findsOneWidget);
        expect(find.byTooltip('Copy Raast ID'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Cash at Venue -> zero TID / receipt inputs shown!
        await tester.tap(find.text('Cash at Venue'));
        await tester.pumpAndSettle();
        expect(find.text('UPLOAD RECEIPT SCREENSHOT'), findsNothing);
        expect(find.text('CONFIRM CASH AT VENUE (PKR 2,500)'), findsOneWidget);

        await tester.tap(find.text('CONFIRM CASH AT VENUE (PKR 2,500)'));
        await tester.pumpAndSettle();
        expect(submitted?.paymentMethod, 'CASH_AT_VENUE');
        expect(submitted?.transactionReference, isNull);
        expect(submitted?.receiptImageBase64, isNull);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('shows rejection reason and RESUBMIT PAYMENT PROOF flow when REJECTED', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: PkrPaymentSubmissionPanel(
                entryFeePkr: 2500,
                paymentOptions: sampleOptions,
                paymentState: resolveRegistrationPaymentState({
                  'status': 'PENDING_PAYMENT',
                  'paymentStatus': 'REJECTED',
                  'paymentAmountPkr': 2500,
                  'paymentRejectionReason': 'TID does not match bank statement',
                }),
                onSubmitPayment: (_) async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PAYMENT REJECTED'), findsOneWidget);
      expect(
        find.text('Organizer reason: TID does not match bank statement'),
        findsOneWidget,
      );
      expect(find.text('RESUBMIT PAYMENT PROOF'), findsOneWidget);

      await tester.tap(find.text('RESUBMIT PAYMENT PROOF'));
      await tester.pumpAndSettle();
      expect(find.text('SELECT ENABLED PAYMENT METHOD'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
