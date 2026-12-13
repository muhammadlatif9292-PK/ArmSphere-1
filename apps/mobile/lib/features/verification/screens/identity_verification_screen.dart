// lib/features/verification/screens/identity_verification_screen.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/verification_models.dart';
import '../providers/verification_provider.dart';
import '../services/cnic_ocr_service.dart';
import '../widgets/verification_status_widgets.dart';

/// Callback signature for camera capture so tests can deterministically assert
/// camera-only (no gallery) behavior and front-camera enforcement for selfies.
typedef VerificationCameraCaptureFn = Future<XFile?> Function({
  required bool useFrontCamera,
});

/// Tier 1 + Tier 2 Guided Athlete Verification Flow.
///
/// Enforces:
/// - Explicit separation of Account Auth, Tier 1 WhatsApp Phone, Tier 2 CNIC +
///   Live Selfie Admin Review, and Official Event Eligibility.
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

  const IdentityVerificationScreen({
    super.key,
    this.returnTo,
    this.capturePhotoOverride,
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
    _fullNameCtrl.dispose();
    _cnicCtrl.dispose();
    super.dispose();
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
    // Strictly ImageSource.camera — gallery is NEVER permitted for CNIC or selfie.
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
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1920, 1, 1),
      lastDate: DateTime(now.year - 8, now.month, now.day),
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
      setState(() {
        _isSubmitting = false;
        _cnicFrontFile = null;
        _cnicPreviewBytes = null;
        _selfieFile = null;
        _selfiePreviewBytes = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            'Identity submitted for Admin review. Temporary local photos cleared.',
          ),
          backgroundColor: AppTheme.emerald,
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
    final statusAsync = ref.watch(verificationStatusProvider);
    final pendingReturnRoute =
        widget.returnTo ?? ref.watch(pendingVerificationReturnRouteProvider);
    final authProfile = ref.watch(authProvider).userProfile;
    final profileDisplayName =
        (authProfile?['fullName'] ?? authProfile?['displayName'] ?? '')
            .toString()
            .trim();

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Athlete Identity Verification',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Privacy & Retention',
            icon: const Icon(Icons.privacy_tip_outlined),
            onPressed: () => showVerificationPrivacySheet(context),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.governance),
          ),
          SafeArea(
            child: statusAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppTheme.goldPrimary),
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
                        style: const TextStyle(color: AppTheme.textSecondary),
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
                status: status,
                pendingReturnRoute: pendingReturnRoute,
                profileDisplayName: profileDisplayName,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent({
    required BuildContext context,
    required VerificationStatusSummary status,
    required String? pendingReturnRoute,
    required String profileDisplayName,
  }) {
    final bool phoneOk =
        status.phoneVerificationStatus == PhoneVerificationStatus.verified;
    final bool identityApproved = status.identityVerificationStatus ==
        IdentityVerificationStatus.verified;
    final bool identityPending = status.identityVerificationStatus ==
        IdentityVerificationStatus.pendingReview;
    final bool canSubmitIdentity = phoneOk && !identityApproved && !identityPending;

    final bool hasNameDiscrepancy = profileDisplayName.isNotEmpty &&
        _fullNameCtrl.text.trim().isNotEmpty &&
        _fullNameCtrl.text.trim().toLowerCase() !=
            profileDisplayName.toLowerCase();

    return RefreshIndicator(
      color: AppTheme.goldPrimary,
      onRefresh: () async => ref.invalidate(verificationStatusProvider),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          // Return-to-event resume banner when fully verified
          if (status.officialEventEligible &&
              pendingReturnRoute != null &&
              pendingReturnRoute.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.emerald.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AppTheme.emerald.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.verified_rounded, color: AppTheme.emerald),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Verification Approved — Ready to Compete',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.emerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'An authorized ArmSphere Administrator approved your identity. Return to your official event application now.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textPure,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const Key('resume_event_application_button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.emerald,
                        foregroundColor: Colors.black,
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
            const SizedBox(height: 16),
          ],

          // Tier 1 Status Card (Pakistani WhatsApp Phone)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.obsidianGlassCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: (phoneOk ? AppTheme.emerald : AppTheme.goldPrimary)
                    .withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      phoneOk
                          ? Icons.check_circle_rounded
                          : Icons.phone_android_rounded,
                      color: phoneOk ? AppTheme.emerald : AppTheme.goldPrimary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'TIER 1 • PAKISTANI WHATSAPP PHONE',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPure,
                            ),
                          ),
                          Text(
                            phoneOk
                                ? 'Verified (${status.maskedPhoneNumber ?? 'Linked'})'
                                : 'Unverified — confirm your Pakistani WhatsApp number via OTP',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final returnParam = pendingReturnRoute != null &&
                              pendingReturnRoute.isNotEmpty
                          ? '?returnTo=${Uri.encodeQueryComponent(pendingReturnRoute)}'
                          : '';
                      await context.push('/verification/phone$returnParam');
                      ref.invalidate(verificationStatusProvider);
                    },
                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
                    label: Text(
                      phoneOk
                          ? 'Manage / Change WhatsApp Number'
                          : 'Verify Pakistani WhatsApp Number',
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Tier 2 Status Banner when Pending or Verified
          if (identityPending || identityApproved) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.obsidianGlassCard,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: (identityApproved
                          ? AppTheme.emerald
                          : AppTheme.goldPrimary)
                      .withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        identityApproved
                            ? Icons.verified_user_rounded
                            : Icons.hourglass_top_rounded,
                        color: identityApproved
                            ? AppTheme.emerald
                            : AppTheme.goldPrimary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          identityApproved
                              ? 'TIER 2 • IDENTITY APPROVED BY ARMSPHERE ADMIN'
                              : 'TIER 2 • PENDING ADMIN REVIEW',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: identityApproved
                                ? AppTheme.emerald
                                : AppTheme.goldPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    identityApproved
                        ? 'Reviewed and approved by an authorized ArmSphere Administrator. Masked CNIC: ${status.maskedCnic ?? 'On file'}. Raw CNIC and selfie photos were purged from storage per retention policy.'
                        : 'Your CNIC front image and live selfie are encrypted in private storage awaiting review by an authorized ArmSphere Administrator. Pull to refresh once reviewed.',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSecondary,
                      height: 1.45,
                    ),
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
                color: AppTheme.crimson.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppTheme.crimson.withValues(alpha: 0.5),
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
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.crimson,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    status.rejectionReason!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textPure,
                      height: 1.4,
                    ),
                  ),
                  if (status.resubmissionRequestedFields.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Requested updates: ${status.resubmissionRequestedFields.join(', ')}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.goldPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],

          // Tier 2 Interactive 3-Step Submission Flow
          if (canSubmitIdentity) ...[
            const SizedBox(height: 16),

            // STEP 1: Camera-Only CNIC Front Capture
            _buildStepCard(
              stepNumber: 'STEP 1',
              title: 'Capture CNIC Front (Camera Only)',
              subtitle:
                  'Place your Pakistani CNIC inside a well-lit flat surface. Avoid flash glare, keep all 4 corners inside frame, and hold steady. Uploading photos from your device is disabled.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 170,
                    decoration: BoxDecoration(
                      color: AppTheme.obsidianGlassWell,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _cnicPreviewBytes != null
                            ? AppTheme.emerald.withValues(alpha: 0.55)
                            : AppTheme.goldPrimary.withValues(alpha: 0.4),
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
                        : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.credit_card_rounded,
                                size: 40,
                                color: AppTheme.goldPrimary,
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Align CNIC Front Inside Camera Frame',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPure,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'No glare • Clear text • Landscape orientation',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                  ),
                  if (_isRunningOcr) ...[
                    const SizedBox(height: 8),
                    const LinearProgressIndicator(color: AppTheme.goldPrimary),
                  ],
                  if (_ocrResult?.note != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _ocrResult!.note!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.goldPrimary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    key: const Key('capture_cnic_camera_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.goldPrimary,
                      foregroundColor: Colors.black,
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
              stepNumber: 'STEP 2',
              title: 'Confirm Personal Details as on CNIC',
              subtitle:
                  'OCR assists with form entry only and does not authenticate government records. Verify every field matches your CNIC.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('identity_full_name_field'),
                    controller: _fullNameCtrl,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(color: AppTheme.textPure),
                    decoration: InputDecoration(
                      labelText: 'Full Legal Name (as on CNIC)',
                      filled: true,
                      fillColor: AppTheme.obsidianGlassWell,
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
                        color: AppTheme.goldPrimary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppTheme.goldPrimary.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        'Notice: Your legal name differs from your profile display name ("$profileDisplayName"). Your profile name will not be overwritten automatically, and an Admin will review the difference.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textPure,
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
                    style: const TextStyle(color: AppTheme.textPure),
                    decoration: InputDecoration(
                      labelText: '13-Digit Pakistani CNIC Number',
                      hintText: '35202-1234567-1',
                      filled: true,
                      fillColor: AppTheme.obsidianGlassWell,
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
                        color: AppTheme.obsidianGlassWell,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.calendar_today_rounded,
                            size: 18,
                            color: AppTheme.goldPrimary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _dateOfBirth == null
                                  ? 'Select Date of Birth (as on CNIC)'
                                  : 'DOB: ${_dateOfBirth!.year}-${_dateOfBirth!.month.toString().padLeft(2, '0')}-${_dateOfBirth!.day.toString().padLeft(2, '0')}',
                              style: TextStyle(
                                color: _dateOfBirth == null
                                    ? AppTheme.textMuted
                                    : AppTheme.textPure,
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

            // STEP 3: Front-Camera-Only Live Selfie Capture (NO gallery)
            _buildStepCard(
              stepNumber: 'STEP 3',
              title: 'Live Selfie Capture (Front Camera Only)',
              subtitle:
                  'Your live selfie is reviewed by an authorized ArmSphere Administrator alongside your CNIC photo. ArmSphere does not perform automated facial recognition or biometric liveness scoring. Selecting a photo from your device is disabled.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 190,
                    decoration: BoxDecoration(
                      color: AppTheme.obsidianGlassWell,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _selfiePreviewBytes != null
                            ? AppTheme.emerald.withValues(alpha: 0.55)
                            : AppTheme.goldPrimary.withValues(alpha: 0.4),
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
                        : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.face_retouching_natural_rounded,
                                size: 42,
                                color: AppTheme.goldPrimary,
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Center Your Face in Even Lighting',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPure,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Front camera only • Not saved to phone gallery',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    key: const Key('capture_selfie_camera_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.goldPrimary,
                      foregroundColor: Colors.black,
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
                color: AppTheme.obsidianGlassCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.obsidianGlassBorder),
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
                      activeColor: AppTheme.emerald,
                      checkColor: Colors.black,
                      value: _privacyConsentAccepted,
                      onChanged: (v) =>
                          setState(() => _privacyConsentAccepted = v ?? false),
                      title: const Text(
                        'I consent to authorized ArmSphere Administrators reviewing my CNIC photo and live selfie for official-event eligibility. Raw photos are stored privately and automatically deleted after the final review decision.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => showVerificationPrivacySheet(context),
                      child: const Text(
                        'Read Full Privacy & Deletion Policy',
                        style: TextStyle(
                          color: AppTheme.goldPrimary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _errorMessage!,
                      style: const TextStyle(
                        color: AppTheme.crimson,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    key: const Key('submit_identity_verification_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emerald,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _isSubmitting ? null : _submitIdentity,
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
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
    required String stepNumber,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.obsidianGlassCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.obsidianGlassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stepNumber,
            style: const TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppTheme.goldPrimary,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            title,
            style: const TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPure,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppTheme.textSecondary,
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
