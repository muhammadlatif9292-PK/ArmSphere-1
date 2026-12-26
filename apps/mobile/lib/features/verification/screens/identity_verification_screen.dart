// lib/features/verification/screens/identity_verification_screen.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/motion/armsphere_interaction_primitives.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/verification_models.dart';
import '../providers/verification_provider.dart';
import '../services/cnic_ocr_service.dart';
import '../widgets/face_video_verification_card.dart';
import '../widgets/verification_status_widgets.dart';

/// Callback signature for camera capture so tests can deterministically assert
/// camera-only (no gallery) behavior and front-camera enforcement for selfies.
typedef VerificationCameraCaptureFn = Future<XFile?> Function({
  required bool useFrontCamera,
});

/// Unified Tier 1 (Inline Pakistani WhatsApp OTP) + Tier 2 (CNIC + Live Selfie
/// Admin Review) Guided Athlete Verification Flow.
///
/// Enforces:
/// - Explicit separation of Account Auth, Tier 1 WhatsApp Phone, Tier 2 CNIC +
///   Live Selfie Admin Review, and Official Event Eligibility.
/// - Inline Tier 1 WhatsApp OTP inside the Tier 1 card so athletes complete
///   both steps seamlessly without bouncing across redundant screens.
/// - Camera-only capture for both CNIC front and live selfie (NO gallery picker).
/// - Front-camera-only live selfie with honest human-Admin-review copy (never
///   claiming automated liveness, facial recognition, or NADRA verification).
/// - On-device OCR extraction attempt with editable pre-fill and seamless manual
///   fallback when OCR is unavailable or fails.
/// - Local temporary photo cleanup after submission.
/// - Automatic Return-to-Event resume button when approved.
class IdentityVerificationScreen extends ConsumerStatefulWidget {
  final String? returnTo;
  final VerificationCameraCaptureFn? capturePhotoOverride;
  final FaceVideoRecorderFn? recordFaceVideoOverride;

  const IdentityVerificationScreen({
    super.key,
    this.returnTo,
    this.capturePhotoOverride,
    this.recordFaceVideoOverride,
  });

  @override
  ConsumerState<IdentityVerificationScreen> createState() =>
      _IdentityVerificationScreenState();
}

class _IdentityVerificationScreenState
    extends ConsumerState<IdentityVerificationScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _fullNameCtrl = TextEditingController();
  final TextEditingController _cnicCtrl = TextEditingController();

  // Inline Tier 1 WhatsApp OTP state
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();
  PhoneOtpChallengeResponse? _phoneChallenge;
  bool _showInlinePhoneEditor = false;
  bool _isSendingPhoneOtp = false;
  bool _isVerifyingPhoneOtp = false;
  bool _isReleasingPhone = false;
  bool _duplicatePhoneConflict = false;
  String? _phoneErrorMessage;
  int _phoneCooldownSeconds = 0;
  int _phoneCooldownTotalSeconds = 60;
  int _otpErrorShakeCount = 0;
  bool _otpHasError = false;
  Timer? _phoneCooldownTimer;

  // Tier 2 CNIC + Selfie state
  DateTime? _dateOfBirth;
  XFile? _cnicFrontFile;
  Uint8List? _cnicPreviewBytes;
  XFile? _selfieFile;
  Uint8List? _selfiePreviewBytes;

  CnicOcrParseResult? _ocrResult;
  bool _isRunningOcr = false;
  bool _privacyConsentAccepted = false;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.returnTo != null && widget.returnTo!.isNotEmpty) {
        ref.read(pendingVerificationReturnRouteProvider.notifier).state =
            widget.returnTo;
      }
    });
  }

  @override
  void dispose() {
    _phoneCooldownTimer?.cancel();
    _phoneCtrl.dispose();
    _otpCtrl.dispose();
    _fullNameCtrl.dispose();
    _cnicCtrl.dispose();
    super.dispose();
  }

  void _startPhoneCooldown(int seconds) {
    _phoneCooldownTimer?.cancel();
    setState(() {
      _phoneCooldownSeconds = seconds;
      _phoneCooldownTotalSeconds = seconds > 0 ? seconds : 60;
    });
    _phoneCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_phoneCooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _phoneCooldownSeconds = 0);
      } else {
        setState(() => _phoneCooldownSeconds -= 1);
      }
    });
  }

  Future<void> _requestInlinePhoneOtp() async {
    final normalized = normalizePakistaniPhone(_phoneCtrl.text);
    if (normalized == null) {
      setState(() {
        _phoneErrorMessage =
            'Enter a valid Pakistani mobile number (e.g. 03001234567 or +923001234567).';
        _duplicatePhoneConflict = false;
      });
      return;
    }

    setState(() {
      _isSendingPhoneOtp = true;
      _phoneErrorMessage = null;
      _duplicatePhoneConflict = false;
    });

    try {
      final challenge = await ref
          .read(verificationRepositoryProvider)
          .requestPhoneOtp(phoneNumber: normalized);
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      setState(() {
        _phoneChallenge = challenge;
        _isSendingPhoneOtp = false;
      });
      _startPhoneCooldown(challenge.resendCooldownSeconds);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            'WhatsApp verification code sent to ${challenge.maskedPhoneNumber}.',
          ),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
    } on VerificationApiException catch (e) {
      if (!mounted) return;
      final retry = (e.details?['retryAfterSeconds'] as num?)?.toInt();
      if (retry != null && retry > 0) {
        _startPhoneCooldown(retry);
      }
      setState(() {
        _isSendingPhoneOtp = false;
        _phoneErrorMessage = e.message;
        _duplicatePhoneConflict =
            e.code == 'PHONE_ALREADY_VERIFIED_ON_ANOTHER_ACCOUNT';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSendingPhoneOtp = false;
        _phoneErrorMessage = e.toString();
      });
    }
  }

  Future<void> _verifyInlinePhoneOtp() async {
    final challenge = _phoneChallenge;
    if (challenge == null) return;

    final normalized = normalizePakistaniPhone(_phoneCtrl.text);
    final code = _otpCtrl.text.trim();
    if (normalized == null || !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() {
        _phoneErrorMessage = 'Enter the 6-digit code sent to your WhatsApp.';
        _otpHasError = true;
        _otpErrorShakeCount += 1;
      });
      return;
    }

    setState(() {
      _isVerifyingPhoneOtp = true;
      _phoneErrorMessage = null;
      _otpHasError = false;
    });

    try {
      await ref.read(verificationRepositoryProvider).verifyPhoneOtp(
            challengeId: challenge.challengeId,
            phoneNumber: normalized,
            otpCode: code,
          );
      ref.invalidate(verificationStatusProvider);
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      setState(() {
        _isVerifyingPhoneOtp = false;
        _phoneChallenge = null;
        _showInlinePhoneEditor = false;
        _otpCtrl.clear();
        _phoneCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'WhatsApp number verified — Tier 1 complete.',
          ),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
    } on VerificationApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifyingPhoneOtp = false;
        _phoneErrorMessage = e.message;
        _otpHasError = true;
        _otpErrorShakeCount += 1;
        _duplicatePhoneConflict =
            e.code == 'PHONE_ALREADY_VERIFIED_ON_ANOTHER_ACCOUNT';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifyingPhoneOtp = false;
        _phoneErrorMessage = e.toString();
        _otpHasError = true;
        _otpErrorShakeCount += 1;
      });
    }
  }

  Future<void> _releaseCurrentPhoneInline() async {
    setState(() {
      _isReleasingPhone = true;
      _phoneErrorMessage = null;
    });
    try {
      await ref.read(verificationRepositoryProvider).releaseVerifiedPhone(
            reason: 'USER_INITIATED_PHONE_OR_SIM_CHANGE',
          );
      ref.invalidate(verificationStatusProvider);
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      setState(() {
        _isReleasingPhone = false;
        _phoneChallenge = null;
        _showInlinePhoneEditor = true;
        _otpCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Previous number released. Enter your new Pakistani WhatsApp number below.',
          ),
          backgroundColor: tokens.primaryAccent,
        ),
      );
    } on VerificationApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isReleasingPhone = false;
        _phoneErrorMessage = e.message;
      });
    }
  }

  Future<bool> _ensureCameraPermission() async {
    if (widget.capturePhotoOverride != null) return true;
    final status = await Permission.camera.request();
    if (status.isGranted) return true;
    if (!mounted) return false;
    setState(() {
      _errorMessage = status.isPermanentlyDenied
          ? 'Camera permission is permanently denied. Enable Camera access in device settings to capture your CNIC and live selfie.'
          : 'Camera permission is required. Uploading photos from your device is disabled for identity verification.';
    });
    return false;
  }

  Future<XFile?> _captureCameraOnly({required bool useFrontCamera}) async {
    if (widget.capturePhotoOverride != null) {
      return widget.capturePhotoOverride!(useFrontCamera: useFrontCamera);
    }
    // Strictly ImageSource.camera — device photo uploads are NEVER permitted for CNIC or selfie.
    return _picker.pickImage(
      source: ImageSource.camera,
      preferredCameraDevice:
          useFrontCamera ? CameraDevice.front : CameraDevice.rear,
      imageQuality: 85,
      maxWidth: 1600,
      maxHeight: 1600,
    );
  }

  Future<void> _captureCnicFront() async {
    final ok = await _ensureCameraPermission();
    if (!ok) return;

    setState(() => _errorMessage = null);
    try {
      final captured = await _captureCameraOnly(useFrontCamera: false);
      if (captured == null) return;
      final bytes = await captured.readAsBytes();
      if (!mounted) return;
      setState(() {
        _cnicFrontFile = captured;
        _cnicPreviewBytes = bytes;
        _isRunningOcr = true;
      });

      // Attempt on-device OCR extraction; gracefully fall back to manual entry
      final ocr = await ref
          .read(cnicOcrExtractorProvider)
          .extractFromImagePath(captured.path);

      if (!mounted) return;
      setState(() {
        _ocrResult = ocr;
        _isRunningOcr = false;
        if (ocr.cnicDigits13 != null && _cnicCtrl.text.trim().isEmpty) {
          _cnicCtrl.text = formatCnicDashed(ocr.cnicDigits13!);
        }
        if (ocr.fullName != null && _fullNameCtrl.text.trim().isEmpty) {
          _fullNameCtrl.text = ocr.fullName!;
        }
        if (ocr.dateOfBirth != null && _dateOfBirth == null) {
          _dateOfBirth = ocr.dateOfBirth;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRunningOcr = false;
        _errorMessage = 'Could not capture CNIC photo: $e';
      });
    }
  }

  Future<void> _captureLiveSelfie() async {
    final ok = await _ensureCameraPermission();
    if (!ok) return;

    setState(() => _errorMessage = null);
    try {
      final captured = await _captureCameraOnly(useFrontCamera: true);
      if (captured == null) return;
      final bytes = await captured.readAsBytes();
      if (!mounted) return;
      setState(() {
        _selfieFile = captured;
        _selfiePreviewBytes = bytes;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not capture live selfie: $e';
      });
    }
  }

  Future<void> _pickDateOfBirth() async {
    final now = DateTime.now();
    final initial = _dateOfBirth ?? DateTime(now.year - 22, 1, 1);
    final tokens = ArmSphereThemeTokens.of(context);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1920, 1, 1),
      lastDate: DateTime(now.year - 8, now.month, now.day),
      builder: (ctx, child) {
        final baseTheme = Theme.of(ctx);
        return Theme(
          data: baseTheme.copyWith(
            colorScheme: baseTheme.colorScheme.copyWith(
              primary: tokens.primaryAccent,
              surface: tokens.modalSurface,
              onSurface: tokens.textPure,
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: tokens.modalSurface,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() => _dateOfBirth = picked);
    }
  }

  String _guessMimeType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    return 'image/jpeg';
  }

  Future<void> _cleanupTemporaryFiles() async {
    for (final xfile in <XFile?>[_cnicFrontFile, _selfieFile]) {
      if (xfile == null || xfile.path.isEmpty) continue;
      try {
        final f = File(xfile.path);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {
        // Best-effort local temp cleanup
      }
    }
  }

  Future<void> _submitIdentity() async {
    final cnicDigits = normalizePakistaniCnic(_cnicCtrl.text);
    final legalName = _fullNameCtrl.text.trim();

    if (_cnicFrontFile == null || _cnicPreviewBytes == null) {
      setState(() => _errorMessage = 'Capture a clear camera photo of your CNIC front first.');
      return;
    }
    if (legalName.length < 2) {
      setState(() => _errorMessage = 'Enter your full legal name exactly as printed on your CNIC.');
      return;
    }
    if (cnicDigits == null) {
      setState(() => _errorMessage = 'Enter a valid 13-digit Pakistani CNIC number (e.g. 35202-1234567-1).');
      return;
    }
    if (_dateOfBirth == null) {
      setState(() => _errorMessage = 'Select your date of birth exactly as printed on your CNIC.');
      return;
    }
    if (_selfieFile == null || _selfiePreviewBytes == null) {
      setState(() => _errorMessage = 'Capture a live front-camera selfie for Admin review.');
      return;
    }
    if (!_privacyConsentAccepted) {
      setState(() => _errorMessage = 'Please accept the Privacy & Data Deletion notice before submitting.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await ref.read(verificationRepositoryProvider).submitIdentityVerification(
            cnicNumber: cnicDigits,
            fullLegalName: legalName,
            dateOfBirthIso: _dateOfBirth!.toUtc().toIso8601String(),
            cnicFrontImageBase64: base64Encode(_cnicPreviewBytes!),
            cnicFrontMimeType: _guessMimeType(_cnicFrontFile!.path),
            selfieImageBase64: base64Encode(_selfiePreviewBytes!),
            selfieMimeType: _guessMimeType(_selfieFile!.path),
            privacyConsentAccepted: true,
            ocrExtracted: _ocrResult == null
                ? const <String, dynamic>{'manualFallbackUsed': true}
                : <String, dynamic>{
                    'cnicNumberDetected': _ocrResult!.cnicDigits13 != null,
                    'fullNameDetected': _ocrResult!.fullName,
                    'dateOfBirthDetected':
                        _ocrResult!.dateOfBirth?.toIso8601String(),
                    'manualFallbackUsed': _ocrResult!.manualFallbackUsed,
                  },
          );

      // Remove temporary local camera captures immediately after upload
      await _cleanupTemporaryFiles();
      ref.invalidate(verificationStatusProvider);

      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      setState(() {
        _isSubmitting = false;
        _cnicFrontFile = null;
        _cnicPreviewBytes = null;
        _selfieFile = null;
        _selfiePreviewBytes = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Identity submitted for Admin review. Temporary local photos cleared.',
          ),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
    } on VerificationApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final statusAsync = ref.watch(verificationStatusProvider);
    final pendingReturnRoute =
        widget.returnTo ?? ref.watch(pendingVerificationReturnRouteProvider);
    final authProfile = ref.watch(authProvider).userProfile;
    final profileDisplayName =
        (authProfile?['fullName'] ?? authProfile?['displayName'] ?? '')
            .toString()
            .trim();

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      backdropMode: MythicBackdropMode.section,
      enableEmberVignette: true,
      appBar: MythicAppBar(
        title: 'Athlete Verification',
        subtitle: (statusAsync.valueOrNull?.isFaceVideoOnlyMode ?? true)
            ? 'Live Face Video Check'
            : 'WhatsApp & CNIC Eligibility',
        leading: const CrystalBackButton(),
        actions: [
          IconButton(
            key: const Key('verification_privacy_info_button'),
            tooltip: 'Privacy & Data Retention',
            icon: Icon(
              Icons.info_outline_rounded,
              color: tokens.textSecondary,
              size: 21,
            ),
            onPressed: () => showVerificationPrivacySheet(context),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: statusAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: tokens.primaryAccent),
          ),
          error: (err, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load verification status: $err',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: tokens.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () => ref.invalidate(verificationStatusProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
          data: (status) => _buildContent(
            context: context,
            tokens: tokens,
            status: status,
            pendingReturnRoute: pendingReturnRoute,
            profileDisplayName: profileDisplayName,
          ),
        ),
      ),
    );
  }

  Widget _buildContent({
    required BuildContext context,
    required ArmSphereThemeTokens tokens,
    required VerificationStatusSummary status,
    required String? pendingReturnRoute,
    required String profileDisplayName,
  }) {
    final bool phoneRequired = status.phoneVerificationRequired;
    final bool useFaceVideoMethod =
        status.effectiveIdentityMethod == 'FACE_VIDEO' && !status.cnicRequired;
    final bool phoneOk =
        status.phoneVerificationStatus == PhoneVerificationStatus.verified;
    final bool phoneSatisfied = !phoneRequired || phoneOk;
    final bool identityApproved = status.identityVerificationStatus ==
        IdentityVerificationStatus.verified;
    final bool identityPending = status.identityVerificationStatus ==
        IdentityVerificationStatus.pendingReview;
    final bool canSubmitIdentity =
        phoneSatisfied && !identityApproved && !identityPending;

    final bool hasNameDiscrepancy = profileDisplayName.isNotEmpty &&
        _fullNameCtrl.text.trim().isNotEmpty &&
        _fullNameCtrl.text.trim().toLowerCase() !=
            profileDisplayName.toLowerCase();

    final Color primaryForeground =
        tokens.primaryAccent.computeLuminance() > 0.34
            ? const Color(0xFF140E08)
            : const Color(0xFFFFFFFF);
    final Color jadeForeground =
        tokens.semanticEmerald.computeLuminance() > 0.34
            ? const Color(0xFF0D261E)
            : const Color(0xFFFFFFFF);
    final normalizedPhonePreview = normalizePakistaniPhone(_phoneCtrl.text);

    final Widget resumeBanner = (status.officialEventEligible &&
            pendingReturnRoute != null &&
            pendingReturnRoute.isNotEmpty)
        ? Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: tokens.jadeBadgeSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tokens.jadeBadgeBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.verified_rounded, color: tokens.semanticEmerald),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Verification Approved — Ready to Compete',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.semanticEmerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Your identity is approved for official events and Referee eligibility.',
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.textPrimary,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const Key('resume_event_application_button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: tokens.semanticEmerald,
                        foregroundColor: jadeForeground,
                      ),
                      onPressed: () {
                        ref
                            .read(pendingVerificationReturnRouteProvider.notifier)
                            .state = null;
                        context.push(pendingReturnRoute);
                      },
                      icon: const Icon(Icons.bolt_rounded),
                      label: const Text(
                        'Continue to Event Application',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        : const SizedBox.shrink();

    if (status.isFaceVideoOnlyMode) {
      return RefreshIndicator(
        color: tokens.primaryAccent,
        onRefresh: () async => ref.invalidate(verificationStatusProvider),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
          children: [
            resumeBanner,
            FaceVideoVerificationCard(
              currentStatus: status,
              recordVideoOverride: widget.recordFaceVideoOverride,
            ),
            const SizedBox(height: 14),
            Container(
              key: const Key('face_video_mode_notice'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.denseCardSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: tokens.cardBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: tokens.primaryAccentLight,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'WhatsApp OTP and CNIC verification are currently disabled by ArmSphere Administration. Once your face video is approved, you can enter official tournaments and apply to become a Referee.',
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: tokens.primaryAccent,
      onRefresh: () async => ref.invalidate(verificationStatusProvider),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          resumeBanner,

          // TIER 1 — Unified Inline Pakistani WhatsApp OTP Card (only when enabled)
          if (phoneRequired)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: tokens.denseCardSurface,
              gradient: tokens.cardGlassGradient,
              borderRadius: BorderRadius.circular(18),
              boxShadow: tokens.cardElevationShadows,
              border: Border.all(
                color: phoneOk
                    ? tokens.jadeBadgeBorder
                    : tokens.primaryAccent.withValues(alpha: 0.38),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: phoneOk
                            ? tokens.jadeBadgeSurface
                            : tokens.primaryAccent.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                        border: phoneOk
                            ? Border.all(color: tokens.jadeBadgeBorder)
                            : null,
                      ),
                      child: Icon(
                        phoneOk
                            ? Icons.check_circle_rounded
                            : Icons.phone_android_rounded,
                        size: 18,
                        color: phoneOk
                            ? tokens.semanticEmerald
                            : tokens.primaryAccent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TIER 1 • WHATSAPP PHONE',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: tokens.textPure,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            phoneOk
                                ? '✓ WhatsApp Verified • ${status.maskedPhoneNumber ?? 'Linked'}'
                                : 'Confirm your Pakistani WhatsApp number via 6-digit code',
                            style: TextStyle(
                              fontSize: 12,
                              color: phoneOk
                                  ? tokens.semanticEmerald
                                  : tokens.textSecondary,
                              fontWeight:
                                  phoneOk ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (phoneOk)
                      TextButton(
                        key: const Key('toggle_inline_phone_change_button'),
                        onPressed: () => setState(
                          () => _showInlinePhoneEditor = !_showInlinePhoneEditor,
                        ),
                        child: Text(
                          _showInlinePhoneEditor ? 'Hide' : 'Change SIM',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.primaryAccent,
                          ),
                        ),
                      ),
                  ],
                ),

                if (!phoneOk || _showInlinePhoneEditor) ...[
                  const SizedBox(height: 14),
                  if (phoneOk) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Release your current number first to link a new SIM.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: _isReleasingPhone
                              ? null
                              : _releaseCurrentPhoneInline,
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(
                              color: tokens.primaryAccent.withValues(alpha: 0.45),
                            ),
                            foregroundColor: tokens.primaryAccent,
                          ),
                          child: _isReleasingPhone
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: tokens.primaryAccent,
                                  ),
                                )
                              : const Text(
                                  'Release Number',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    key: const Key('inline_whatsapp_phone_field'),
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Pakistani WhatsApp Number',
                      hintText: '03001234567 or +923001234567',
                      prefixIcon: Icon(
                        Icons.chat_bubble_outline_rounded,
                        color: tokens.primaryAccent,
                        size: 19,
                      ),
                      filled: true,
                      fillColor: tokens.recessedSurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    normalizedPhonePreview != null
                        ? 'Normalized E.164: $normalizedPhonePreview'
                        : 'Format: 03XXXXXXXXX or +923XXXXXXXXX',
                    style: TextStyle(
                      fontSize: 11,
                      color: normalizedPhonePreview != null
                          ? tokens.semanticEmerald
                          : tokens.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ArmOtpResendRing(
                    buttonKey: const Key('inline_send_whatsapp_otp_button'),
                    remainingSeconds: _phoneCooldownSeconds,
                    totalSeconds: _phoneCooldownTotalSeconds,
                    isSending: _isSendingPhoneOtp,
                    hasRequestedOnce: _phoneChallenge != null,
                    sendLabel: 'Send WhatsApp Code',
                    resendLabel: 'Resend WhatsApp Code',
                    onPressed: _requestInlinePhoneOtp,
                  ),

                  if (_phoneChallenge != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      '6-DIGIT CODE SENT TO ${_phoneChallenge!.maskedPhoneNumber}',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.semanticEmerald,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ArmOtpDigitInput(
                      fieldKey: const Key('inline_whatsapp_otp_field'),
                      controller: _otpCtrl,
                      enabled: !_isVerifyingPhoneOtp,
                      hasError: _otpHasError,
                      errorTrigger: _otpErrorShakeCount,
                      semanticLabel: 'Enter 6-digit WhatsApp verification code',
                      onChanged: (_) {
                        if (_otpHasError) {
                          setState(() => _otpHasError = false);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: const Key('inline_verify_whatsapp_otp_button'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: tokens.semanticEmerald,
                          foregroundColor: jadeForeground,
                          padding: const EdgeInsets.symmetric(vertical: 12.5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed:
                            _isVerifyingPhoneOtp ? null : _verifyInlinePhoneOtp,
                        icon: _isVerifyingPhoneOtp
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: jadeForeground,
                                ),
                              )
                            : const Icon(Icons.verified_rounded, size: 17),
                        label: const Text(
                          'Confirm WhatsApp Code',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],

                  if (_phoneErrorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.combatCrimson.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: tokens.combatCrimson.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _phoneErrorMessage!,
                            style: TextStyle(
                              color: tokens.textPure,
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                          if (_duplicatePhoneConflict) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton(
                                  onPressed: () => context.push('/login'),
                                  child: const Text('Sign In to Existing Account'),
                                ),
                                OutlinedButton(
                                  onPressed: () => context.push('/support'),
                                  child: const Text('SIM Reassignment / Recovery'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // TIER 2 — Locked preview when Tier 1 is required and not yet verified
          if (phoneRequired && !phoneOk && !identityApproved && !identityPending) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: tokens.denseCardSurface,
                gradient: tokens.cardGlassGradient,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tokens.cardBorder),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 20,
                    color: tokens.textMuted,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TIER 2 • CNIC & LIVE SELFIE',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Unlocks automatically as soon as your WhatsApp number is verified above.',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          // TIER 2 — Concise Verified / Pending Card with (i) Privacy Sheet Trigger
          if (identityPending || identityApproved) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: tokens.denseCardSurface,
                gradient: tokens.cardGlassGradient,
                borderRadius: BorderRadius.circular(18),
                boxShadow: tokens.cardElevationShadows,
                border: Border.all(
                  color: identityApproved
                      ? tokens.jadeBadgeBorder
                      : tokens.primaryAccent.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: identityApproved
                          ? tokens.jadeBadgeSurface
                          : tokens.primaryAccent.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: identityApproved
                          ? Border.all(color: tokens.jadeBadgeBorder)
                          : null,
                    ),
                    child: Icon(
                      identityApproved
                          ? Icons.verified_user_rounded
                          : Icons.hourglass_top_rounded,
                      size: 18,
                      color: identityApproved
                          ? tokens.semanticEmerald
                          : tokens.primaryAccent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          identityApproved
                              ? '✓ Identity Verified • CNIC Approved'
                              : 'TIER 2 • PENDING ADMIN REVIEW',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: identityApproved
                                ? tokens.semanticEmerald
                                : tokens.primaryAccent,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          identityApproved
                              ? 'CNIC on file: ${status.maskedCnic ?? 'Verified'} • Official event eligible'
                              : 'Encrypted CNIC & live selfie awaiting Admin review. Pull to refresh.',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Privacy & Data Deletion Policy',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    icon: Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: tokens.textMuted,
                    ),
                    onPressed: () => showVerificationPrivacySheet(context),
                  ),
                ],
              ),
            ),
          ],

          // Rejection / Resubmission reason callout
          if (status.rejectionReason != null &&
              status.rejectionReason!.trim().isNotEmpty &&
              (status.identityVerificationStatus ==
                      IdentityVerificationStatus.rejected ||
                  status.identityVerificationStatus ==
                      IdentityVerificationStatus.needsResubmission)) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.combatCrimson.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: tokens.combatCrimson.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    status.identityVerificationStatus ==
                            IdentityVerificationStatus.needsResubmission
                        ? 'RESUBMISSION REQUESTED BY ADMIN'
                        : 'PREVIOUS SUBMISSION REJECTED',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: tokens.combatCrimson,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    status.rejectionReason!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.textPure,
                      height: 1.4,
                    ),
                  ),
                  if (status.resubmissionRequestedFields.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Requested updates: ${status.resubmissionRequestedFields.join(', ')}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.primaryAccent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],

          // Tier 2 Face Video when server assigns FACE_VIDEO as effective method
          if (useFaceVideoMethod && phoneSatisfied) ...[
            const SizedBox(height: 14),
            FaceVideoVerificationCard(
              currentStatus: status,
              recordVideoOverride: widget.recordFaceVideoOverride,
            ),
          ],

          // Tier 2 Interactive 3-Step CNIC + Selfie Flow (follows server effectiveIdentityMethod)
          if (!useFaceVideoMethod && canSubmitIdentity) ...[
            const SizedBox(height: 16),

            // STEP 1: Camera-Only CNIC Front Capture
            _buildStepCard(
              tokens: tokens,
              stepNumber: 'STEP 1',
              title: 'Capture CNIC Front (Camera Only)',
              subtitle:
                  'Place your Pakistani CNIC on a flat, well-lit surface with all 4 corners inside frame. Device file uploads are disabled.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 170,
                    decoration: BoxDecoration(
                      color: tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _cnicPreviewBytes != null
                            ? tokens.jadeBadgeBorder
                            : tokens.primaryAccent.withValues(alpha: 0.36),
                        width: 1.4,
                      ),
                    ),
                    child: _cnicPreviewBytes != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(13),
                            child: Image.memory(
                              _cnicPreviewBytes!,
                              fit: BoxFit.cover,
                            ),
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.credit_card_rounded,
                                size: 40,
                                color: tokens.primaryAccent,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Align CNIC Front Inside Camera Frame',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.textPure,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'No glare • Clear text • Landscape orientation',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: tokens.textMuted,
                                ),
                              ),
                            ],
                          ),
                  ),
                  if (_isRunningOcr) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(color: tokens.primaryAccent),
                  ],
                  if (_ocrResult?.note != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _ocrResult!.note!,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    key: const Key('capture_cnic_camera_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent,
                      foregroundColor: primaryForeground,
                    ),
                    onPressed: _captureCnicFront,
                    icon: const Icon(Icons.camera_alt_rounded, size: 18),
                    label: Text(
                      _cnicPreviewBytes == null
                          ? 'Capture CNIC Front with Camera'
                          : 'Retake CNIC Front Photo',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // STEP 2: Confirm Personal Details (OCR pre-fill + manual edit)
            _buildStepCard(
              tokens: tokens,
              stepNumber: 'STEP 2',
              title: 'Confirm Details as on CNIC',
              subtitle:
                  'Verify every field matches your CNIC exactly before Admin review.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('identity_full_name_field'),
                    controller: _fullNameCtrl,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(color: tokens.textPure),
                    decoration: InputDecoration(
                      labelText: 'Full Legal Name (as on CNIC)',
                      filled: true,
                      fillColor: tokens.recessedSurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  if (hasNameDiscrepancy) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        'Notice: Legal name differs from your profile display name ("$profileDisplayName"). An Admin will review the difference.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.textPure,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('identity_cnic_number_field'),
                    controller: _cnicCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(color: tokens.textPure),
                    decoration: InputDecoration(
                      labelText: '13-Digit Pakistani CNIC Number',
                      hintText: '35202-1234567-1',
                      filled: true,
                      fillColor: tokens.recessedSurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    key: const Key('identity_dob_picker'),
                    onTap: _pickDateOfBirth,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 15,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.recessedSurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: tokens.cardBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_today_rounded,
                            size: 18,
                            color: tokens.primaryAccent,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _dateOfBirth == null
                                  ? 'Select Date of Birth (as on CNIC)'
                                  : 'DOB: ${_dateOfBirth!.year}-${_dateOfBirth!.month.toString().padLeft(2, '0')}-${_dateOfBirth!.day.toString().padLeft(2, '0')}',
                              style: TextStyle(
                                color: _dateOfBirth == null
                                    ? tokens.textMuted
                                    : tokens.textPure,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // STEP 3: Front-Camera-Only Live Selfie Capture (NO device photo upload)
            _buildStepCard(
              tokens: tokens,
              stepNumber: 'STEP 3',
              title: 'Live Selfie Capture (Front Camera Only)',
              subtitle:
                  'Reviewed by an authorized ArmSphere Administrator alongside your CNIC photo (no automated facial recognition).',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 190,
                    decoration: BoxDecoration(
                      color: tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _selfiePreviewBytes != null
                            ? tokens.jadeBadgeBorder
                            : tokens.primaryAccent.withValues(alpha: 0.36),
                        width: 1.4,
                      ),
                    ),
                    child: _selfiePreviewBytes != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(13),
                            child: Image.memory(
                              _selfiePreviewBytes!,
                              fit: BoxFit.cover,
                            ),
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.face_retouching_natural_rounded,
                                size: 42,
                                color: tokens.primaryAccent,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Center Your Face in Even Lighting',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.textPure,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Front camera only • Purged after review',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: tokens.textMuted,
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    key: const Key('capture_selfie_camera_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent,
                      foregroundColor: primaryForeground,
                    ),
                    onPressed: _captureLiveSelfie,
                    icon: const Icon(Icons.camera_front_rounded, size: 18),
                    label: Text(
                      _selfiePreviewBytes == null
                          ? 'Take Live Selfie (Front Camera)'
                          : 'Retake Live Selfie',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Privacy Consent & Submit
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.denseCardSurface,
                gradient: tokens.cardGlassGradient,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tokens.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ListTile asserts when its ink paints on a decorated ancestor;
                  // give it its own transparent Material surface.
                  Material(
                    type: MaterialType.transparency,
                    child: CheckboxListTile(
                      key: const Key('privacy_consent_checkbox'),
                      contentPadding: EdgeInsets.zero,
                      activeColor: tokens.semanticEmerald,
                      checkColor: jadeForeground,
                      value: _privacyConsentAccepted,
                      onChanged: (v) =>
                          setState(() => _privacyConsentAccepted = v ?? false),
                      title: Text(
                        'I consent to ArmSphere Admin identity review. Raw photos are automatically deleted after the final decision.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => showVerificationPrivacySheet(context),
                      icon: Icon(
                        Icons.info_outline_rounded,
                        size: 15,
                        color: tokens.primaryAccent,
                      ),
                      label: Text(
                        'Privacy & Data Deletion Policy',
                        style: TextStyle(
                          color: tokens.primaryAccent,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _errorMessage!,
                      style: TextStyle(
                        color: tokens.combatCrimson,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    key: const Key('submit_identity_verification_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: tokens.semanticEmerald,
                      foregroundColor: jadeForeground,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _isSubmitting ? null : _submitIdentity,
                    icon: _isSubmitting
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: jadeForeground,
                            ),
                          )
                        : const Icon(Icons.verified_user_rounded, size: 18),
                    label: const Text(
                      'Submit for Admin Identity Review',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStepCard({
    required ArmSphereThemeTokens tokens,
    required String stepNumber,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.denseCardSurface,
        gradient: tokens.cardGlassGradient,
        borderRadius: BorderRadius.circular(18),
        boxShadow: tokens.cardElevationShadows,
        border: Border.all(color: tokens.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stepNumber,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: tokens.primaryAccent,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            title,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: tokens.textPure,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 11.5,
              color: tokens.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
