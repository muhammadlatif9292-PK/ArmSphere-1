// lib/features/admin/widgets/admin_identity_review_queue.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/motion/armsphere_interaction_primitives.dart';
import '../../../core/security/high_stakes_action_guard.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/crystal_modal_sheet.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/providers/auth_provider.dart';
import '../../verification/models/verification_models.dart';
import '../../verification/providers/verification_provider.dart';
import 'admin_crystal_widgets.dart';

/// Admin Identity Review Queue embedded inside `AdminGovernanceScreen`.
///
/// Supports both:
/// - **Face Video Verification (`FACE_VIDEO`)**: short-lived (120s) signed video
///   playback/download link, human-readable filename, retention status, and
///   `SYSTEM_ADMIN` Cloud Backup ZIP script + confirmed cloud purge (athletes
///   remain permanently `VERIFIED` after cloud cleanup).
/// - **Legacy CNIC + Live Selfie (`CNIC_AND_SELFIE`)**: zoomable side-by-side
///   review images, discrepancy flags, and duplicate-name/DOB advisories.
///
/// `SYSTEM_ADMIN` may also override previously decided submissions with a
/// mandatory explanation (>= 5 chars) recorded in the audit ledger.
class AdminIdentityReviewQueue extends ConsumerStatefulWidget {
  const AdminIdentityReviewQueue({super.key});

  @override
  ConsumerState<AdminIdentityReviewQueue> createState() =>
      _AdminIdentityReviewQueueState();
}

class _AdminIdentityReviewQueueState
    extends ConsumerState<AdminIdentityReviewQueue> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _statusFilter = 'PENDING_REVIEW';
  String _searchQuery = '';

  // SYSTEM_ADMIN Cloud Backup & Cleanup state
  ApprovedFaceVideoBackupManifest? _backupManifest;
  bool _isExportingManifest = false;
  bool _confirmBackupDownloaded = false;
  bool _isPurgingVideos = false;
  String? _backupError;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  AdminIdentityQueueFilter get _currentFilter => AdminIdentityQueueFilter(
        status: _statusFilter,
        search: _searchQuery,
      );

  bool _isSystemAdminActive() {
    final auth = ref.read(authProvider);
    final role = (auth.activeRole ?? auth.userProfile?['role'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    return role == 'SYSTEM_ADMIN';
  }

  String _formatMb(int? bytes) {
    if (bytes == null || bytes <= 0) return '0.0 MB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _exportApprovedBackupManifest() async {
    setState(() {
      _isExportingManifest = true;
      _backupError = null;
      _confirmBackupDownloaded = false;
    });
    try {
      final manifest = await ref
          .read(verificationRepositoryProvider)
          .exportApprovedFaceVideosManifest();
      if (!mounted) return;
      setState(() {
        _backupManifest = manifest;
        _isExportingManifest = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isExportingManifest = false;
        _backupError = e.toString();
      });
    }
  }

  Future<void> _copyBackupScript() async {
    final script = _backupManifest?.powershellBackupScript ?? '';
    if (script.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: script));
    if (!mounted) return;
    final tokens = ArmSphereThemeTokens.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: const Text(
          'PowerShell ZIP backup script copied. Run it on Windows before purging.',
        ),
        backgroundColor: tokens.semanticEmerald,
      ),
    );
  }

  Future<void> _purgeBackedUpVideos() async {
    final manifest = _backupManifest;
    if (manifest == null || manifest.items.isEmpty || !_confirmBackupDownloaded) {
      return;
    }
    setState(() {
      _isPurgingVideos = true;
      _backupError = null;
    });
    try {
      final docIds = manifest.items.map((e) => e.documentId).toList();
      final repo = ref.read(verificationRepositoryProvider);
      const int maxBatchSize = 500;
      int purgedCount = 0;
      int failedCount = 0;
      for (int i = 0; i < docIds.length; i += maxBatchSize) {
        final end =
            (i + maxBatchSize < docIds.length) ? i + maxBatchSize : docIds.length;
        final chunk = docIds.sublist(i, end);
        final result = await repo.purgeBackedUpFaceVideos(
          documentIds: chunk,
          confirmDownloaded: true,
        );
        purgedCount += (result['purgedDocumentCount'] as num?)?.toInt() ?? 0;
        failedCount += (result['failedDocumentCount'] as num?)?.toInt() ?? 0;
      }
      ref.invalidate(adminIdentityQueueProvider(_currentFilter));
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      setState(() {
        _isPurgingVideos = false;
        _confirmBackupDownloaded = false;
        _backupManifest = failedCount > 0 ? manifest : null;
        if (failedCount > 0) {
          _backupError =
              '$failedCount video(s) could not be deleted from storage and remain active for retry.';
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            failedCount > 0
                ? 'Cleared $purgedCount video(s); $failedCount failed and stayed retryable.'
                : 'Cleared $purgedCount approved video(s) from cloud storage. Athletes remain VERIFIED.',
          ),
          backgroundColor: failedCount > 0
              ? tokens.semanticAmber
              : tokens.semanticEmerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isPurgingVideos = false;
        _backupError = e.toString();
      });
    }
  }

  Future<void> _openFaceVideoUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        final tokens = ArmSphereThemeTokens.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('Could not open video player link on this device.'),
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Could not open video link: $e'),
          backgroundColor: tokens.combatCrimson,
        ),
      );
    }
  }

  Future<void> _openReviewSheet(AdminIdentitySubmission item) async {
    AdminIdentitySubmissionDetail? detail;
    String? loadError;

    try {
      detail = await ref
          .read(verificationRepositoryProvider)
          .getAdminSubmissionDetail(item.submissionId);
    } catch (e) {
      loadError = e.toString();
    }

    if (!mounted) return;

    if (loadError != null || detail == null) {
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Could not open submission: ${loadError ?? 'Unknown error'}'),
          backgroundColor: tokens.combatCrimson,
        ),
      );
      return;
    }

    final resolvedDetail = detail;
    final bool isSystemAdmin = _isSystemAdminActive();
    final reasonCtrl = TextEditingController();
    final Set<String> selectedFields = <String>{
      if (resolvedDetail.summary.verificationMethod == 'FACE_VIDEO')
        'FACE_VIDEO'
      else ...<String>['CNIC_FRONT', 'LIVE_SELFIE'],
    };
    bool isSubmitting = false;
    bool overrideMode = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final tokens = ArmSphereThemeTokens.of(ctx);
            final s = resolvedDetail.summary;
            final bool isFaceVideo = s.verificationMethod == 'FACE_VIDEO' ||
                resolvedDetail.faceVideoFilename != null ||
                resolvedDetail.faceVideoUrl != null;
            final bool isPending = s.identityVerificationStatus ==
                IdentityVerificationStatus.pendingReview;
            final bool showDecisionControls =
                isPending || (isSystemAdmin && overrideMode);

            Future<void> submitDecision(String decision) async {
              final reason = reasonCtrl.text.trim();
              final bool requiresReason = overrideMode ||
                  decision == 'REJECT' ||
                  decision == 'REQUEST_RESUBMISSION';
              if (requiresReason && reason.length < 5) {
                ScaffoldMessenger.of(context).showSnackBar(
                  CrystalSnackBar(
                    content: const Text(
                      'Provide a clear explanation (at least 5 characters) for this decision.',
                    ),
                    backgroundColor: tokens.combatCrimson,
                  ),
                );
                return;
              }

              final guardResult = await ref
                  .read(highStakesActionGuardProvider)
                  .confirm(
                    context: ctx,
                    action: HighStakesActionType.adminAthleteVerification,
                    summary:
                        '${overrideMode ? 'OVERRIDE ' : ''}$decision verification for ${s.applicantDisplayName}',
                  );
              if (!guardResult.confirmed) {
                if (mounted && guardResult.message != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(content: Text(guardResult.message!)),
                  );
                }
                return;
              }

              setSheetState(() => isSubmitting = true);
              try {
                await ref
                    .read(verificationRepositoryProvider)
                    .reviewAdminSubmission(
                      submissionId: s.submissionId,
                      decision: decision,
                      reason: reason.isNotEmpty ? reason : null,
                      requestedFields: decision == 'REQUEST_RESUBMISSION'
                          ? selectedFields.toList()
                          : null,
                      expectedReviewVersion: s.reviewVersion,
                      overrideDecision: !isPending && overrideMode,
                    );
                ref.invalidate(adminIdentityQueueProvider(_currentFilter));
                if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                if (mounted) {
                  final String note = (isFaceVideo && decision == 'APPROVE')
                      ? 'Decision recorded (APPROVE). Face video stays in private cloud until you back up the ZIP and purge.'
                      : 'Decision recorded ($decision).';
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: Text(note),
                      backgroundColor: tokens.semanticEmerald,
                    ),
                  );
                }
              } catch (e) {
                setSheetState(() => isSubmitting = false);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: Text('Review failed: $e'),
                      backgroundColor: tokens.combatCrimson,
                    ),
                  );
                }
              }
            }

            return CrystalModalSheet(
              title: isFaceVideo
                  ? 'FACE VIDEO VERIFICATION REVIEW'
                  : 'IDENTITY VERIFICATION REVIEW',
              subtitle:
                  '${s.applicantDisplayName} • ${s.identityVerificationStatus.displayLabel}',
              headerIcon: isFaceVideo
                  ? Icons.videocam_rounded
                  : Icons.verified_user_rounded,
              secondaryActionLabel: 'Close',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevatedActionCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _kv(
                          'Method',
                          isFaceVideo ? '10s Live Face Video' : 'CNIC + Live Selfie',
                        ),
                        _kv(
                          'Athlete',
                          s.profileNameSnapshot ?? s.applicantDisplayName,
                        ),
                        if (isFaceVideo) ...[
                          _kv(
                            'Video Filename',
                            resolvedDetail.faceVideoFilename ??
                                s.faceVideoFilename ??
                                '—',
                          ),
                          _kv(
                            'File Size',
                            _formatMb(
                              resolvedDetail.faceVideoSizeBytes ??
                                  s.faceVideoSizeBytes,
                            ),
                          ),
                          _kv(
                            'Cloud Storage',
                            (resolvedDetail.faceVideoPurged || s.faceVideoPurged)
                                ? 'Purged after backup (verified status preserved)'
                                : 'Retained in private B2 until ZIP backup & purge',
                          ),
                        ] else ...[
                          _kv('CNIC Legal Name', s.submittedFullName ?? '—'),
                          _kv('Masked CNIC', s.maskedCnic ?? '—'),
                          _kv(
                            'Date of Birth / Age',
                            s.submittedDateOfBirth != null
                                ? '${s.submittedDateOfBirth!.toIso8601String().substring(0, 10)} (${s.currentAgeYears ?? '?'} yrs)'
                                : '—',
                          ),
                          _kv(
                            'WhatsApp Phone (Tier 1)',
                            '${s.phoneVerificationStatus.displayLabel} ${s.maskedPhoneNumber ?? ''}',
                          ),
                        ],
                        _kv(
                          'Region',
                          [s.city, s.province]
                              .where((e) => e != null && e.isNotEmpty)
                              .join(', '),
                        ),
                      ],
                    ),
                  ),

                  if (s.nameDiscrepancyFlag) ...[
                    const SizedBox(height: 10),
                    _AdvisoryBanner(
                      color: tokens.primaryAccent,
                      icon: Icons.warning_amber_rounded,
                      text:
                          'Name discrepancy flagged: Submitted legal name differs from profile display name. Verify before approving.',
                    ),
                  ],

                  if (s.duplicateCandidateIds.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _AdvisoryBanner(
                      color: tokens.combatCrimson,
                      icon: Icons.people_outline_rounded,
                      text:
                          'Duplicate-name/DOB advisory: ${s.duplicateCandidateIds.length} existing athlete(s) share this legal name + DOB. Review carefully.',
                    ),
                  ],

                  if (isFaceVideo) ...[
                    const SizedBox(height: 14),
                    Text(
                      'PRIVATE FACE VIDEO (SIGNED LINK • 120s EXPIRY)',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.primaryAccent,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ElevatedActionCard(
                      padding: const EdgeInsets.all(14),
                      child: resolvedDetail.faceVideoUrl != null &&
                              resolvedDetail.faceVideoUrl!.isNotEmpty
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.movie_outlined,
                                      size: 20,
                                      color: tokens.primaryAccentLight,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        resolvedDetail.faceVideoFilename ??
                                            'face-verification.mp4',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.textPure,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                ElevatedButton.icon(
                                  key: const Key('admin_play_face_video_button'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: tokens.primaryAccent,
                                    foregroundColor: tokens.isLight
                                        ? Colors.white
                                        : const Color(0xFF140E08),
                                  ),
                                  onPressed: () => _openFaceVideoUrl(
                                    resolvedDetail.faceVideoUrl!,
                                  ),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text(
                                    'Play / Download Face Video',
                                    style: TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            )
                          : Text(
                              (resolvedDetail.faceVideoPurged ||
                                      s.faceVideoPurged)
                                  ? 'Video was archived offline and cleared from cloud storage. Athlete verification decision remains intact.'
                                  : 'No private face video available for this submission.',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.textMuted,
                                height: 1.35,
                              ),
                            ),
                    ),
                  ],

                  if (!isFaceVideo ||
                      resolvedDetail.cnicImageUrl != null ||
                      resolvedDetail.selfieImageUrl != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      'SIDE-BY-SIDE PRIVATE REVIEW IMAGES (PINCH TO ZOOM)',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.primaryAccent,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _ZoomablePrivateImageTile(
                            label: 'CNIC FRONT',
                            imageUrl: resolvedDetail.cnicImageUrl,
                            purgedAt: s.imagesPurgedAt,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ZoomablePrivateImageTile(
                            label: 'LIVE SELFIE',
                            imageUrl: resolvedDetail.selfieImageUrl,
                            purgedAt: s.imagesPurgedAt,
                          ),
                        ),
                      ],
                    ),
                  ],

                  if (!isPending && isSystemAdmin) ...[
                    const SizedBox(height: 14),
                    Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile(
                        key: const Key('admin_override_decision_toggle'),
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: tokens.combatCrimson,
                        value: overrideMode,
                        onChanged: isSubmitting
                            ? null
                            : (v) => setSheetState(() => overrideMode = v),
                        title: Text(
                          'Override Current Decision (SYSTEM_ADMIN)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPure,
                          ),
                        ),
                        subtitle: Text(
                          'Requires a written reason (min 5 characters) logged to the audit ledger.',
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ],

                  if (showDecisionControls) ...[
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('admin_review_reason_field'),
                      controller: reasonCtrl,
                      maxLines: 3,
                      style: TextStyle(color: tokens.textPure, fontSize: 13),
                      decoration: CrystalModalSheet.inputDecoration(
                        labelText: overrideMode
                            ? 'Override Reason (mandatory, min 5 chars)'
                            : 'Admin Reason / Notes (mandatory for Reject or Resubmission)',
                        tokens: tokens,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final f in isFaceVideo
                            ? const ['FACE_VIDEO']
                            : const [
                                'CNIC_FRONT',
                                'LIVE_SELFIE',
                                'FULL_LEGAL_NAME',
                                'CNIC_NUMBER',
                                'DATE_OF_BIRTH',
                              ])
                          FilterChip(
                            label: Text(
                              f.replaceAll('_', ' '),
                              style: const TextStyle(fontSize: 10.5),
                            ),
                            selected: selectedFields.contains(f),
                            onSelected: (v) {
                              setSheetState(() {
                                if (v) {
                                  selectedFields.add(f);
                                } else {
                                  selectedFields.remove(f);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: tokens.semanticEmerald,
                              foregroundColor: tokens.isLight
                                  ? Colors.white
                                  : Colors.black,
                            ),
                            onPressed: isSubmitting
                                ? null
                                : () => submitDecision('APPROVE'),
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: Text(
                              overrideMode ? 'Force Approve' : 'Approve',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: tokens.primaryAccent,
                              foregroundColor: tokens.isLight
                                  ? Colors.white
                                  : Colors.black,
                            ),
                            onPressed: isSubmitting
                                ? null
                                : () => submitDecision('REQUEST_RESUBMISSION'),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text(
                              'Resubmit',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: tokens.combatCrimson,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: isSubmitting
                          ? null
                          : () => submitDecision('REJECT'),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: Text(
                        overrideMode ? 'Override & Decline' : 'Decline Submission',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _kv(String label, String value) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 135,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                color: tokens.textMuted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.textPure,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBackupPanel(ArmSphereThemeTokens tokens) {
    final manifest = _backupManifest;
    return ElevatedActionCard(
      key: const Key('admin_face_video_backup_panel'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.folder_zip_outlined, color: tokens.primaryAccent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'APPROVED FACE VIDEO BACKUP & CLOUD CLEANUP',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: tokens.primaryAccent,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Export a PowerShell script that downloads all approved videos straight from Backblaze B2 into a local ZIP archive. Only purge cloud copies after verifying the backup — athletes remain VERIFIED permanently.',
            style: TextStyle(
              fontSize: 11.5,
              color: tokens.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('admin_export_videos_manifest_button'),
            onPressed: _isExportingManifest ? null : _exportApprovedBackupManifest,
            icon: _isExportingManifest
                ? SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tokens.primaryAccent,
                    ),
                  )
                : const Icon(Icons.download_for_offline_outlined, size: 18),
            label: Text(
              manifest == null
                  ? 'Export Approved Videos (ZIP Script)'
                  : 'Refresh Backup Manifest',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          if (_backupError != null) ...[
            const SizedBox(height: 8),
            Text(
              _backupError!,
              style: TextStyle(
                fontSize: 11.5,
                color: tokens.combatCrimson,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (manifest != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.recessedSurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tokens.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${manifest.count} approved video(s) • ${_formatMb(manifest.totalSizeBytes)} in cloud',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: tokens.textPure,
                    ),
                  ),
                  if (manifest.items.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    for (final entry in manifest.items.take(6))
                      Text(
                        '• ${entry.recommendedFilename} (${_formatMb(entry.sizeBytes)})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: tokens.textSecondary,
                        ),
                      ),
                    if (manifest.items.length > 6)
                      Text(
                        '+ ${manifest.items.length - 6} more file(s)',
                        style: TextStyle(
                          fontSize: 11,
                          color: tokens.textMuted,
                        ),
                      ),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      key: const Key('admin_copy_backup_script_button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: tokens.primaryAccent,
                        foregroundColor: tokens.isLight
                            ? Colors.white
                            : const Color(0xFF140E08),
                      ),
                      onPressed: _copyBackupScript,
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text(
                        'Copy PowerShell ZIP Script',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        key: const Key('admin_confirm_backup_downloaded_checkbox'),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: tokens.combatCrimson,
                        value: _confirmBackupDownloaded,
                        onChanged: _isPurgingVideos
                            ? null
                            : (v) => setState(
                                  () => _confirmBackupDownloaded = v ?? false,
                                ),
                        title: Text(
                          'I downloaded and verified the local ZIP backup.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: tokens.textPure,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ArmHoldToConfirmButton(
                      key: const Key('admin_hold_purge_videos_button'),
                      label: 'HOLD TO PURGE CLOUD COPIES',
                      confirmedLabel: 'CLOUD COPIES PURGED',
                      busyLabel: 'PURGING...',
                      icon: Icons.delete_sweep_outlined,
                      accentColor: tokens.combatCrimson,
                      isEnabled: _confirmBackupDownloaded && !_isPurgingVideos,
                      isBusy: _isPurgingVideos,
                      onConfirmed: _purgeBackedUpVideos,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final bool isSystemAdmin = _isSystemAdminActive();
    final queueAsync = ref.watch(adminIdentityQueueProvider(_currentFilter));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isSystemAdmin) ...[
          _buildBackupPanel(tokens),
          const SizedBox(height: 14),
        ],
        AdminCrystalSearchBar(
          controller: _searchCtrl,
          hintText: 'Search by athlete name, filename, city, or province...',
          onChanged: (v) => setState(() => _searchQuery = v),
          onClear: () {
            _searchCtrl.clear();
            setState(() => _searchQuery = '');
          },
          filterOptions: const [
            'PENDING_REVIEW',
            'NEEDS_RESUBMISSION',
            'VERIFIED',
            'REJECTED',
            'ALL',
          ],
          selectedFilter: _statusFilter,
          onFilterSelected: (f) => setState(() => _statusFilter = f),
        ),
        const SizedBox(height: 14),
        queueAsync.when(
          loading: () => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: CircularProgressIndicator(color: tokens.primaryAccent),
            ),
          ),
          error: (err, _) => AppEmptyState(
            icon: Icons.error_outline_rounded,
            title: 'Could Not Load Verification Queue',
            description: err.toString(),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const AppEmptyState(
                icon: Icons.verified_user_outlined,
                title: 'No Verification Submissions',
                description:
                    'Athletes who submit a live face video appear here for Admin review.',
              );
            }
            return Column(
              children: items.map((item) {
                final isFaceVideo = item.verificationMethod == 'FACE_VIDEO' ||
                    item.faceVideoFilename != null ||
                    item.hasFaceVideo;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ElevatedActionCard(
                    onTap: () => _openReviewSheet(item),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                item.applicantDisplayName,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.textPure,
                                ),
                              ),
                            ),
                            item.identityVerificationStatus ==
                                    IdentityVerificationStatus.verified
                                ? const StatusChip.success(label: 'VERIFIED')
                                : (item.identityVerificationStatus ==
                                        IdentityVerificationStatus.pendingReview
                                    ? const StatusChip.warning(label: 'PENDING')
                                    : StatusChip.info(
                                        label: item.identityVerificationStatus
                                            .apiValue
                                            .replaceAll('_', ' '),
                                      )),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isFaceVideo
                              ? '${item.faceVideoFilename ?? 'Face video submission'} • ${_formatMb(item.faceVideoSizeBytes)}'
                              : 'CNIC: ${item.maskedCnic ?? '—'} • Legal: ${item.submittedFullName ?? '—'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            StatusChip.info(
                              label: isFaceVideo ? 'FACE VIDEO' : 'CNIC + SELFIE',
                            ),
                            if (item.faceVideoPurged)
                              const StatusChip.success(label: 'BACKED UP & PURGED'),
                            if (item.nameDiscrepancyFlag)
                              const StatusChip.warning(label: 'NAME MISMATCH'),
                            if (item.duplicateCandidateIds.isNotEmpty)
                              StatusChip.warning(
                                label:
                                    '${item.duplicateCandidateIds.length} NAME+DOB MATCH',
                              ),
                            if (item.province != null &&
                                item.province!.isNotEmpty)
                              StatusChip.info(label: item.province!),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}

class _AdvisoryBanner extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String text;
  const _AdvisoryBanner({
    required this.color,
    required this.icon,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                color: tokens.textPure,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoomablePrivateImageTile extends StatelessWidget {
  final String label;
  final String? imageUrl;
  final DateTime? purgedAt;

  const _ZoomablePrivateImageTile({
    required this.label,
    required this.imageUrl,
    required this.purgedAt,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: tokens.textMuted,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 160,
          width: double.infinity,
          decoration: BoxDecoration(
            color: tokens.recessedSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.cardBorder),
          ),
          child: imageUrl != null && imageUrl!.isNotEmpty
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 4.0,
                    child: Image.network(
                      imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Center(
                        child: Text(
                          'Image unavailable',
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      purgedAt != null
                          ? 'Purged after review'
                          : 'No private image',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
