import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/motion/armsphere_interaction_primitives.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../models/verification_models.dart';
import '../providers/verification_provider.dart';

/// Callback signature allowing deterministic widget tests without a camera plugin.
typedef FaceVideoRecorderFn = Future<XFile?> Function();

/// Live front-camera 10-second face verification card.
///
/// Replaces CNIC/WhatsApp OTP steps when ArmSphere runs in `FACE_VIDEO_ONLY` mode:
/// - Front camera video only (max 10 seconds, NO gallery picker).
/// - Direct-to-B2 presigned upload (bypasses Vercel 4.5 MB body cap).
/// - SHA-256 hash recorded client-side so admin ZIP backups can be verified.
/// - Honest human-admin review notice + optional Skip button for Onboarding.
class FaceVideoVerificationCard extends ConsumerStatefulWidget {
  final VerificationStatusSummary? currentStatus;
  final bool showSkipButton;
  final String skipLabel;
  final VoidCallback? onSkip;
  final VoidCallback? onSubmitted;
  final FaceVideoRecorderFn? recordVideoOverride;

  const FaceVideoVerificationCard({
    super.key,
    this.currentStatus,
    this.showSkipButton = false,
    this.skipLabel = 'Skip for now',
    this.onSkip,
    this.onSubmitted,
    this.recordVideoOverride,
  });

  @override
  ConsumerState<FaceVideoVerificationCard> createState() =>
      _FaceVideoVerificationCardState();
}

class _FaceVideoVerificationCardState
    extends ConsumerState<FaceVideoVerificationCard> {
  final ImagePicker _picker = ImagePicker();
  XFile? _recordedVideo;
  int _recordedSizeBytes = 0;
  String _recordedMimeType = 'video/mp4';
  bool _privacyConsentAccepted = false;
  bool _isUploading = false;
  double _uploadProgress = 0.0;
  String? _errorMessage;
  int _errorShakeCount = 0;

  String _inferMimeType(XFile file) {
    final lowerName = file.name.toLowerCase();
    final lowerMime = (file.mimeType ?? '').toLowerCase();
    if (lowerMime == 'video/quicktime' || lowerName.endsWith('.mov')) {
      return 'video/quicktime';
    }
    return 'video/mp4';
  }

  Future<void> _recordFaceVideo() async {
    HapticFeedback.selectionClick();
    setState(() => _errorMessage = null);

    try {
      final XFile? file = widget.recordVideoOverride != null
          ? await widget.recordVideoOverride!()
          : await _picker.pickVideo(
              source: ImageSource.camera,
              preferredCameraDevice: CameraDevice.front,
              maxDuration: const Duration(seconds: 10),
            );
      if (file == null || !mounted) return;
      final sizeBytes = await file.length();
      if (sizeBytes <= 0) {
        setState(() {
          _errorMessage = 'Recorded video was empty. Please record again.';
          _errorShakeCount += 1;
        });
        return;
      }
      if (sizeBytes > 25 * 1024 * 1024) {
        setState(() {
          _errorMessage =
              'Video is larger than 25 MB. Record a shorter clip (5–10 seconds).';
          _errorShakeCount += 1;
        });
        return;
      }
      setState(() {
        _recordedVideo = file;
        _recordedSizeBytes = sizeBytes;
        _recordedMimeType = _inferMimeType(file);
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not open front camera: $e';
        _errorShakeCount += 1;
      });
    }
  }

  Future<void> _submitVideo() async {
    final video = _recordedVideo;
    if (video == null) {
      setState(() {
        _errorMessage = 'Record a short front-camera face video first.';
        _errorShakeCount += 1;
      });
      return;
    }
    if (!_privacyConsentAccepted) {
      setState(() {
        _errorMessage = 'Please confirm the privacy & backup notice first.';
        _errorShakeCount += 1;
      });
      return;
    }
    if (_isUploading) return;

    setState(() {
      _isUploading = true;
      _uploadProgress = 0.05;
      _errorMessage = null;
    });

    try {
      final bytes = await video.readAsBytes();
      final sizeBytes = bytes.length;
      final sha256Hex = sha256.convert(bytes).toString();
      final repo = ref.read(verificationRepositoryProvider);

      final slot = await repo.requestFaceVideoUploadSlot(
        mimeType: _recordedMimeType,
        sizeBytes: sizeBytes,
      );
      if (!mounted) return;

      await repo.uploadFaceVideoToSignedSlot(
        slot: slot,
        bytes: bytes,
        mimeType: _recordedMimeType,
        onProgress: (p) {
          if (mounted) {
            setState(() => _uploadProgress = 0.1 + (p * 0.8));
          }
        },
      );
      if (!mounted) return;
      setState(() => _uploadProgress = 0.94);

      await repo.submitFaceVideoVerification(
        documentId: slot.documentId,
        fileKey: slot.fileKey,
        mimeType: _recordedMimeType,
        sizeBytes: sizeBytes,
        uploadToken: slot.uploadToken,
        sha256Hash: sha256Hex,
        privacyConsentAccepted: true,
      );

      ref.invalidate(verificationStatusProvider);
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      setState(() {
        _isUploading = false;
        _uploadProgress = 1.0;
        _recordedVideo = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Face video submitted! ArmSphere Admin will review it shortly.',
          ),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
      widget.onSubmitted?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _errorMessage = e.toString();
        _errorShakeCount += 1;
      });
    }
  }

  String _formatMb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final status = widget.currentStatus?.identityVerificationStatus ??
        IdentityVerificationStatus.unverified;
    final rejectionReason = widget.currentStatus?.rejectionReason;

    if (status == IdentityVerificationStatus.verified) {
      return ForgedSurfaceCard(
        key: const ValueKey<String>('face_video_verified_card'),
        borderColor: tokens.semanticEmerald.withValues(alpha: 0.65),
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tokens.semanticEmerald.withValues(alpha: 0.16),
                border: Border.all(color: tokens.semanticEmerald, width: 1.4),
              ),
              child: Icon(
                Icons.verified_rounded,
                color: tokens.semanticEmerald,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Athlete Verified',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: tokens.semanticEmerald,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Approved for official tournaments and Referee certification eligibility.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (status == IdentityVerificationStatus.pendingReview) {
      return ForgedSurfaceCard(
        key: const ValueKey<String>('face_video_pending_card'),
        borderColor: tokens.semanticAmber.withValues(alpha: 0.65),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.hourglass_top_rounded,
                  color: tokens.semanticAmber,
                  size: 24,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Face Video Under Admin Review',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                      color: tokens.semanticAmber,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Your live face recording was received. An ArmSphere administrator will review and approve it shortly so you can join official tournaments and apply as a referee.',
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.textSecondary,
                height: 1.4,
              ),
            ),
            if (widget.showSkipButton && widget.onSkip != null) ...[
              const SizedBox(height: 14),
              TextButton(
                onPressed: widget.onSkip,
                child: Text(widget.skipLabel),
              ),
            ],
          ],
        ),
      );
    }

    final bool isRejected = status == IdentityVerificationStatus.rejected ||
        status == IdentityVerificationStatus.needsResubmission;

    return ArmErrorShake(
      trigger: _errorShakeCount,
      child: ForgedSurfaceCard(
        key: const ValueKey<String>('face_video_verification_card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isRejected && rejectionReason != null) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.combatCrimson.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: tokens.combatCrimson.withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  'Resubmission needed: $rejectionReason',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.textPure,
                    height: 1.35,
                  ),
                ),
              ),
            ],
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tokens.primaryAccent.withValues(alpha: 0.14),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.65),
                      width: 1.3,
                    ),
                  ),
                  child: Icon(
                    Icons.videocam_rounded,
                    color: tokens.primaryAccent,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Live Face Verification',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 16.5,
                          color: tokens.textPure,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Quick 10-second front-camera video • No CNIC or OTP needed right now',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.recessedSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: tokens.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _tipRow(tokens, Icons.wb_sunny_outlined, 'Use good front lighting with no cap or sunglasses.'),
                  const SizedBox(height: 6),
                  _tipRow(tokens, Icons.face_retouching_natural_outlined, 'Keep your face centered, then turn slowly left and right.'),
                  const SizedBox(height: 6),
                  _tipRow(tokens, Icons.verified_user_outlined, 'Reviewed by ArmSphere Admin. Verified athletes unlock tournaments & referee eligibility.'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              key: const Key('record_face_video_button'),
              onPressed: _isUploading ? null : _recordFaceVideo,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: _recordedVideo != null
                    ? tokens.semanticEmerald
                    : tokens.primaryAccentLight,
                side: BorderSide(
                  color: _recordedVideo != null
                      ? tokens.semanticEmerald
                      : tokens.primaryAccent,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: Icon(
                _recordedVideo != null
                    ? Icons.check_circle_rounded
                    : Icons.fiber_manual_record_rounded,
                size: 18,
              ),
              label: Text(
                _recordedVideo != null
                    ? 'Video Ready (${_formatMb(_recordedSizeBytes)}) — Tap to Re-record'
                    : 'Record 10s Face Video',
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                key: const Key('face_video_consent_checkbox'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: tokens.primaryAccent,
                value: _privacyConsentAccepted,
                onChanged: _isUploading
                    ? null
                    : (v) => setState(() => _privacyConsentAccepted = v ?? false),
                title: Text(
                  'I consent to private Admin review of this short face video. Approved backups are archived offline by ArmSphere Administration and removed from cloud storage after backup.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.textSecondary,
                    height: 1.35,
                  ),
                ),
              ),
            ),
            if (_isUploading) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: _uploadProgress > 0 ? _uploadProgress : null,
                color: tokens.primaryAccent,
                backgroundColor: tokens.cardBorder,
                borderRadius: BorderRadius.circular(99),
              ),
              const SizedBox(height: 6),
              Text(
                'Uploading securely (${(_uploadProgress * 100).round()}%)...',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  color: tokens.textSecondary,
                ),
              ),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorMessage!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.combatCrimson,
                ),
              ),
            ],
            const SizedBox(height: 12),
            BiomechanicalPrimaryButton(
              label: isRejected
                  ? 'SUBMIT NEW FACE VIDEO'
                  : 'SUBMIT FOR VERIFICATION',
              icon: Icons.cloud_upload_outlined,
              state: _isUploading
                  ? ActionButtonState.loading
                  : ActionButtonState.idle,
              onPressed: _isUploading ? null : _submitVideo,
            ),
            if (widget.showSkipButton && widget.onSkip != null) ...[
              const SizedBox(height: 8),
              TextButton(
                key: const Key('face_video_skip_button'),
                onPressed: _isUploading ? null : widget.onSkip,
                child: Text(
                  widget.skipLabel,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w700,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tipRow(ArmSphereThemeTokens tokens, IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: tokens.primaryAccentLight),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              color: tokens.textSecondary,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}
