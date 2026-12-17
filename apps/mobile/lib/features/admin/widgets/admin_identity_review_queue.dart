// lib/features/admin/widgets/admin_identity_review_queue.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/high_stakes_action_guard.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/crystal_modal_sheet.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/status_chip.dart';
import '../../verification/models/verification_models.dart';
import '../../verification/providers/verification_provider.dart';
import 'admin_crystal_widgets.dart';

/// Admin Identity Review Queue embedded inside `AdminGovernanceScreen`.
///
/// Displays pending/reviewed Pakistani athlete identity submissions with:
/// - Profile summary, phone verification status, masked CNIC, legal name
///   (+ discrepancy flag), DOB + age, duplicate-candidate advisory (`name + DOB`
///   matches flagged for human review — never auto-rejected).
/// - Side-by-side zoomable CNIC front & live selfie photographs fetched via
///   short-lived (120s) backend-authorized signed URLs.
/// - Approve, Reject (mandatory reason), and Request Resubmission (reason +
///   target fields) actions guarded by `HighStakesActionGuard` and concurrency-
///   checked (`expectedReviewVersion`).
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

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  AdminIdentityQueueFilter get _currentFilter => AdminIdentityQueueFilter(
        status: _statusFilter,
        search: _searchQuery,
      );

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
    final reasonCtrl = TextEditingController();
    final Set<String> selectedFields = <String>{'CNIC_FRONT', 'LIVE_SELFIE'};
    bool isSubmitting = false;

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
            final bool canDecide = s.identityVerificationStatus ==
                IdentityVerificationStatus.pendingReview;

            Future<void> submitDecision(String decision) async {
              final reason = reasonCtrl.text.trim();
              if ((decision == 'REJECT' || decision == 'REQUEST_RESUBMISSION') &&
                  reason.length < 5) {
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
                        '$decision identity verification for ${s.applicantDisplayName} (${s.maskedCnic ?? 'CNIC'})',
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
                    );
                ref.invalidate(adminIdentityQueueProvider(_currentFilter));
                if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: Text(
                        'Decision recorded ($decision). Private images purged per retention policy.',
                      ),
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
              title: 'IDENTITY VERIFICATION REVIEW',
              subtitle:
                  '${s.applicantDisplayName} • ${s.maskedCnic ?? 'CNIC'} • ${s.identityVerificationStatus.displayLabel}',
              headerIcon: Icons.verified_user_rounded,
              secondaryActionLabel: 'Close',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Metadata & discrepancy checks
                  ElevatedActionCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _kv('Profile Display Name', s.profileNameSnapshot ?? s.applicantDisplayName),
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
                          'Name discrepancy flagged: Submitted CNIC legal name differs from profile display name. Verify before approving.',
                    ),
                  ],

                  if (s.duplicateCandidateIds.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _AdvisoryBanner(
                      color: tokens.combatCrimson,
                      icon: Icons.people_outline_rounded,
                      text:
                          'Duplicate-name/DOB advisory: ${s.duplicateCandidateIds.length} existing athlete(s) share this legal name + DOB. Review carefully — different people may share the same name and birth date.',
                    ),
                  ],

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

                  if (canDecide) ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: reasonCtrl,
                      maxLines: 3,
                      style: TextStyle(color: tokens.textPure, fontSize: 13),
                      decoration: CrystalModalSheet.inputDecoration(
                        labelText:
                            'Admin Reason / Notes (mandatory for Reject or Resubmission)',
                        tokens: tokens,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final f in const [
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
                            label: const Text(
                              'Approve',
                              style: TextStyle(fontWeight: FontWeight.w800),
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
                      label: const Text(
                        'Reject Submission',
                        style: TextStyle(fontWeight: FontWeight.w800),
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

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final queueAsync = ref.watch(adminIdentityQueueProvider(_currentFilter));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminCrystalSearchBar(
          controller: _searchCtrl,
          hintText: 'Search by athlete name, CNIC last-4, city, or province...',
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
            title: 'Could Not Load Identity Queue',
            description: err.toString(),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const AppEmptyState(
                icon: Icons.verified_user_outlined,
                title: 'No Identity Submissions',
                description:
                    'Athletes who submit Pakistani CNIC and live selfie verification appear here for authorized Admin review.',
              );
            }
            return Column(
              children: items.map((item) {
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
                          'CNIC: ${item.maskedCnic ?? '—'} • Legal: ${item.submittedFullName ?? '—'}',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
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
