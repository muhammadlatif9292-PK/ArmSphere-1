import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';
import 'package:mobile/features/verification/screens/identity_verification_screen.dart';
import 'package:mobile/features/verification/services/cnic_ocr_service.dart';
import 'package:mobile/features/verification/widgets/verification_status_widgets.dart';
import 'package:mobile/features/tournament/widgets/registration_panel_widget.dart';

class _FailingOcrExtractor implements CnicOcrExtractor {
  @override
  Future<CnicOcrParseResult> extractFromImagePath(String imagePath) async {
    return const CnicOcrParseResult(
      manualFallbackUsed: true,
      note: 'OCR unavailable in test. Please enter your CNIC details manually.',
    );
  }
}

void main() {
  group('Pass 2 Mobile — Pakistani Phone & CNIC Normalization / OCR Parsing', () {
    test('normalizes valid Pakistani local and international phone formats to +923XXXXXXXXX', () {
      expect(normalizePakistaniPhone('03001234567'), '+923001234567');
      expect(normalizePakistaniPhone('0300-123-4567'), '+923001234567');
      expect(normalizePakistaniPhone('+923001234567'), '+923001234567');
      expect(normalizePakistaniPhone('00923001234567'), '+923001234567');
      expect(normalizePakistaniPhone('923001234567'), '+923001234567');

      expect(normalizePakistaniPhone('+14165550199'), isNull);
      expect(normalizePakistaniPhone('04235551234'), isNull);
      expect(normalizePakistaniPhone('0300123'), isNull);
    });

    test('parses CNIC OCR text cleanly and falls back gracefully on unreadable text', () {
      final parsed = parseCnicOcrText('''
        PAKISTAN NATIONAL IDENTITY CARD
        Name
        MUHAMMAD ALI RAZA
        Identity Number
        35202-1234567-1
        Date of Birth
        15.05.1998
      ''');
      expect(parsed.cnicDigits13, '3520212345671');
      expect(parsed.fullName, 'MUHAMMAD ALI RAZA');
      expect(parsed.dateOfBirth, DateTime(1998, 5, 15));
      expect(parsed.manualFallbackUsed, isFalse);

      final fallback = parseCnicOcrText('');
      expect(fallback.manualFallbackUsed, isTrue);
      expect(fallback.hasAnyField, isFalse);
    });
  });

  group('Pass 2 Mobile — Camera-Only Capture, OCR Fallback & Return-to-Event Flow', () {
    final Uint8List minimalPng = Uint8List.fromList(const <int>[
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d,
      0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
      0x0a, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49,
      0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
    ]);

    testWidgets('enforces camera-only capture (front camera for selfie) and supports OCR fallback to manual entry', (tester) async {
      final List<bool> cameraDirectionsRequested = <bool>[];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verificationStatusProvider.overrideWith(
              (ref) async => const VerificationStatusSummary(
                phoneVerificationRequired: true,
                cnicRequired: true,
                verificationMode: 'LEGACY_MULTI_TIER',
                phoneVerificationStatus: PhoneVerificationStatus.verified,
                maskedPhoneNumber: '+92300****567',
                identityVerificationStatus: IdentityVerificationStatus.unverified,
                officialEventEligible: false,
              ),
            ),
            cnicOcrExtractorProvider.overrideWithValue(_FailingOcrExtractor()),
          ],
          child: MaterialApp(
            home: IdentityVerificationScreen(
              capturePhotoOverride: ({required bool useFrontCamera}) async {
                cameraDirectionsRequested.add(useFrontCamera);
                return XFile.fromData(
                  minimalPng,
                  name: useFrontCamera ? 'selfie.png' : 'cnic.png',
                  mimeType: 'image/png',
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Confirm NO gallery upload CTA exists anywhere in the flow
      expect(find.textContaining('Gallery'), findsNothing);
      expect(find.textContaining('Choose from Photos'), findsNothing);

      // Step 1: Capture CNIC front (rear camera -> useFrontCamera == false)
      await tester.tap(find.byKey(const Key('capture_cnic_camera_button')));
      await tester.pumpAndSettle();
      expect(cameraDirectionsRequested, <bool>[false]);

      // OCR failed gracefully and showed manual fallback note while keeping fields editable
      expect(find.textContaining('manual'), findsWidgets);

      // The screen body is a lazy ListView; Step 2's fields are below the fold
      // and not built until scrolled into the cache window.
      await tester.scrollUntilVisible(
        find.byKey(const Key('identity_full_name_field')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('identity_full_name_field')),
        'Ali Raza',
      );
      await tester.enterText(
        find.byKey(const Key('identity_cnic_number_field')),
        '35202-1234567-1',
      );

      // Step 3: Capture live selfie (front camera -> useFrontCamera == true)
      await tester.scrollUntilVisible(
        find.byKey(const Key('capture_selfie_camera_button')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('capture_selfie_camera_button')));
      await tester.pumpAndSettle();
      expect(cameraDirectionsRequested, <bool>[false, true]);
    });

    testWidgets('displays Resume Event Application CTA once approved when returnTo is present', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verificationStatusProvider.overrideWith(
              (ref) async => const VerificationStatusSummary(
                phoneVerificationStatus: PhoneVerificationStatus.verified,
                maskedPhoneNumber: '+92300****567',
                identityVerificationStatus: IdentityVerificationStatus.verified,
                maskedCnic: '*****-****567-1',
                officialEventEligible: true,
              ),
            ),
          ],
          child: const MaterialApp(
            home: IdentityVerificationScreen(
              returnTo: '/tournament/evt-123/register',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('resume_event_application_button')),
        findsOneWidget,
      );
    });
  });

  group('Pass 2 Mobile — Accurate Passport & RegistrationPanelWidget Status Rendering', () {
    test('never renders hardcoded Verified Competitor for unverified athletes', () {
      final unverifiedLabel = formatHonestAthleteVerificationLabel(
        isOfficial: false,
        verificationStatus: VerificationStatusSummary.unverified(),
        weightClass: '80kg',
      );
      expect(unverifiedLabel, 'Unverified Athlete • 80kg');
      expect(unverifiedLabel.contains('Verified Competitor'), isFalse);

      final verifiedLabel = formatHonestAthleteVerificationLabel(
        isOfficial: false,
        verificationStatus: const VerificationStatusSummary(
          phoneVerificationStatus: PhoneVerificationStatus.verified,
          identityVerificationStatus: IdentityVerificationStatus.verified,
          officialEventEligible: true,
        ),
        weightClass: '80kg',
      );
      expect(verifiedLabel, 'Verified Athlete (Admin Reviewed) • 80kg');
    });

    testWidgets('RegistrationPanelWidget reflects real unverified state with zero hardcoded CNIC & Biometric Passed copy', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verificationStatusProvider.overrideWith(
              (ref) async => VerificationStatusSummary.unverified(),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: RegistrationPanelWidget(
                  tournament: <String, dynamic>{
                    'id': 'evt-999',
                    'name': 'Lahore Open',
                    'entryFeePkr': 0,
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('CNIC & Biometric Passed'), findsNothing);
      expect(find.textContaining('PK-2026-0891'), findsNothing);
      expect(find.textContaining('Dr. Kamran Akram'), findsNothing);
      expect(find.text('COMPLETE ATHLETE VERIFICATION'), findsOneWidget);
    });
  });
}
