import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/tournament/widgets/registration_panel_widget.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';
import 'package:mobile/features/verification/screens/identity_verification_screen.dart';
import 'package:mobile/features/verification/services/app_install_id_service.dart';
import 'package:mobile/features/verification/widgets/face_video_verification_card.dart';
import 'package:mobile/features/verification/widgets/verification_session_prompt.dart';

class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockSecureStorage extends Mock implements SecureStorage {}

class _FakeVerificationRepository extends VerificationRepository {
  int slotCalls = 0;
  int uploadCalls = 0;
  int submitCalls = 0;

  _FakeVerificationRepository()
      : super(
          dio: Dio(),
          installIdService: AppInstallIdService(_MockSecureStorage()),
        );

  @override
  Future<FaceVideoUploadSlot> requestFaceVideoUploadSlot({
    required String mimeType,
    required int sizeBytes,
  }) async {
    slotCalls += 1;
    return const FaceVideoUploadSlot(
      documentId: 'doc-1234',
      fileKey: 'private/verification/face-video/user1234/tariq.mp4',
      filename: 'tariq.mp4',
      method: 'PUT',
      uploadUrl: 'https://upload.example.test',
      uploadToken: 'signed-slot-token-1234567890',
      headers: <String, String>{'Content-Type': 'video/mp4'},
      maxSizeBytes: 25 * 1024 * 1024,
      expiresInSeconds: 600,
    );
  }

  @override
  Future<void> uploadFaceVideoToSignedSlot({
    required FaceVideoUploadSlot slot,
    required Uint8List bytes,
    required String mimeType,
    void Function(double progress)? onProgress,
  }) async {
    uploadCalls += 1;
    onProgress?.call(1.0);
  }

  @override
  Future<Map<String, dynamic>> submitFaceVideoVerification({
    required String documentId,
    required String fileKey,
    required String mimeType,
    required int sizeBytes,
    required String uploadToken,
    String? sha256Hash,
    required bool privacyConsentAccepted,
  }) async {
    submitCalls += 1;
    return <String, dynamic>{'submissionId': 'sub-1', 'status': 'PENDING_REVIEW'};
  }
}

void main() {
  group('Face Video Verification Mode', () {
    test('default VerificationStatusSummary is FACE_VIDEO_ONLY', () {
      final status = VerificationStatusSummary.unverified();
      expect(status.isFaceVideoOnlyMode, isTrue);
      expect(status.phoneVerificationRequired, isFalse);
      expect(status.cnicRequired, isFalse);
      expect(status.faceVideoVerificationEnabled, isTrue);
    });

    testWidgets('IdentityVerificationScreen hides CNIC/WhatsApp forms in default FACE_VIDEO_ONLY mode', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verificationStatusProvider.overrideWith(
              (ref) async => VerificationStatusSummary.unverified(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const IdentityVerificationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('face_video_verification_card')), findsOneWidget);
      expect(find.byKey(const Key('face_video_mode_notice')), findsOneWidget);
      expect(find.byKey(const Key('inline_whatsapp_phone_field')), findsNothing);
      expect(find.byKey(const Key('capture_cnic_camera_button')), findsNothing);
    });

    testWidgets('FaceVideoVerificationCard records, requires consent, uploads, submits, and supports Skip', (tester) async {
      final fakeRepo = _FakeVerificationRepository();
      bool skipped = false;
      bool submitted = false;
      final fakeBytes = Uint8List.fromList(List<int>.generate(64, (i) => i));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verificationRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: Scaffold(
              body: SingleChildScrollView(
                child: FaceVideoVerificationCard(
                  showSkipButton: true,
                  skipLabel: 'Skip for now & Finish',
                  onSkip: () => skipped = true,
                  onSubmitted: () => submitted = true,
                  recordVideoOverride: () async => XFile.fromData(
                    fakeBytes,
                    name: 'face.mp4',
                    mimeType: 'video/mp4',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('record_face_video_button')));
      await tester.pumpAndSettle();

      // Submitting before consent does not call backend
      await tester.tap(find.text('SUBMIT FOR VERIFICATION'));
      await tester.pumpAndSettle();
      expect(fakeRepo.slotCalls, 0);
      expect(find.textContaining('privacy'), findsWidgets);

      // Accept consent and submit
      await tester.tap(find.byKey(const Key('face_video_consent_checkbox')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SUBMIT FOR VERIFICATION'));
      await tester.pumpAndSettle();

      expect(fakeRepo.slotCalls, 1);
      expect(fakeRepo.uploadCalls, 1);
      expect(fakeRepo.submitCalls, 1);
      expect(submitted, isTrue);

      await tester.tap(find.byKey(const Key('face_video_skip_button')));
      await tester.pumpAndSettle();
      expect(skipped, isTrue);
    });

    testWidgets('FaceVideoVerificationCard renders verified and pending states clearly', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const Scaffold(
              body: FaceVideoVerificationCard(
                currentStatus: VerificationStatusSummary(
                  phoneVerificationStatus: PhoneVerificationStatus.unverified,
                  identityVerificationStatus: IdentityVerificationStatus.verified,
                  officialEventEligible: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('face_video_verified_card')), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const Scaffold(
              body: FaceVideoVerificationCard(
                currentStatus: VerificationStatusSummary(
                  phoneVerificationStatus: PhoneVerificationStatus.unverified,
                  identityVerificationStatus: IdentityVerificationStatus.pendingReview,
                  officialEventEligible: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('face_video_pending_card')), findsOneWidget);
    });

    testWidgets('RegistrationPanelWidget shows face-video copy in default mode', (tester) async {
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
                    'id': 'evt-1',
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

      expect(find.text('Athlete Face Video Verification (Admin Review)'), findsOneWidget);
      expect(find.textContaining('Tier 1: Pakistani WhatsApp Phone'), findsNothing);
    });

    testWidgets('maybeShowVerificationSessionPrompt prompts once per session for unverified athlete', (tester) async {
      resetVerificationSessionPromptMemory();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                AuthState(
                  status: AuthStatus.authenticated,
                  activeRole: 'ATHLETE',
                  userProfile: <String, dynamic>{'id': 'ath-session-1'},
                ),
              ),
            ),
            verificationStatusProvider.overrideWith(
              (ref) async => VerificationStatusSummary.unverified(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  key: const Key('trigger_prompt_btn'),
                  onPressed: () => maybeShowVerificationSessionPrompt(context, ref),
                  child: const Text('Trigger'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('trigger_prompt_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Verify Your Athlete Profile'), findsOneWidget);

      await tester.tap(find.byKey(const Key('verification_prompt_later_button')));
      await tester.pumpAndSettle();
      expect(find.text('Verify Your Athlete Profile'), findsNothing);

      // Second trigger in same session does NOT spam the athlete
      await tester.tap(find.byKey(const Key('trigger_prompt_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Verify Your Athlete Profile'), findsNothing);
    });
  });
}
