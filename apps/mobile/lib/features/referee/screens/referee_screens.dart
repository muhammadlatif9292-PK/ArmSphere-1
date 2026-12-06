import 'dart:ui' show FontFeature;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/api/offline_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/providers/referee_provider.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/live_matches_provider.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/rankings_provider.dart';
import '../../../core/providers/social_provider.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../tournament/services/tournament_offline_store.dart';
import '../widgets/live_scorepad_controller.dart';
import '../../../core/widgets/crystal_toast.dart';

const List<String> _kScoreOptions = ['3-0', '3-1', '3-2', '2-3', '1-3', '0-3'];

class RefereeMatchConflictResolution {
  final String submissionMode; // 'OVERRIDE' | 'NEXT_ROUND' | 'CANCEL'
  final String? targetMatchId;
  final String? overrideReason;

  const RefereeMatchConflictResolution({
    required this.submissionMode,
    this.targetMatchId,
    this.overrideReason,
  });
}

ApiException? extractRefereeApiException(Object error) {
  if (error is ApiException) return error;
  if (error is DioException && error.error is ApiException) {
    return error.error as ApiException;
  }
  return null;
}

String _formatRelativeRecordedTime(dynamic rawDate) {
  if (rawDate == null) return 'recently';
  final parsed = DateTime.tryParse(rawDate.toString());
  if (parsed == null) return 'recently';
  final diff = DateTime.now().difference(parsed);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

/// Opaque G6 Smart Duplicate / Rematch / Override Dialog
/// Strict Referee-role aesthetic: obsidian surface (#0E131D / AppTheme.overlayG6Surface),
/// 1px border (AppTheme.overlayG6Border), subtle deep crimson status tag (#E23B3B at 0.14 alpha),
/// crisp white/grey typography, and restrained 24k gold primary CTA.
Future<RefereeMatchConflictResolution?> showRefereeMatchConflictDialog(
  BuildContext context, {
  Map<String, dynamic>? existingMatch,
  String? fallbackAthleteAName,
  String? fallbackAthleteBName,
  String? fallbackArm,
  String? conflictMessage,
  bool canOverride = true,
  bool canRecordNextRound = false,
  bool startExpandedOverride = false,
}) async {
  final existing = existingMatch ?? const <String, dynamic>{};
  final targetMatchId = (existing['id'] ?? existing['matchId'])?.toString();
  final athleteAName = (existing['challengerName'] ??
          existing['athleteAName'] ??
          fallbackAthleteAName ??
          'Athlete A')
      .toString();
  final athleteBName = (existing['opponentName'] ??
          existing['athleteBName'] ??
          fallbackAthleteBName ??
          'Athlete B')
      .toString();
  final armRaw = (existing['arm'] ?? fallbackArm ?? 'RIGHT').toString().toUpperCase();
  final armLabel = armRaw.contains('LEFT') ? 'Left Arm' : 'Right Arm';
  final scoreLine = (existing['scoreLine'] ?? existing['score'] ?? '3-0').toString();
  final winnerName = (existing['winnerName'] ??
          (existing['winnerId'] != null &&
                  existing['winnerId'].toString() ==
                      existing['challengerId']?.toString()
              ? athleteAName
              : (existing['winnerId'] != null &&
                      existing['winnerId'].toString() ==
                          existing['opponentId']?.toString()
                  ? athleteBName
                  : 'Recorded Winner')))
      .toString();
  final recordedAgo = _formatRelativeRecordedTime(
    existing['completedAt'] ?? existing['createdAt'],
  );

  final reasonController = TextEditingController();
  bool isOverrideExpanded = startExpandedOverride;
  String? reasonError;

  return showDialog<RefereeMatchConflictResolution>(
    context: context,
    barrierDismissible: false,
    barrierColor: AppTheme.overlayG6Barrier,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return Dialog(
            backgroundColor: AppTheme.overlayG6Surface,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: AppTheme.overlayG6Border, width: 1.0),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header Row
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE23B3B).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(0xFFE23B3B).withValues(alpha: 0.45),
                            width: 1.0,
                          ),
                        ),
                        child: const Icon(
                          Icons.gavel_rounded,
                          color: Color(0xFFE23B3B),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Recent Match Detected',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: Color(0xFFF8FAFC),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              canOverride
                                  ? '48-Hour Official Override Window Active'
                                  : 'Official Match Lock Active',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  if (conflictMessage != null && conflictMessage.trim().isNotEmpty) ...[
                    Text(
                      conflictMessage.trim(),
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: Color(0xFFCBD5E1),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Summary Box
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141A26),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFE23B3B).withValues(alpha: 0.35),
                        width: 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE23B3B).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: const Color(0xFFE23B3B).withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                armLabel.toUpperCase(),
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFE23B3B),
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'Recorded $recordedAgo',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF94A3B8),
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$athleteAName vs $athleteBName',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: Color(0xFFF8FAFC),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '$armLabel • Score: $scoreLine • Winner: $winnerName • Recorded $recordedAgo',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFCBD5E1),
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Primary Action: Override Result (expandable required reason input)
                  if (canOverride) ...[
                    if (!isOverrideExpanded)
                      OutlinedButton.icon(
                        key: const ValueKey('referee_conflict_expand_override_btn'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFFD4AF37).withValues(alpha: 0.12),
                          foregroundColor: const Color(0xFFD4AF37),
                          side: const BorderSide(color: Color(0xB3D4AF37), width: 1.2),
                          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setModalState(() {
                            isOverrideExpanded = true;
                          });
                        },
                        icon: const Icon(Icons.edit_note_rounded, size: 19),
                        label: const Text(
                          'Override Result',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      )
                    else ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF141A26),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0x80D4AF37),
                            width: 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Reason for Override *',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFD4AF37),
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              key: const ValueKey('referee_override_reason_input'),
                              controller: reasonController,
                              maxLines: 3,
                              minLines: 2,
                              style: const TextStyle(
                                color: Color(0xFFF8FAFC),
                                fontSize: 13,
                              ),
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: const Color(0xFF0E131D),
                                hintText:
                                    'e.g., Incorrect winner tapped, score correction after table review',
                                hintStyle: const TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 12,
                                ),
                                errorText: reasonError,
                                contentPadding: const EdgeInsets.all(12),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(
                                    color: AppTheme.overlayG6Border,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFD4AF37),
                                  ),
                                ),
                              ),
                              onChanged: (_) {
                                if (reasonError != null) {
                                  setModalState(() => reasonError = null);
                                }
                              },
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              key: const ValueKey('referee_confirm_override_btn'),
                              style: OutlinedButton.styleFrom(
                                backgroundColor:
                                    const Color(0xFFD4AF37).withValues(alpha: 0.16),
                                foregroundColor: const Color(0xFFD4AF37),
                                side: const BorderSide(
                                  color: Color(0xFFD4AF37),
                                  width: 1.2,
                                ),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () {
                                final trimmed = reasonController.text.trim();
                                if (trimmed.length < 5) {
                                  setModalState(() {
                                    reasonError =
                                        'Enter an override reason (minimum 5 characters).';
                                  });
                                  return;
                                }
                                HapticFeedback.mediumImpact();
                                Navigator.of(dialogCtx).pop(
                                  RefereeMatchConflictResolution(
                                    submissionMode: 'OVERRIDE',
                                    targetMatchId: targetMatchId,
                                    overrideReason: trimmed,
                                  ),
                                );
                              },
                              icon: const Icon(Icons.verified_rounded, size: 18),
                              label: const Text(
                                'Confirm Override',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                  ],

                  // Conditional Secondary Action: Record as Next-Round Match (ONLY when canRecordNextRound == true)
                  if (canRecordNextRound) ...[
                    OutlinedButton.icon(
                      key: const ValueKey('referee_record_next_round_btn'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: const Color(0xFF141A26),
                        foregroundColor: const Color(0xFFF8FAFC),
                        side: const BorderSide(
                          color: AppTheme.overlayG6Border,
                          width: 1.0,
                        ),
                        padding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(dialogCtx).pop(
                          const RefereeMatchConflictResolution(
                            submissionMode: 'NEXT_ROUND',
                          ),
                        );
                      },
                      icon: const Icon(
                        Icons.fast_forward_rounded,
                        size: 18,
                        color: Color(0xFFCBD5E1),
                      ),
                      label: const Text(
                        'Record as Next-Round Match',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Tertiary Action: Cancel
                  TextButton(
                    key: const ValueKey('referee_conflict_cancel_btn'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF94A3B8),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: () {
                      Navigator.of(dialogCtx).pop(
                        const RefereeMatchConflictResolution(
                          submissionMode: 'CANCEL',
                        ),
                      );
                    },
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Offline Sync Conflict Resolution Banner:
/// Shown whenever a queued offline match submission received HTTP 409 (`CONFLICT_NEEDS_REVIEW`)
/// during background sync, allowing the referee to resolve via the opaque G6 dialog.
class RefereeOfflineConflictNoticeBanner extends ConsumerStatefulWidget {
  const RefereeOfflineConflictNoticeBanner({super.key});

  @override
  ConsumerState<RefereeOfflineConflictNoticeBanner> createState() =>
      _RefereeOfflineConflictNoticeBannerState();
}

class _RefereeOfflineConflictNoticeBannerState
    extends ConsumerState<RefereeOfflineConflictNoticeBanner> {
  Future<void> _reviewConflictItem(Map<String, dynamic> item) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty) return;

    final payload = item['payload'] is Map
        ? Map<String, dynamic>.from(item['payload'] as Map)
        : const <String, dynamic>{};
    final rawConflict = item['conflictPayload'] ?? item['conflictData'];
    final conflictData = rawConflict is Map
        ? Map<String, dynamic>.from(rawConflict)
        : const <String, dynamic>{};
    final existingMatch = conflictData['existingMatch'] is Map
        ? Map<String, dynamic>.from(conflictData['existingMatch'] as Map)
        : payload;

    final resolution = await showRefereeMatchConflictDialog(
      context,
      existingMatch: existingMatch,
      fallbackAthleteAName: (payload['challengerName'] ??
              payload['athleteAName'] ??
              'Corner Red')
          .toString(),
      fallbackAthleteBName: (payload['opponentName'] ??
              payload['athleteBName'] ??
              'Corner White')
          .toString(),
      fallbackArm: (payload['arm'] ?? 'RIGHT').toString(),
      conflictMessage: (conflictData['detail'] ?? conflictData['message'])
              ?.toString() ??
          'A queued offline result conflicted with an already-recorded match on the server.',
      canOverride: conflictData['canOverride'] != false,
      canRecordNextRound: conflictData['canRecordNextRound'] == true,
    );

    if (resolution == null || !mounted) return;
    final hive = ref.read(hiveStorageProvider);

    if (resolution.submissionMode == 'CANCEL') {
      await hive.removeQueueItem(id);
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('Conflicted offline match draft discarded.'),
            backgroundColor: AppTheme.textMuted,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    final resolvedTargetMatchId =
        resolution.targetMatchId ?? existingMatch['id']?.toString();
    final nextIdempotencyKey =
        'idem_resolve_${id}_${resolution.submissionMode}_${DateTime.now().millisecondsSinceEpoch}';
    final updatedPayload = <String, dynamic>{
      ...payload,
      'submissionMode': resolution.submissionMode,
      if (resolution.overrideReason != null &&
          resolution.overrideReason!.trim().isNotEmpty)
        'overrideReason': resolution.overrideReason!.trim(),
      if (resolvedTargetMatchId != null && resolvedTargetMatchId.isNotEmpty)
        'targetMatchId': resolvedTargetMatchId,
      'idempotencyKey': nextIdempotencyKey,
    };

    await hive.updateQueueItemForResolution(
      id,
      updatedPayload,
      newIdempotencyKey: nextIdempotencyKey,
    );

    try {
      await ref.read(offlineSyncManagerProvider).syncQueue();
      await AdminCrossAppSync.syncMatchMutations(ref);
    } catch (_) {}

    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            resolution.submissionMode == 'OVERRIDE'
                ? 'Offline override synced and previous ELO reversed.'
                : 'Offline next-round match result synced.',
          ),
          backgroundColor: AppTheme.emerald,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hive = ref.watch(hiveStorageProvider);
    final conflicted = hive.getConflictedQueueItems();
    if (conflicted.isEmpty) return const SizedBox.shrink();

    final firstItem = conflicted.first;
    final rawConflict =
        firstItem['conflictPayload'] ?? firstItem['conflictData'];
    final conflictData = rawConflict is Map
        ? Map<String, dynamic>.from(rawConflict)
        : const <String, dynamic>{};
    final detail = (conflictData['detail'] ?? conflictData['message'])
            ?.toString() ??
        'A queued offline match submission requires referee review (recent match detected).';

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.overlayG6Surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFE23B3B).withValues(alpha: 0.45),
            width: 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE23B3B).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: const Color(0xFFE23B3B).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    'SYNC REVIEW NEEDED (${conflicted.length})',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFE23B3B),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const Spacer(),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF94A3B8),
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  onPressed: () async {
                    final id = firstItem['id']?.toString() ?? '';
                    if (id.isNotEmpty) {
                      await hive.removeQueueItem(id);
                      if (mounted) setState(() {});
                    }
                  },
                  child: const Text(
                    'Discard',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              detail,
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFFF8FAFC),
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('referee_resolve_offline_conflict_btn'),
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xFFD4AF37).withValues(alpha: 0.14),
                foregroundColor: const Color(0xFFD4AF37),
                side: const BorderSide(color: Color(0xB3D4AF37), width: 1.1),
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => _reviewConflictItem(firstItem),
              icon: const Icon(Icons.gavel_rounded, size: 17),
              label: const Text(
                'Review & Resolve Conflict',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

StatusType _resolveMatchStatusType(String status) {
  switch (status.toUpperCase()) {
    case 'COMPLETED':
    case 'DONE':
      return StatusType.success;
    case 'OVERRIDDEN':
      return StatusType.error;
    case 'CALLED':
      return StatusType.info;
    case 'READY':
      return StatusType.warning;
    case 'BYE':
    default:
      return StatusType.neutral;
  }
}

StatusType _resolveCertStatusType(String status) {
  switch (status.toUpperCase()) {
    case 'ACTIVE':
      return StatusType.success;
    case 'REVOKED':
      return StatusType.error;
    default:
      return StatusType.neutral;
  }
}

/// Referee Dashboard — Shows ONLY the Tournament Table Assignments in which
/// the current referee is selected (showing Organization Name, Tournament Name,
/// and Table Number). Clicking an assignment opens the simple 2-Athlete QR Scanner
/// workflow that verifies the pair after the 2nd QR scan and either shows Red Errors
/// (if already done, wrong table, or matchup does not exist) or unlocks Result Submission.
class RefereeDashboardScreen extends ConsumerStatefulWidget {
  const RefereeDashboardScreen({super.key});

  @override
  ConsumerState<RefereeDashboardScreen> createState() =>
      _RefereeDashboardScreenState();
}

class _RefereeDashboardScreenState
    extends ConsumerState<RefereeDashboardScreen> {
  Map<String, dynamic>? _activeAssignment;

  // 2-Step QR Scanning State (1st Athlete QR -> 2nd Athlete QR)
  Map<String, dynamic>? _scannedAthlete1;
  String? _scannedRaw1;
  String? _scan1Error;

  Map<String, dynamic>? _scannedAthlete2;
  String? _scannedRaw2;

  RefereePreMatchValidationResult? _validationResult;
  String _selectedWinSide = 'A';
  bool _isWalkoverForfeit = false;
  String _scoreLine = '3-0';
  final Set<String> _localSubmittedMatchLocks = <String>{};
  String? _lastConfirmedSubmissionMessage;
  String? _lastUserId;

  void _resetScannedAthletes({bool keepConfirmation = false}) {
    setState(() {
      _scannedAthlete1 = null;
      _scannedRaw1 = null;
      _scan1Error = null;
      _scannedAthlete2 = null;
      _scannedRaw2 = null;
      _validationResult = null;
      _selectedWinSide = 'A';
      _isWalkoverForfeit = false;
      _scoreLine = '3-0';
      if (!keepConfirmation) {
        _lastConfirmedSubmissionMessage = null;
      }
    });
  }

  void _handleSingleAthleteQrScanned({
    required int slotNumber,
    required String rawQrInput,
    required Map<String, dynamic> tournament,
    required int assignedTableNumber,
    required String assignedTableName,
  }) {
    final clean = rawQrInput.trim();
    if (clean.isEmpty) return;

    final resolved = TournamentOfflineStore.resolveAthleteFromQrOrQuery(
      tournament: tournament,
      rawInput: clean,
    );

    if (slotNumber == 1) {
      // Step 1: Only scan 1st athlete. Do NOT show matchup or run pair validation yet.
      setState(() {
        _lastConfirmedSubmissionMessage = null;
        _scannedRaw1 = clean;
        _scannedAthlete1 = resolved;
        _scan1Error = resolved == null
            ? 'This QR code ("$clean") does not match any registered athlete in this tournament.'
            : null;
        _scannedAthlete2 = null;
        _scannedRaw2 = null;
        _validationResult = null;
      });
      return;
    }

    // Step 2: 2nd Athlete QR scanned -> Now verify both athletes against all matchups & table!
    final hive = ref.read(hiveStorageProvider);
    final tId = (tournament['id'] ?? '').toString();
    final primaryQuery = _scannedRaw1 ??
        (_scannedAthlete1?['athleteName'] ?? _scannedAthlete1?['id'] ?? '')
            .toString();

    final res = TournamentOfflineStore.validatePreMatchForReferee(
      tournament: tournament,
      assignedTableNumber: assignedTableNumber,
      assignedTableName: assignedTableName,
      primaryInput: primaryQuery,
      secondaryInput: clean,
    );

    setState(() {
      _lastConfirmedSubmissionMessage = null;
      _scannedRaw2 = clean;
      _scannedAthlete2 = resolved;
      _validationResult = res;
      _selectedWinSide = 'A';
      _isWalkoverForfeit = false;
      _scoreLine = '3-0';
      if (res.matchedBout != null) {
        final mId = (res.matchedBout!['id'] ?? '').toString();
        if (TournamentOfflineStore.isMatchSubmissionLocked(hive, tId, mId)) {
          _localSubmittedMatchLocks.add('$tId::$mId');
        }
      }
    });
  }

  Future<void> _openSingleAthleteQrScannerModal({
    required BuildContext context,
    required int slotNumber,
    required Map<String, dynamic> tournament,
    required int assignedTableNumber,
    required String assignedTableName,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.mediumImpact();

    final applied = (tournament['appliedAthletes'] is List)
        ? (tournament['appliedAthletes'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final qrTextCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0D111A),
      barrierColor: Colors.black.withValues(alpha: 0.82),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: Color(0x66D4AF37), width: 1.3),
      ),
      builder: (ctx) {
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              18,
              18,
              MediaQuery.viewInsetsOf(ctx).bottom + 24,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.82,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.goldPrimary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.goldPrimary.withValues(alpha: 0.6),
                          ),
                        ),
                        child: const Icon(
                          Icons.qr_code_scanner_rounded,
                          color: AppTheme.goldPrimary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              slotNumber == 1
                                  ? 'SCAN 1ST ATHLETE QR CODE'
                                  : 'SCAN 2ND ATHLETE QR CODE',
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              slotNumber == 1
                                  ? 'Scan the first athlete at $assignedTableName'
                                  : 'Scan the opponent athlete at $assignedTableName to verify matchup',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // QR Code Input / Hardware Scanner Field
                  TextField(
                    controller: qrTextCtrl,
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: const Color(0xFF141A26),
                      labelText: 'Scan or Enter Athlete QR Code',
                      hintText: 'ARMSPHERE-ATHLETE-QR:...',
                      prefixIcon: const Icon(
                        Icons.qr_code_2_rounded,
                        color: AppTheme.goldPrimary,
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(
                          Icons.check_circle_rounded,
                          color: AppTheme.emerald,
                        ),
                        onPressed: () {
                          final val = qrTextCtrl.text.trim();
                          if (val.isNotEmpty) {
                            Navigator.of(ctx).pop();
                            _handleSingleAthleteQrScanned(
                              slotNumber: slotNumber,
                              rawQrInput: val,
                              tournament: tournament,
                              assignedTableNumber: assignedTableNumber,
                              assignedTableName: assignedTableName,
                            );
                          }
                        },
                      ),
                    ),
                    onSubmitted: (val) {
                      if (val.trim().isNotEmpty) {
                        Navigator.of(ctx).pop();
                        _handleSingleAthleteQrScanned(
                          slotNumber: slotNumber,
                          rawQrInput: val.trim(),
                          tournament: tournament,
                          assignedTableNumber: assignedTableNumber,
                          assignedTableName: assignedTableName,
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 14),

                  Text(
                    slotNumber == 1
                        ? 'TAP AN ATHLETE QR BADGE TO SCAN 1ST ATHLETE'
                        : 'TAP AN ATHLETE QR BADGE TO SCAN 2ND ATHLETE',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.7,
                      color: AppTheme.goldPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Individual Athlete QR Badges (NO matchups shown here!)
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: applied.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final ath = applied[idx];
                        final athName = (ath['athleteName'] ??
                                ath['name'] ??
                                'Athlete ${idx + 1}')
                            .toString();
                        final athUserId = (ath['userId'] ??
                                ath['athleteId'] ??
                                ath['id'] ??
                                'ath-$idx')
                            .toString();
                        final qrPayload = (ath['profileQrCode'] ??
                                ath['settingsIdentityQr'] ??
                                TournamentOfflineStore
                                    .buildSettingsAthleteIdentityQr(
                                  athleteId: athUserId,
                                ))
                            .toString();
                        final isAlreadySlot1 = slotNumber == 2 &&
                            (_scannedAthlete1?['id']?.toString() ==
                                    ath['id']?.toString() ||
                                _scannedAthlete1?['athleteName']?.toString() ==
                                    athName);

                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141923),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isAlreadySlot1
                                  ? AppTheme.goldPrimary.withValues(alpha: 0.45)
                                  : const Color(0x28FFFFFF),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: AppTheme.obsidian,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: AppTheme.goldPrimary
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.qr_code_2_rounded,
                                  color: AppTheme.goldPrimary,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      athName,
                                      style: const TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13.5,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    if (isAlreadySlot1)
                                      const Text(
                                        'Scanned as 1st Athlete',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.goldPrimary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.goldPrimary,
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  minimumSize: Size.zero,
                                ),
                                onPressed: () {
                                  Navigator.of(ctx).pop();
                                  _handleSingleAthleteQrScanned(
                                    slotNumber: slotNumber,
                                    rawQrInput: qrPayload,
                                    tournament: tournament,
                                    assignedTableNumber: assignedTableNumber,
                                    assignedTableName: assignedTableName,
                                  );
                                },
                                icon: const Icon(
                                  Icons.qr_code_scanner_rounded,
                                  size: 15,
                                ),
                                label: const Text(
                                  'SCAN QR',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleOfflineSafeRefereeSubmit({
    required Map<String, dynamic> assignment,
    required Map<String, dynamic> bout,
    required List<Map<String, dynamic>> serverEvents,
    String submissionMode = 'NORMAL',
    String? overrideReason,
  }) async {
    final tId = (assignment['tournamentId'] ?? '').toString();
    final mId = (bout['id'] ?? '').toString();
    final lockKey = '$tId::$mId';
    final hive = ref.read(hiveStorageProvider);
    final isOverride = submissionMode.toUpperCase() == 'OVERRIDE';

    if (!isOverride &&
        (_localSubmittedMatchLocks.contains(lockKey) ||
            TournamentOfflineStore.isMatchSubmissionLocked(hive, tId, mId))) {
      return;
    }

    setState(() {
      _localSubmittedMatchLocks.add(lockKey);
    });
    HapticFeedback.heavyImpact();

    final winnerId = _selectedWinSide == 'A'
        ? (bout['athleteAId'] ?? bout['player1Id'] ?? '').toString()
        : (bout['athleteBId'] ?? bout['player2Id'] ?? '').toString();
    final winnerName = _selectedWinSide == 'A'
        ? (bout['athleteAName'] ?? bout['player1Name'] ?? 'Athlete 1')
            .toString()
        : (bout['athleteBName'] ?? bout['player2Name'] ?? 'Athlete 2')
            .toString();

    OfflineSyncManager? syncManager;
    try {
      syncManager = ref.read(offlineSyncManagerProvider);
    } catch (_) {}

    final result =
        await TournamentOfflineStore.submitRefereeMatchResultOfflineSafe(
      hive: hive,
      syncManager: syncManager,
      tournamentId: tId,
      match: bout,
      matchupId: mId,
      winnerId: winnerId,
      winnerName: winnerName,
      winMethod: _isWalkoverForfeit ? 'FORFEIT_INJURY' : 'NORMAL',
      forfeitReason:
          _isWalkoverForfeit ? 'Forfeit / Injury Walkover' : null,
      scoreLine: _isWalkoverForfeit ? 'Forfeit / Injury' : _scoreLine,
      refereeId: (assignment['refereeId'] ?? 'ref_local').toString(),
      refereeName: (assignment['refereeName'] ?? 'Referee').toString(),
      assignedTableNumber:
          (assignment['assignedTableNumber'] as num?)?.toInt() ?? 1,
      submissionMode: isOverride ? 'OVERRIDE' : 'NORMAL',
      overrideReason: overrideReason,
    );

    await AdminCrossAppSync.syncMatchMutations(ref);

    final refreshedAssignments = TournamentOfflineStore.getRefereeAssignments(
      hive: hive,
      userProfile: ref.read(authProvider).userProfile,
      serverEvents: serverEvents,
    );
    final updatedAssignment = refreshedAssignments
        .where((a) =>
            a['tournamentId'] == tId &&
            a['assignedTableNumber'] == assignment['assignedTableNumber'])
        .firstOrNull;

    if (mounted) {
      final actionLabel =
          isOverride ? 'Match Result Overridden' : 'Match Result Submitted';
      setState(() {
        if (updatedAssignment != null) {
          _activeAssignment = updatedAssignment;
        } else if (result['updatedTournament'] is Map) {
          _activeAssignment = {
            ...assignment,
            'tournament': result['updatedTournament'],
          };
        }
        _scannedAthlete1 = null;
        _scannedRaw1 = null;
        _scan1Error = null;
        _scannedAthlete2 = null;
        _scannedRaw2 = null;
        _validationResult = null;
        _lastConfirmedSubmissionMessage =
            '$actionLabel • Winner: $winnerName (${_isWalkoverForfeit ? "Forfeit / Injury" : _scoreLine})';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            '$actionLabel • Winner: $winnerName (${_isWalkoverForfeit ? "Forfeit / Injury" : _scoreLine})',
          ),
          backgroundColor: AppTheme.emerald,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildRefereeTableConsole(
    BuildContext context,
    Map<String, dynamic> assignment,
    List<Map<String, dynamic>> serverEvents,
  ) {
    final hive = ref.read(hiveStorageProvider);
    final tId = (assignment['tournamentId'] ?? '').toString();
    final tableNumber =
        (assignment['assignedTableNumber'] as num?)?.toInt() ?? 1;
    final assignedTableName =
        (assignment['assignedTableName'] ?? 'Table $tableNumber').toString();
    final tableCount =
        ((assignment['tableCount'] as num?)?.toInt() ?? 1).clamp(1, 12);

    final tournament = TournamentOfflineStore.getReleasedTournamentById(
          hive: hive,
          tournamentId: tId,
          serverEvents: serverEvents,
        ) ??
        Map<String, dynamic>.from(assignment['tournament'] as Map? ?? {});

    final allMatches = TournamentOfflineStore.flattenAllMatches(tournament)
        .where((m) => m['isBye'] != true)
        .toList();

    final myTablePending = allMatches
        .where((m) =>
            (m['status'] ?? 'PENDING').toString().toUpperCase() == 'PENDING' &&
            (tableCount == 1 ||
                ((m['tableNumber'] as num?)?.toInt() ?? 1) == tableNumber ||
                (m['assignedTable'] ?? 'Table 1').toString().toLowerCase() ==
                    assignedTableName.toLowerCase()))
        .toList();

    final myTableDone = allMatches
        .where((m) =>
            (m['status'] ?? 'PENDING').toString().toUpperCase() == 'DONE' &&
            (tableCount == 1 ||
                ((m['tableNumber'] as num?)?.toInt() ?? 1) == tableNumber ||
                (m['assignedTable'] ?? 'Table 1').toString().toLowerCase() ==
                    assignedTableName.toLowerCase()))
        .toList();

    final orgName = (tournament['organizationName'] ??
            assignment['organizationName'] ??
            'Organization')
        .toString();
    final tournamentTitle =
        (tournament['name'] ?? assignment['tournamentName'] ?? 'Tournament')
            .toString();

    final bool bothScanned = _scannedRaw1 != null && _scannedRaw2 != null;
    final validation = _validationResult;
    final bool hasRedError = _scan1Error != null ||
        (bothScanned && (validation == null || !validation.allowedToPlay));
    final bool isMatchVerified =
        bothScanned && validation != null && validation.allowedToPlay;
    final validatedBout = validation?.matchedBout;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Simple, Clean Assignment Summary Card (Organization, Tournament Name, Table Number, Queued Count)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF171D29), Color(0xFF0C0F16)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: AppTheme.goldPrimary.withValues(alpha: 0.55),
              width: 1.3,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      orgName.toUpperCase(),
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: AppTheme.goldPrimary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.goldPrimary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.goldPrimary),
                    ),
                    child: Text(
                      'TABLE $tableNumber',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: AppTheme.goldPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tournamentTitle,
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w900,
                  fontSize: 19,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.cyan.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppTheme.cyan.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Text(
                      '${myTablePending.length} Matches Queued on Table $tableNumber',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.cyan,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.emerald.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppTheme.emerald.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Text(
                      '${myTableDone.length} Completed',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.emerald,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. Last Submitted Confirmation Banner (if a match was just submitted)
        if (_lastConfirmedSubmissionMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0E2B20),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.emerald, width: 1.3),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: AppTheme.emerald,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _lastConfirmedSubmissionMessage!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // 3. 2-Step Athlete QR Scanner Console (Scan 1st Athlete QR -> Scan 2nd Athlete QR)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF161B26), Color(0xFF0C0F16)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: hasRedError
                  ? const Color(0xFFE23B3B)
                  : (isMatchVerified
                      ? AppTheme.emerald
                      : AppTheme.goldPrimary.withValues(alpha: 0.45)),
              width: 1.4,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Scanned Athlete 1 & Athlete 2 Status Cards
              Row(
                children: [
                  Expanded(
                    child: _buildScannedAthleteSlotCard(
                      slotNumber: 1,
                      scannedAthlete: _scannedAthlete1,
                      rawScan: _scannedRaw1,
                      isError: _scan1Error != null ||
                          (bothScanned && hasRedError),
                      isVerified: isMatchVerified,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildScannedAthleteSlotCard(
                      slotNumber: 2,
                      scannedAthlete: _scannedAthlete2,
                      rawScan: _scannedRaw2,
                      isError: bothScanned && hasRedError,
                      isVerified: isMatchVerified,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Main QR Code Scanner Button
              if (!bothScanned && _scan1Error == null)
                GestureDetector(
                  key: const ValueKey('referee_large_scan_qr_button'),
                  onTap: () => _openSingleAthleteQrScannerModal(
                    context: context,
                    slotNumber: _scannedRaw1 == null ? 1 : 2,
                    tournament: tournament,
                    assignedTableNumber: tableNumber,
                    assignedTableName: assignedTableName,
                  ),
                  child: Container(
                    height: 54,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: _scannedRaw1 == null
                            ? const [Color(0xFF2B2210), Color(0xFF141008)]
                            : const [Color(0xFF102E23), Color(0xFF091913)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _scannedRaw1 == null
                            ? AppTheme.goldPrimary
                            : AppTheme.emerald,
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 22,
                          color: _scannedRaw1 == null
                              ? AppTheme.goldPrimary
                              : AppTheme.emerald,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _scannedRaw1 == null
                              ? 'SCAN 1ST ATHLETE QR CODE'
                              : 'SCAN 2ND ATHLETE QR CODE',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w900,
                            fontSize: 13.5,
                            color: AppTheme.textPrimary,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              if (_scannedRaw1 != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textSecondary,
                    side: const BorderSide(color: Color(0x36FFFFFF)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: _resetScannedAthletes,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text(
                    'CLEAR & SCAN AGAIN',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 4. RED ERROR CARD (Shown if 1st scan failed OR upon scanning 2nd QR when matchup is done, wrong table, or does not exist)
        if (hasRedError)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF3A1115), Color(0xFF1A0709)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFFE23B3B),
                width: 1.6,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.error_rounded,
                      color: Color(0xFFE23B3B),
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _scan1Error != null
                            ? 'INVALID ATHLETE QR CODE'
                            : (validation?.headline ?? 'INVALID MATCHUP'),
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          color: Color(0xFFE23B3B),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _scan1Error ??
                      validation?.detail ??
                      'These athletes do not have an active pending match on Table $tableNumber.',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                    height: 1.35,
                  ),
                ),
                if (_scan1Error == null &&
                    validation?.matchedBout != null &&
                    (validation!.matchedBout!['status'] ?? '')
                            .toString()
                            .toUpperCase() ==
                        'DONE') ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.overlayG6Surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppTheme.overlayG6Border,
                        width: 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE23B3B)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: const Color(0xFFE23B3B)
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: const Text(
                                '48H REFEREE OVERRIDE WINDOW',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFE23B3B),
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'Prior: ${(validation.matchedBout!['scoreLine'] ?? validation.matchedBout!['score'] ?? '3-0')}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'SELECT CORRECTED WINNER',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: _selectedWinSide == 'A'
                                      ? const Color(0xFFD4AF37)
                                          .withValues(alpha: 0.16)
                                      : const Color(0xFF141A26),
                                  foregroundColor: _selectedWinSide == 'A'
                                      ? const Color(0xFFD4AF37)
                                      : const Color(0xFFF8FAFC),
                                  side: BorderSide(
                                    color: _selectedWinSide == 'A'
                                        ? const Color(0xFFD4AF37)
                                        : AppTheme.overlayG6Border,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: () =>
                                    setState(() => _selectedWinSide = 'A'),
                                child: Text(
                                  (validation.matchedBout!['athleteAName'] ??
                                          validation
                                              .matchedBout!['player1Name'] ??
                                          'Athlete 1')
                                      .toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: _selectedWinSide == 'B'
                                      ? const Color(0xFFD4AF37)
                                          .withValues(alpha: 0.16)
                                      : const Color(0xFF141A26),
                                  foregroundColor: _selectedWinSide == 'B'
                                      ? const Color(0xFFD4AF37)
                                      : const Color(0xFFF8FAFC),
                                  side: BorderSide(
                                    color: _selectedWinSide == 'B'
                                        ? const Color(0xFFD4AF37)
                                        : AppTheme.overlayG6Border,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: () =>
                                    setState(() => _selectedWinSide = 'B'),
                                child: Text(
                                  (validation.matchedBout!['athleteBName'] ??
                                          validation
                                              .matchedBout!['player2Name'] ??
                                          'Athlete 2')
                                      .toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final s in const [
                              '3-0',
                              '3-1',
                              '3-2',
                              '2-0',
                              '2-1',
                            ])
                              ChoiceChip(
                                label: Text(
                                  s,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11.5,
                                  ),
                                ),
                                selected:
                                    !_isWalkoverForfeit && _scoreLine == s,
                                selectedColor: const Color(0xFFD4AF37)
                                    .withValues(alpha: 0.22),
                                onSelected: (_) {
                                  setState(() {
                                    _isWalkoverForfeit = false;
                                    _scoreLine = s;
                                  });
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const ValueKey(
                            'referee_table_override_completed_bout_btn',
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: const Color(0xFFD4AF37)
                                .withValues(alpha: 0.16),
                            foregroundColor: const Color(0xFFD4AF37),
                            side: const BorderSide(
                              color: Color(0xFFD4AF37),
                              width: 1.2,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () async {
                            final matched = validation.matchedBout!;
                            final resolution =
                                await showRefereeMatchConflictDialog(
                              context,
                              existingMatch: matched,
                              fallbackAthleteAName:
                                  (matched['athleteAName'] ??
                                          matched['player1Name'] ??
                                          'Athlete 1')
                                      .toString(),
                              fallbackAthleteBName:
                                  (matched['athleteBName'] ??
                                          matched['player2Name'] ??
                                          'Athlete 2')
                                      .toString(),
                              fallbackArm:
                                  (matched['arm'] ?? 'RIGHT').toString(),
                              conflictMessage:
                                  'Enter an official audit reason to override this completed bout and recalculate ELO.',
                              canOverride: true,
                              canRecordNextRound: false,
                              startExpandedOverride: true,
                            );
                            if (resolution != null &&
                                resolution.submissionMode == 'OVERRIDE' &&
                                mounted) {
                              await _handleOfflineSafeRefereeSubmit(
                                assignment: assignment,
                                bout: matched,
                                serverEvents: serverEvents,
                                submissionMode: 'OVERRIDE',
                                overrideReason: resolution.overrideReason,
                              );
                            }
                          },
                          icon: const Icon(Icons.edit_note_rounded, size: 19),
                          label: const Text(
                            'Override Result (48h Window)',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

        // 5. VERIFIED MATCHUP & RESULT ENTRY CARD (Shown ONLY after both athlete QRs are scanned and verified on this table)
        if (isMatchVerified && validatedBout != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0E2B20), Color(0xFF081510)],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: AppTheme.emerald,
                width: 1.6,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.verified_rounded,
                      color: AppTheme.emerald,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'MATCHUP VERIFIED • TABLE $tableNumber',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          color: AppTheme.emerald,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${validatedBout['athleteAName'] ?? validatedBout['player1Name']}  vs  ${validatedBout['athleteBName'] ?? validatedBout['player2Name']}',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${validatedBout['categoryLabel'] ?? 'Division'} • Round ${validatedBout['roundNumber'] ?? 1}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.goldPrimary,
                  ),
                ),
                const SizedBox(height: 16),

                const Text(
                  'SELECT WINNER',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.7,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),

                // Full-width Winner Option A
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedWinSide = 'A');
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: _selectedWinSide == 'A'
                          ? AppTheme.emerald.withValues(alpha: 0.22)
                          : const Color(0xFF10151F),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedWinSide == 'A'
                            ? AppTheme.emerald
                            : const Color(0x33FFFFFF),
                        width: _selectedWinSide == 'A' ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _selectedWinSide == 'A'
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: _selectedWinSide == 'A'
                              ? AppTheme.emerald
                              : AppTheme.textSecondary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            (validatedBout['athleteAName'] ??
                                    validatedBout['player1Name'] ??
                                    'Athlete 1')
                                .toString(),
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w900,
                              fontSize: 14.5,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        if (_selectedWinSide == 'A')
                          const Text(
                            'WINNER',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.emerald,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // Full-width Winner Option B
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedWinSide = 'B');
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: _selectedWinSide == 'B'
                          ? AppTheme.emerald.withValues(alpha: 0.22)
                          : const Color(0xFF10151F),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedWinSide == 'B'
                            ? AppTheme.emerald
                            : const Color(0x33FFFFFF),
                        width: _selectedWinSide == 'B' ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _selectedWinSide == 'B'
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: _selectedWinSide == 'B'
                              ? AppTheme.emerald
                              : AppTheme.textSecondary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            (validatedBout['athleteBName'] ??
                                    validatedBout['player2Name'] ??
                                    'Athlete 2')
                                .toString(),
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w900,
                              fontSize: 14.5,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        if (_selectedWinSide == 'B')
                          const Text(
                            'WINNER',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.emerald,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                const Text(
                  'MATCH RESULT / SCORE',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.7,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in const ['3-0', '3-1', '3-2', '2-0', '2-1'])
                      ChoiceChip(
                        label: Text(
                          s,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                          ),
                        ),
                        selected: !_isWalkoverForfeit && _scoreLine == s,
                        selectedColor: AppTheme.emerald.withValues(alpha: 0.28),
                        onSelected: (_) {
                          setState(() {
                            _isWalkoverForfeit = false;
                            _scoreLine = s;
                          });
                        },
                      ),
                    ChoiceChip(
                      label: const Text(
                        'Forfeit / Injury',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                        ),
                      ),
                      selected: _isWalkoverForfeit,
                      selectedColor:
                          AppTheme.goldPrimary.withValues(alpha: 0.28),
                      onSelected: (_) {
                        setState(() {
                          _isWalkoverForfeit = true;
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    key: const ValueKey(
                        'referee_single_tap_submit_result_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emerald,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => _handleOfflineSafeRefereeSubmit(
                      assignment: assignment,
                      bout: validatedBout,
                      serverEvents: serverEvents,
                    ),
                    icon: const Icon(Icons.check_circle_rounded, size: 20),
                    label: const Text(
                      'SUBMIT MATCH RESULT',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w900,
                        fontSize: 13.5,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildScannedAthleteSlotCard({
    required int slotNumber,
    required Map<String, dynamic>? scannedAthlete,
    required String? rawScan,
    required bool isError,
    required bool isVerified,
  }) {
    final bool isScanned = rawScan != null;
    final String athleteName = scannedAthlete != null
        ? (scannedAthlete['athleteName'] ?? scannedAthlete['name'] ?? 'Athlete')
            .toString()
        : (isScanned ? rawScan : 'Waiting for QR...');

    final Color borderColor = isError
        ? const Color(0xFFE23B3B)
        : (isVerified
            ? AppTheme.emerald
            : (isScanned
                ? AppTheme.goldPrimary
                : const Color(0x28FFFFFF)));

    final Color bgColor = isError
        ? const Color(0xFF2B0D11)
        : (isVerified
            ? const Color(0xFF0E281E)
            : const Color(0xFF10151F));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: (isError || isVerified || isScanned) ? 1.4 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isError
                    ? Icons.cancel_rounded
                    : (isScanned
                        ? Icons.check_circle_rounded
                        : Icons.qr_code_rounded),
                size: 15,
                color: isError
                    ? const Color(0xFFE23B3B)
                    : (isVerified
                        ? AppTheme.emerald
                        : (isScanned
                            ? AppTheme.goldPrimary
                            : AppTheme.textSecondary)),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  slotNumber == 1 ? '1ST ATHLETE' : '2ND ATHLETE',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: isError
                        ? const Color(0xFFE23B3B)
                        : (isVerified
                            ? AppTheme.emerald
                            : (isScanned
                                ? AppTheme.goldPrimary
                                : AppTheme.textSecondary)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            athleteName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontWeight: FontWeight.w900,
              fontSize: 13,
              color: isScanned ? AppTheme.textPrimary : AppTheme.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = ref.watch(authProvider);
    final currentUserId =
        (auth.userProfile?['id'] ?? auth.userProfile?['userId'] ?? '')
            .toString();

    if (_lastUserId != currentUserId) {
      _lastUserId = currentUserId;
      _activeAssignment = null;
      _scannedAthlete1 = null;
      _scannedRaw1 = null;
      _scan1Error = null;
      _scannedAthlete2 = null;
      _scannedRaw2 = null;
      _validationResult = null;
      _lastConfirmedSubmissionMessage = null;
    }

    final eventsAsync = ref.watch(tournamentProvider);
    final hive = ref.watch(hiveStorageProvider);
    final serverEvents =
        eventsAsync.valueOrNull ?? const <Map<String, dynamic>>[];

    final refereeAssignments = TournamentOfflineStore.getRefereeAssignments(
      hive: hive,
      userProfile: auth.userProfile,
      serverEvents: serverEvents,
    );
    final clubWarAssignmentsAsync = ref.watch(refereeClubWarAssignmentsProvider);
    final clubWarData = clubWarAssignmentsAsync.valueOrNull ?? const <String, dynamic>{};
    final invitedClubWars = (clubWarData['invited'] is List)
        ? (clubWarData['invited'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];
    final acceptedClubWars = (clubWarData['accepted'] is List)
        ? (clubWarData['accepted'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];

    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap = insideRootShell
        ? (kFloatingDockTotalHeight - 34.0)
        : 0.0;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        backgroundColor: AppTheme.voidBackground,
        extendBody: true,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: _activeAssignment != null
              ? IconButton(
                  icon: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: AppTheme.goldPrimary,
                    size: 18,
                  ),
                  onPressed: () => setState(() {
                    _activeAssignment = null;
                    _resetScannedAthletes();
                  }),
                )
              : CrystalBackButton.maybeForInnerScreen(context),
          title: Text(
            _activeAssignment != null ? 'Referee Assignment' : 'Referee Panel',
          ),
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            const Positioned.fill(
              child: CrystalStageBackdrop(domain: ArmSphereStageDomain.referee),
            ),
            SafeArea(
              bottom: false,
              child: CrystalVaporDissolve(
                bottomMargin: bottomDockGap,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    AppTheme.space16,
                    kToolbarHeight + 12,
                    AppTheme.space16,
                    74,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const RefereeOfflineConflictNoticeBanner(),
                      if (_activeAssignment != null)
                        _buildRefereeTableConsole(
                          context,
                          _activeAssignment!,
                          serverEvents,
                        )
                      else ...[
                        if (invitedClubWars.isNotEmpty) ...[
                          Text(
                            'CLUB WAR REFEREE INVITATIONS',
                            style: theme.textTheme.labelMedium?.copyWith(
                              letterSpacing: 1.2,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.goldPrimary,
                            ),
                          ),
                          const SizedBox(height: AppTheme.space12),
                          for (final invite in invitedClubWars)
                            _RefereeClubWarInvitationCard(
                              challenge: invite,
                              onRespond: (action) async {
                                final challengeId = invite['id']?.toString() ?? '';
                                if (challengeId.isEmpty) return;
                                try {
                                  await ref
                                      .read(socialRepositoryProvider)
                                      .respondToRefereeInvite(challengeId, action);
                                  ref.invalidate(refereeClubWarAssignmentsProvider);
                                  ref.invalidate(teamChallengeDetailProvider(challengeId));
                                  ref.invalidate(notificationProvider);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      CrystalSnackBar(
                                        content: Text(
                                          action == 'ACCEPT'
                                              ? 'Official Club War assignment accepted.'
                                              : 'Club War referee invitation declined.',
                                        ),
                                        backgroundColor: action == 'ACCEPT'
                                            ? AppTheme.emerald
                                            : AppTheme.textMuted,
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      CrystalSnackBar(
                                        content: Text(e.toString()),
                                        backgroundColor: AppTheme.crimson,
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                }
                              },
                            ),
                          const SizedBox(height: AppTheme.space20),
                        ],
                        Text(
                          'MY TABLE ASSIGNMENTS',
                          style: theme.textTheme.labelMedium?.copyWith(
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.goldPrimary,
                          ),
                        ),
                        const SizedBox(height: AppTheme.space12),
                        if (refereeAssignments.isEmpty && acceptedClubWars.isEmpty)
                          const ElevatedActionCard(
                            padding: EdgeInsets.all(20),
                            child: Text(
                              'No tournament or Official Club War assignments for your referee account yet. Assignments appear here when a Tournament Operator selects you for a table or when you accept an Official Rated Club War invitation.',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.textSecondary,
                                height: 1.4,
                              ),
                            ),
                          )
                        else ...[
                          for (final clubWar in acceptedClubWars)
                            _RefereeAcceptedClubWarCard(
                              challenge: clubWar,
                              onOpenFightCard: () {
                                final cid = clubWar['id']?.toString() ?? '';
                                if (cid.isNotEmpty) {
                                  context.push('/team-challenges/$cid');
                                }
                              },
                              onVerifyBoutQr: (bout) => _openClubWarBoutQrVerificationModal(
                                context: context,
                                challenge: clubWar,
                                bout: bout,
                              ),
                              onOpenBoutScorepad: (bout) {
                                final cid = clubWar['id']?.toString() ?? '';
                                final boutId = bout['id']?.toString() ?? '';
                                final cTeam = clubWar['challengerTeam'] is Map
                                    ? clubWar['challengerTeam'] as Map
                                    : null;
                                final oTeam = clubWar['opponentTeam'] is Map
                                    ? clubWar['opponentTeam'] as Map
                                    : null;
                                final cTeamName = (clubWar['challengerTeamName'] ??
                                        cTeam?['name'] ??
                                        'Challenger Team')
                                    .toString();
                                final oTeamName = (clubWar['opponentTeamName'] ??
                                        oTeam?['name'] ??
                                        'Opponent Team')
                                    .toString();
                                final cAth = bout['challengerAthlete'] is Map
                                    ? bout['challengerAthlete'] as Map
                                    : null;
                                final oAth = bout['opponentAthlete'] is Map
                                    ? bout['opponentAthlete'] as Map
                                    : null;
                                final cAthId = (bout['challengerAthleteId'] ??
                                        cAth?['id'] ??
                                        '')
                                    .toString();
                                final oAthId = (bout['opponentAthleteId'] ??
                                        oAth?['id'] ??
                                        '')
                                    .toString();
                                final cAthName = (bout['challengerAthleteName'] ??
                                        cAth?['displayName'] ??
                                        cAth?['fullName'] ??
                                        'Challenger Puller')
                                    .toString();
                                final oAthName = (bout['opponentAthleteName'] ??
                                        oAth?['displayName'] ??
                                        oAth?['fullName'] ??
                                        'Opponent Puller')
                                    .toString();
                                final arm = (bout['arm'] ?? 'RIGHT').toString().toUpperCase();
                                final wc = (bout['weightClass'] ?? 'Open').toString();
                                final officialMatchId =
                                    bout['officialMatchId']?.toString();

                                context.push(
                                  '/referee/submit-scorepad',
                                  extra: <String, dynamic>{
                                    if (officialMatchId != null &&
                                        officialMatchId.isNotEmpty)
                                      'id': officialMatchId,
                                    'teamChallengeId': cid,
                                    'teamChallengeBoutId': boutId,
                                    'matchContext': 'TEAM_CHALLENGE',
                                    'challengerId': cAthId,
                                    'athleteAId': cAthId,
                                    'challengerName': cAthName,
                                    'athleteAName': cAthName,
                                    'opponentId': oAthId,
                                    'athleteBId': oAthId,
                                    'opponentName': oAthName,
                                    'athleteBName': oAthName,
                                    'arm': arm,
                                    'weight': '$wc • $cTeamName vs. $oTeamName',
                                    'divisionKey': wc,
                                  },
                                );
                              },
                            ),
                          for (final assignment in refereeAssignments)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: ElevatedActionCard(
                                key: ValueKey(
                                  'referee_assignment_card_${assignment['tournamentId']}_table_${assignment['assignedTableNumber']}',
                                ),
                                borderColor: AppTheme.goldPrimary
                                    .withValues(alpha: 0.55),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _activeAssignment = assignment;
                                    _resetScannedAthletes();
                                  });
                                },
                                padding: const EdgeInsets.all(16),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: AppTheme.goldPrimary
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: AppTheme.goldPrimary,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.table_restaurant_rounded,
                                        color: AppTheme.goldPrimary,
                                        size: 22,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            (assignment['organizationName'] ??
                                                    'Organization')
                                                .toString(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppTheme.goldPrimary,
                                              letterSpacing: 0.4,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            (assignment['tournamentName'] ??
                                                    'Tournament')
                                                .toString(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontWeight: FontWeight.w900,
                                              fontSize: 16,
                                              color: AppTheme.textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Table ${assignment['assignedTableNumber']}',
                                            style: const TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppTheme.emerald,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.arrow_forward_ios_rounded,
                                      size: 16,
                                      color: AppTheme.goldPrimary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                        const SizedBox(height: AppTheme.space24),
                        Text(
                          'OFFICIAL ACTIONS',
                          style: theme.textTheme.labelMedium?.copyWith(
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppTheme.space12),
                        _RefereeScorepadHeroCard(
                          onTap: () => context.push('/referee/submit-scorepad'),
                        ),
                        const SizedBox(height: AppTheme.space12),
                        Row(
                          children: [
                            Expanded(
                              child: _RefCard(
                                icon: Icons.verified_outlined,
                                label: 'Certifications',
                                onTap: () =>
                                    context.push('/referee/certifications'),
                              ),
                            ),
                            const SizedBox(width: AppTheme.space8),
                            Expanded(
                              child: _RefCard(
                                icon: Icons.search,
                                label: 'Search Athletes',
                                onTap: () =>
                                    context.push('/referee/search-athletes'),
                              ),
                            ),
                            const SizedBox(width: AppTheme.space8),
                            Expanded(
                              child: _RefCard(
                                icon: Icons.cloud_upload_outlined,
                                label: 'Upload Evidence',
                                onTap: () =>
                                    context.push('/referee/upload-evidence'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openClubWarBoutQrVerificationModal({
    required BuildContext context,
    required Map<String, dynamic> challenge,
    required Map<String, dynamic> bout,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.mediumImpact();

    final challengeId = challenge['id']?.toString() ?? '';
    final boutId = bout['id']?.toString() ?? '';
    if (challengeId.isEmpty || boutId.isEmpty) return;

    final cAth = bout['challengerAthlete'] is Map
        ? Map<String, dynamic>.from(bout['challengerAthlete'] as Map)
        : null;
    final oAth = bout['opponentAthlete'] is Map
        ? Map<String, dynamic>.from(bout['opponentAthlete'] as Map)
        : null;

    final cAthId = (bout['challengerAthleteId'] ?? cAth?['id'] ?? '').toString();
    final oAthId = (bout['opponentAthleteId'] ?? oAth?['id'] ?? '').toString();
    final cAthName = (bout['challengerAthleteName'] ??
            cAth?['displayName'] ??
            cAth?['fullName'] ??
            'Challenger Puller')
        .toString();
    final oAthName = (bout['opponentAthleteName'] ??
            oAth?['displayName'] ??
            oAth?['fullName'] ??
            'Opponent Puller')
        .toString();
    final cQr = (cAth?['profileQrCode'] ?? cAthId).toString();
    final oQr = (oAth?['profileQrCode'] ?? oAthId).toString();

    final qrTextCtrl = TextEditingController();
    bool isVerifying = false;
    bool challengerVerified = false;
    bool opponentVerified = false;
    String? feedbackMsg;
    bool feedbackIsError = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.overlayG6Surface,
      barrierColor: AppTheme.overlayG6Barrier,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: AppTheme.overlayG6Border, width: 1.2),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            Future<void> verifyQrPayload(String payload) async {
              final clean = payload.trim();
              if (clean.isEmpty || isVerifying) return;
              setModalState(() {
                isVerifying = true;
                feedbackMsg = null;
              });
              try {
                final res = await ref
                    .read(socialRepositoryProvider)
                    .verifyBoutParticipantQr(challengeId, boutId, clean);
                final verifiedSide =
                    (res['verifiedSide'] ?? res['side'] ?? '').toString().toUpperCase();
                final verifiedName =
                    (res['athleteName'] ?? res['displayName'] ?? 'Athlete').toString();
                setModalState(() {
                  isVerifying = false;
                  if (verifiedSide == 'CHALLENGER' || clean == cQr || clean == cAthId) {
                    challengerVerified = true;
                  } else if (verifiedSide == 'OPPONENT' || clean == oQr || clean == oAthId) {
                    opponentVerified = true;
                  }
                  feedbackIsError = false;
                  feedbackMsg = 'Verified permanent Profile QR for $verifiedName.';
                });
              } catch (e) {
                setModalState(() {
                  isVerifying = false;
                  feedbackIsError = true;
                  feedbackMsg = e.toString().replaceAll('Exception: ', '');
                });
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                16,
                18,
                MediaQuery.viewInsetsOf(modalCtx).bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.qr_code_scanner_rounded,
                        color: AppTheme.goldPrimary,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Verify Bout #${bout['boutOrder'] ?? 1} Profile QRs',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: AppTheme.textPure,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(modalCtx).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Scan or enter each athlete\'s permanent Settings Profile QR code before starting the bout.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: qrTextCtrl,
                    onSubmitted: verifyQrPayload,
                    style: const TextStyle(
                      color: AppTheme.textPure,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: const Color(0xFF141822),
                      hintText: 'Scan or enter permanent Profile QR...',
                      prefixIcon: const Icon(
                        Icons.qr_code_2_rounded,
                        color: AppTheme.goldPrimary,
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(
                          Icons.check_circle_outline_rounded,
                          color: AppTheme.goldPrimary,
                        ),
                        onPressed: () => verifyQrPayload(qrTextCtrl.text),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: const Color(0xFF141822),
                            foregroundColor: AppTheme.textPure,
                            side: BorderSide(
                              color: challengerVerified
                                  ? AppTheme.emerald
                                  : const Color(0x73D4AF37),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                          ),
                          onPressed: isVerifying ? null : () => verifyQrPayload(cQr),
                          icon: Icon(
                            challengerVerified
                                ? Icons.verified_rounded
                                : Icons.qr_code_scanner_rounded,
                            size: 16,
                            color: challengerVerified
                                ? AppTheme.emerald
                                : AppTheme.goldPrimary,
                          ),
                          label: Text(
                            cAthName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: const Color(0xFF141822),
                            foregroundColor: AppTheme.textPure,
                            side: BorderSide(
                              color: opponentVerified
                                  ? AppTheme.emerald
                                  : const Color(0x73D4AF37),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                          ),
                          onPressed: isVerifying ? null : () => verifyQrPayload(oQr),
                          icon: Icon(
                            opponentVerified
                                ? Icons.verified_rounded
                                : Icons.qr_code_scanner_rounded,
                            size: 16,
                            color: opponentVerified
                                ? AppTheme.emerald
                                : AppTheme.goldPrimary,
                          ),
                          label: Text(
                            oAthName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (feedbackMsg != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: feedbackIsError
                            ? const Color(0x22E23B3B)
                            : const Color(0x1E10B981),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: feedbackIsError
                              ? AppTheme.crimson
                              : AppTheme.emerald,
                        ),
                      ),
                      child: Text(
                        feedbackMsg!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: feedbackIsError
                              ? AppTheme.crimson
                              : AppTheme.textPure,
                        ),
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
}

class _RefereeClubWarInvitationCard extends StatelessWidget {
  final Map<String, dynamic> challenge;
  final Future<void> Function(String action) onRespond;

  const _RefereeClubWarInvitationCard({
    required this.challenge,
    required this.onRespond,
  });

  @override
  Widget build(BuildContext context) {
    final cTeam = challenge['challengerTeam'] is Map
        ? challenge['challengerTeam'] as Map
        : null;
    final oTeam = challenge['opponentTeam'] is Map
        ? challenge['opponentTeam'] as Map
        : null;
    final cName =
        (challenge['challengerTeamName'] ?? cTeam?['name'] ?? 'Challenger Team')
            .toString();
    final oName =
        (challenge['opponentTeamName'] ?? oTeam?['name'] ?? 'Opponent Team')
            .toString();
    final bouts = (challenge['bouts'] is List) ? (challenge['bouts'] as List) : const [];
    final boutCount = bouts.isNotEmpty
        ? bouts.length
        : ((challenge['boutCount'] as num?)?.toInt() ?? 0);
    final locationName =
        (challenge['confirmedLocationName'] ?? challenge['proposedLocationName'] ?? '')
            .toString()
            .trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ElevatedActionCard(
        backgroundColor: const Color(0xD60D1017),
        borderColor: const Color(0x73D4AF37),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0x22D4AF37),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0x73D4AF37)),
                  ),
                  child: const Text(
                    'OFFICIAL CLUB WAR INVITE',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.goldLight,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  boutCount == 1 ? '1 Bout' : '$boutCount Bouts',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '$cName vs. $oName',
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: AppTheme.textPure,
              ),
            ),
            if (locationName.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Venue: $locationName',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => onRespond('DECLINE'),
                  child: const Text(
                    'Decline',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.crimson,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xCC18150E),
                    foregroundColor: AppTheme.textPure,
                    side: const BorderSide(color: Color(0x73D4AF37), width: 1.1),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => onRespond('ACCEPT'),
                  icon: const Icon(
                    Icons.verified_outlined,
                    size: 16,
                    color: AppTheme.goldPrimary,
                  ),
                  label: const Text(
                    'Accept Assignment',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RefereeAcceptedClubWarCard extends StatelessWidget {
  final Map<String, dynamic> challenge;
  final VoidCallback onOpenFightCard;
  final void Function(Map<String, dynamic> bout) onVerifyBoutQr;
  final void Function(Map<String, dynamic> bout) onOpenBoutScorepad;

  const _RefereeAcceptedClubWarCard({
    required this.challenge,
    required this.onOpenFightCard,
    required this.onVerifyBoutQr,
    required this.onOpenBoutScorepad,
  });

  @override
  Widget build(BuildContext context) {
    final cTeam = challenge['challengerTeam'] is Map
        ? challenge['challengerTeam'] as Map
        : null;
    final oTeam = challenge['opponentTeam'] is Map
        ? challenge['opponentTeam'] as Map
        : null;
    final cName =
        (challenge['challengerTeamName'] ?? cTeam?['name'] ?? 'Challenger Team')
            .toString();
    final oName =
        (challenge['opponentTeamName'] ?? oTeam?['name'] ?? 'Opponent Team')
            .toString();
    final cScore = (challenge['challengerScore'] as num?)?.toInt() ?? 0;
    final oScore = (challenge['opponentScore'] as num?)?.toInt() ?? 0;
    final bouts = (challenge['bouts'] is List)
        ? (challenge['bouts'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ElevatedActionCard(
        backgroundColor: const Color(0xD60D1017),
        borderColor: const Color(0x73D4AF37),
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0x22D4AF37),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0x73D4AF37)),
                  ),
                  child: const Text(
                    'OFFICIAL RATED CLUB WAR',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.goldLight,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'Score $cScore – $oScore',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.goldPrimary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$cName vs. $oName',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 15.5,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPure,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onOpenFightCard,
                  child: const Text(
                    'Fight Card',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.goldPrimary,
                    ),
                  ),
                ),
              ],
            ),
            if (bouts.isNotEmpty) ...[
              const Divider(height: 14, color: Color(0x22FFFFFF)),
              for (final bout in bouts) ...[
                _buildBoutRow(bout),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBoutRow(Map<String, dynamic> bout) {
    final order = (bout['boutOrder'] as num?)?.toInt() ?? 1;
    final wc = (bout['weightClass'] ?? 'Open').toString();
    final arm = (bout['arm'] ?? 'RIGHT').toString().toUpperCase() == 'LEFT'
        ? 'Left Arm'
        : 'Right Arm';
    final cAth = bout['challengerAthlete'] is Map
        ? bout['challengerAthlete'] as Map
        : null;
    final oAth = bout['opponentAthlete'] is Map
        ? bout['opponentAthlete'] as Map
        : null;
    final cAthId = (bout['challengerAthleteId'] ?? cAth?['id'] ?? '').toString();
    final oAthId = (bout['opponentAthleteId'] ?? oAth?['id'] ?? '').toString();
    final cAthName = (bout['challengerAthleteName'] ??
            cAth?['displayName'] ??
            cAth?['fullName'] ??
            'Unassigned')
        .toString();
    final oAthName = (bout['opponentAthleteName'] ??
            oAth?['displayName'] ??
            oAth?['fullName'] ??
            'Unassigned')
        .toString();
    final status = (bout['status'] ?? 'PENDING').toString().toUpperCase();
    final scoreLine = (bout['scoreLine'] ?? '').toString().trim();
    final bothAssigned = cAthId.isNotEmpty && oAthId.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF121620),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Bout #$order • $wc • $arm',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.goldLight,
                  ),
                ),
                const Spacer(),
                Text(
                  status == 'COMPLETED' && scoreLine.isNotEmpty
                      ? 'DONE ($scoreLine)'
                      : status,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: status == 'COMPLETED'
                        ? AppTheme.goldPrimary
                        : AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '$cAthName vs. $oAthName',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPure,
              ),
            ),
            if (bothAssigned) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    ),
                    onPressed: () => onVerifyBoutQr(bout),
                    icon: const Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 14,
                      color: AppTheme.goldPrimary,
                    ),
                    label: const Text(
                      'Verify QRs',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.goldPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: const Color(0xCC18150E),
                      foregroundColor: AppTheme.textPure,
                      side: const BorderSide(color: Color(0x73D4AF37)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () => onOpenBoutScorepad(bout),
                    icon: const Icon(
                      Icons.timer_outlined,
                      size: 14,
                      color: AppTheme.goldPrimary,
                    ),
                    label: Text(
                      status == 'COMPLETED' ? 'Override (48h)' : 'Open Scorepad',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AssignmentsBody extends ConsumerWidget {
  final String eventId;
  final String? myUserId;
  final bool busy;
  final Future<void> Function(Map<String, dynamic>) onCall;
  final Future<void> Function(Map<String, dynamic>) onResult;

  const _AssignmentsBody({
    required this.eventId,
    required this.myUserId,
    required this.busy,
    required this.onCall,
    required this.onResult,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final matchesAsync = ref.watch(eventMatchesProvider(eventId));
    return matchesAsync.when(
      loading: () => const Column(
        children: [
          SkeletonPlaceholder(height: 112),
          SizedBox(height: AppTheme.space12),
          SkeletonPlaceholder(height: 112),
        ],
      ),
      error: (e, _) => ElevatedActionCard(
        padding: const EdgeInsets.all(AppTheme.space16),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: AppTheme.error, size: 24),
            const SizedBox(width: AppTheme.space12),
            Expanded(
              child: Text(
                'Could not load matches: $e',
                style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(eventMatchesProvider(eventId)),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
      data: (all) {
        final mine = all
            .where((m) => m['refereeId']?.toString() == myUserId)
            .toList()
          ..sort((a, b) {
            final ra = (a['round'] as num?)?.toInt() ?? 0;
            final rb = (b['round'] as num?)?.toInt() ?? 0;
            final ia = (a['matchIndex'] as num?)?.toInt() ?? 0;
            final ib = (b['matchIndex'] as num?)?.toInt() ?? 0;
            return ra != rb ? ra.compareTo(rb) : ia.compareTo(ib);
          });
        if (mine.isEmpty) {
          return const ElevatedActionCard(
            padding: EdgeInsets.all(AppTheme.space20),
            child: Center(
              child: Text(
                'No matches assigned to you in this event yet.',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 14),
              ),
            ),
          );
        }
        return Column(
          children: [
            for (final m in mine) ...[
              RepaintBoundary(
                child: _AssignmentCard(match: m, busy: busy, onCall: onCall, onResult: onResult),
              ),
              const SizedBox(height: AppTheme.space12),
            ],
          ],
        );
      },
    );
  }
}

class _AssignmentCard extends StatelessWidget {
  final Map<String, dynamic> match;
  final bool busy;
  final Future<void> Function(Map<String, dynamic>) onCall;
  final Future<void> Function(Map<String, dynamic>) onResult;

  const _AssignmentCard({
    required this.match,
    required this.busy,
    required this.onCall,
    required this.onResult,
  });

  @override
  Widget build(BuildContext context) {
    final status = (match['status']?.toString() ?? '').toUpperCase();
    final aName = match['athleteAName']?.toString() ?? 'TBD';
    final bName = match['athleteBName']?.toString() ?? 'TBD';
    final roundNumber = (match['round'] as num?)?.toInt();
    final matchIndex = (match['matchIndex'] as num?)?.toInt();

    final category = [
      match['division']?.toString(),
      match['weightClass']?.toString(),
      match['arm']?.toString(),
    ].where((p) => p != null && p.isNotEmpty).join(' • ');

    final isCalled = status == 'CALLED';

    return Container(
      padding: const EdgeInsets.all(AppTheme.space16),
      decoration: AppTheme.machinedTitaniumDecoration(
        radius: 18,
        borderColor: isCalled
            ? const Color(0x4DD4AF37)
            : const Color(0x26FFFFFF),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          if (roundNumber != null) ...[
                            Text(
                              'R$roundNumber-M${(matchIndex ?? 0) + 1} • ',
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.goldPrimary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                          Flexible(
                            child: Text(
                              category.toUpperCase(),
                              style: const TextStyle(
                                fontFamily: AppTheme.fontBody,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textSecondary,
                                letterSpacing: 0.3,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    StatusChip(
                      label: status,
                      type: _resolveMatchStatusType(status),
                    ),
                  ],
                ),
                const SizedBox(height: AppTheme.space10),
                Text(
                  '$aName  vs  $bName',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: AppTheme.textPrimary,
                  ),
                ),
                if ((match['scoreLine']?.toString() ?? '').isNotEmpty) ...[
                  const SizedBox(height: AppTheme.space6),
                  Row(
                    children: [
                      const Icon(Icons.scoreboard_outlined, size: 14, color: AppTheme.success),
                      const SizedBox(width: AppTheme.space6),
                      Text(
                        'Final Score: ${match['scoreLine']}',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: AppTheme.success,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: AppTheme.space12),
                if (status == 'CALLED')
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            onPressed: busy
                                ? null
                                : () {
                                    HapticFeedback.lightImpact();
                                    context.push('/referee/submit-scorepad', extra: match);
                                  },
                            icon: const Icon(Icons.touch_app, size: 18),
                            label: const Text('OPEN SCOREPAD'),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTheme.space8),
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            onPressed: busy
                                ? null
                                : () {
                                    HapticFeedback.lightImpact();
                                    onResult(match);
                                  },
                            child: const Text('Quick Entry', style: TextStyle(fontSize: 12)),
                          ),
                        ),
                      ),
                    ],
                  )
                else if (status == 'READY')
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () {
                              HapticFeedback.lightImpact();
                              onCall(match);
                            },
                      icon: const Icon(Icons.table_restaurant, size: 18),
                      label: const Text('CALL TO TABLE'),
                    ),
                  ),
              ],
            ),
    );
  }
}

typedef _MatchItemCard = _AssignmentCard;

class _RefereeScorepadHeroCard extends StatelessWidget {
  final VoidCallback onTap;

  const _RefereeScorepadHeroCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ElevatedActionCard(
      onTap: () {
        HapticFeedback.mediumImpact();
        onTap();
      },
      borderColor: AppTheme.primaryRed.withValues(alpha: 0.45),
      watermark: ForgedWatermarkType.refereeStrap,
      padding: const EdgeInsets.all(AppTheme.space16),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0x80E23B3B),
                width: 1.0,
              ),
              boxShadow: const [],
            ),
            child: const Icon(
              Icons.sports_score_rounded,
              size: 26,
              color: AppTheme.primaryRed,
            ),
          ),
          const SizedBox(width: AppTheme.space16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Flexible(
                      child: Text(
                        'Live Table Scorepad',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimary,
                          letterSpacing: 0.2,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppTheme.space8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: const Color(0x80E23B3B),
                          width: 1.0,
                        ),
                      ),
                      child: const Text(
                        'LIVE',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.primaryRed,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Icon(
            Icons.arrow_forward_ios_rounded,
            size: 16,
            color: AppTheme.textSecondary,
          ),
        ],
      ),
    );
  }
}

class _RefCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _RefCard({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ElevatedActionCard(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      borderRadius: 18,
      borderColor: const Color(0x38FFFFFF),
      watermark: ForgedWatermarkType.refereeStrap,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: AppTheme.space12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(AppTheme.space8),
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0x80E23B3B),
                width: 1.0,
              ),
            ),
            child: Icon(icon, size: 22, color: AppTheme.primaryRed),
          ),
          const SizedBox(height: AppTheme.space8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: Colors.white,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Referee Certifications — real records from GET /referees/:userId/certifications.
class RefereeCertificationsScreen extends ConsumerWidget {
  const RefereeCertificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final certsAsync = ref.watch(refereeCertificationsProvider);

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const CrystalBackButton(),
        title: const Text('Certifications'),
        actions: const [CrystalHomeButton()],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.referee),
          ),
          SafeArea(
            bottom: false,
            child: CrystalVaporDissolve(
              bottomMargin: 12.0,
              child: certsAsync.when(
                loading: () => const CrystalScreenLoadingView(
                  itemCount: 3,
                  cardHeight: 96,
                ),
                error: (e, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppTheme.space24),
                    child: ElevatedActionCard(
                      slashVariant: const CrystalSlashVariant.crossedCard(),
                      padding: const EdgeInsets.all(AppTheme.space24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline, size: 40, color: AppTheme.error),
                          const SizedBox(height: AppTheme.space12),
                          Text('Could not load certifications', style: theme.textTheme.titleSmall),
                          const SizedBox(height: AppTheme.space16),
                          ElevatedButton(
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              ref.invalidate(refereeCertificationsProvider);
                            },
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                data: (certs) {
                  if (certs.isEmpty) {
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        AppTheme.space24,
                        kToolbarHeight + 8,
                        AppTheme.space24,
                        120,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: AppTheme.space16),
                          ElevatedActionCard(
                            slashVariant: const CrystalSlashVariant.crossedCard(),
                            padding: const EdgeInsets.all(AppTheme.space24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0x80E23B3B),
                                      width: 1.0,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.workspace_premium_outlined,
                                    size: 36,
                                    color: Color(0xFFD4AF37),
                                  ),
                                ),
                                const SizedBox(height: AppTheme.space12),
                                const Text(
                                  'No organization-issued certifications yet',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: AppTheme.space8),
                                const Text(
                                  'Referee certifications are issued directly by registered ArmSphere sanctioning organizations. Apply for a referee role under an organization to receive your official credential.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppTheme.textSecondary,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: AppTheme.space16),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    context.push('/settings/roles/apply');
                                  },
                                  icon: const Icon(
                                    Icons.how_to_reg_rounded,
                                    size: 16,
                                    color: AppTheme.goldPrimary,
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    side: const BorderSide(
                                      color: Color(0x80D4AF37),
                                    ),
                                  ),
                                  label: const Text(
                                    'Apply for Referee Role',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                      color: AppTheme.goldPrimary,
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
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppTheme.space16,
                      kToolbarHeight + 16,
                      AppTheme.space16,
                      120,
                    ),
                    itemCount: certs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space12),
                    itemBuilder: (context, index) {
                      final c = certs[index];
                      final status = c['status']?.toString() ?? 'ACTIVE';
                      final issuedAt = c['issuedAt']?.toString();
                      final expires = c['expiresAt']?.toString();
                      final rawIssuer = (c['issuingOrganizationName'] ??
                              c['issuingBody'] ??
                              '')
                          .toString()
                          .trim();
                      final issuerName =
                          ArmSphereFormatters.formatOrganizationName(
                        rawIssuer,
                        fallback: 'ArmSphere Verified Organization',
                      );
                      final issuedLabel = (issuedAt != null &&
                              issuedAt.isNotEmpty &&
                              issuedAt != 'null')
                          ? 'Issued ${issuedAt.split('T').first}'
                          : null;
                      final expiryLabel = (expires == null ||
                              expires.isEmpty ||
                              expires == 'null')
                          ? 'Active Credential'
                          : 'Expires ${expires.split('T').first}';
                      return RepaintBoundary(
                        child: ElevatedActionCard(
                          slashVariant: index == 0
                              ? const CrystalSlashVariant.crossedCard()
                              : CrystalSlashVariant.sequentialRow(index),
                          padding: const EdgeInsets.all(AppTheme.space16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(AppTheme.space10),
                                decoration: BoxDecoration(
                                  color: Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: const Color(0x73D4AF37),
                                    width: 1.0,
                                  ),
                                ),
                                child: const Icon(Icons.verified, size: 24, color: AppTheme.goldPrimary),
                              ),
                              const SizedBox(width: AppTheme.space14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c['certificationLevel']?.toString() ?? 'Certified Referee',
                                      style: const TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: AppTheme.space4),
                                    Text(
                                      'Issued by: $issuerName',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.goldPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: AppTheme.space8),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        if (issuedLabel != null)
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.calendar_today_outlined, size: 12, color: AppTheme.textMuted),
                                              const SizedBox(width: AppTheme.space4),
                                              Text(
                                                issuedLabel,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: AppTheme.textSecondary,
                                                  fontFeatures: [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                            ],
                                          ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.event_outlined, size: 13, color: AppTheme.textMuted),
                                            const SizedBox(width: AppTheme.space4),
                                            Text(
                                              expiryLabel,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: AppTheme.textMuted,
                                                fontFeatures: [FontFeature.tabularFigures()],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              StatusChip(
                                label: status.toUpperCase(),
                                type: _resolveCertStatusType(status),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Match Submission (Scorepad) Screen — supports both live table-side scoring
/// (with 64dp hit targets & 400ms pin hold) and direct manual result ingestion.
class MatchSubmissionScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic>? match;

  const MatchSubmissionScreen({super.key, this.match});

  @override
  ConsumerState<MatchSubmissionScreen> createState() => _MatchSubmissionScreenState();
}

class _MatchSubmissionScreenState extends ConsumerState<MatchSubmissionScreen> {
  Map<String, dynamic>? _challenger;
  Map<String, dynamic>? _opponent;
  String _arm = 'RIGHT';
  String _winnerSide = 'challenger';
  String _score = '3-0';
  int _formatRounds = 5;
  bool _isLoading = false;
  bool _isLiveScorepadMode = true;

  int get _targetWins => _formatRounds >= 99 ? 999 : (_formatRounds ~/ 2) + 1;

  @override
  void initState() {
    super.initState();
    if (widget.match != null) {
      final m = widget.match!;
      final aId = m['athleteAId']?.toString();
      final aName = m['athleteAName']?.toString();
      final bId = m['athleteBId']?.toString();
      final bName = m['athleteBName']?.toString();

      if ((aId != null && aId.isNotEmpty) || (aName != null && aName.isNotEmpty)) {
        _challenger = {
          'id': aId ?? '',
          'displayName': (aName != null && aName.isNotEmpty) ? aName : 'Challenger (Red)',
        };
      }
      if ((bId != null && bId.isNotEmpty) || (bName != null && bName.isNotEmpty)) {
        _opponent = {
          'id': bId ?? '',
          'displayName': (bName != null && bName.isNotEmpty) ? bName : 'Opponent (White)',
        };
      }
      if (m['arm'] != null && m['arm'].toString().isNotEmpty) {
        _arm = m['arm'].toString().toUpperCase();
      }
    }
  }

  Future<void> _pickAthlete(bool forChallenger) async {
    HapticFeedback.lightImpact();
    final selected = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _AthleteSearchSheet(
        excludeId: (forChallenger ? _opponent : _challenger)?['id']?.toString(),
      ),
    );
    if (selected == null) return;
    setState(() {
      if (forChallenger) {
        _challenger = selected;
      } else {
        _opponent = selected;
      }
    });
  }

  Future<void> _submit({
    String submissionMode = 'NORMAL',
    String? targetMatchId,
    String? overrideReason,
  }) async {
    if (_isLoading) return;

    final challengerId = _challenger?['id']?.toString();
    final opponentId = _opponent?['id']?.toString();
    if (challengerId == null || opponentId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Select both the challenger and the opponent.'),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // Prevent self-officiation on rated bouts
    final authUser = ref.read(authProvider).userProfile;
    final userNode = authUser?['user'] is Map ? authUser!['user'] as Map : authUser;
    final currentUserId = (userNode?['id'] ?? userNode?['userId'] ?? '').toString().trim();
    final currentAthleteId = (userNode?['athleteProfileId'] ?? authUser?['athleteProfileId'] ?? '').toString().trim();
    final cUserId = (_challenger?['userId'] ?? '').toString().trim();
    final oUserId = (_opponent?['userId'] ?? '').toString().trim();
    final isSelfOfficiating =
        (currentUserId.isNotEmpty && (currentUserId == cUserId || currentUserId == oUserId || currentUserId == challengerId || currentUserId == opponentId)) ||
        (currentAthleteId.isNotEmpty && (currentAthleteId == challengerId || currentAthleteId == opponentId));
    if (isSelfOfficiating) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Referees cannot officiate their own rated match.'),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // Derive winner strictly from the scoreline so score and winner can never contradict
    final scoreParts = _score.split('-').map((p) => int.tryParse(p.trim())).toList();
    if (scoreParts.length != 2 || scoreParts[0] == null || scoreParts[1] == null || scoreParts[0] == scoreParts[1]) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Select a decisive non-tie scoreline before submitting.'),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final derivedWinnerSide = scoreParts[0]! > scoreParts[1]! ? 'challenger' : 'opponent';
    final winnerId = derivedWinnerSide == 'challenger' ? challengerId : opponentId;

    final normalizedMode = submissionMode.trim().toUpperCase();
    final idempotencyKey =
        'idem_scorepad_${challengerId}_${opponentId}_${_arm}_${_score}_${normalizedMode}_${DateTime.now().millisecondsSinceEpoch}';

    setState(() => _isLoading = true);
    try {
      final isTournamentMatch = widget.match != null &&
          widget.match!['id'] != null &&
          (widget.match!['bracketId'] != null ||
              widget.match!['tournamentId'] != null ||
              widget.match!['eventId'] != null ||
              widget.match!['round'] != null ||
              widget.match!['roundNumber'] != null);

      if (isTournamentMatch && normalizedMode != 'NEXT_ROUND') {
        await ref.read(tournamentRepositoryProvider).submitTournamentResult(
              matchId: widget.match!['id'].toString(),
              winnerId: winnerId,
              scoreLine: _score,
              submissionMode: normalizedMode,
              overrideReason: overrideReason,
              targetMatchId: targetMatchId,
              idempotencyKey: idempotencyKey,
            );
      } else {
        final matchContext = isTournamentMatch
            ? 'TOURNAMENT'
            : (widget.match?['teamChallengeBoutId'] != null
                ? 'TEAM_CHALLENGE'
                : (widget.match?['matchContext']?.toString() ?? 'STANDALONE'));
        final payload = <String, dynamic>{
          'challengerId': challengerId,
          'opponentId': opponentId,
          'arm': _arm,
          'winnerId': winnerId,
          'scoreLine': _score,
          'matchContext': matchContext,
          'submissionMode': normalizedMode,
          'idempotencyKey': idempotencyKey,
          if (targetMatchId != null && targetMatchId.isNotEmpty)
            'targetMatchId': targetMatchId,
          if (overrideReason != null && overrideReason.trim().isNotEmpty)
            'overrideReason': overrideReason.trim(),
          if (widget.match?['tournamentId'] != null || widget.match?['eventId'] != null)
            'tournamentId': (widget.match?['tournamentId'] ?? widget.match?['eventId']).toString(),
          if (widget.match?['divisionKey'] != null || widget.match?['categoryLabel'] != null)
            'divisionKey': (widget.match?['divisionKey'] ?? widget.match?['categoryLabel']).toString(),
          if (widget.match?['roundNumber'] != null || widget.match?['round'] != null)
            'roundNumber': (widget.match?['roundNumber'] ?? widget.match?['round'] as num?)?.toInt(),
          if (widget.match?['tournamentBoutId'] != null || (isTournamentMatch && widget.match?['id'] != null))
            'tournamentBoutId': (widget.match?['tournamentBoutId'] ?? widget.match?['id']).toString(),
          if (widget.match?['teamChallengeBoutId'] != null)
            'teamChallengeBoutId': widget.match!['teamChallengeBoutId'].toString(),
        };
        await ref.read(liveMatchesProvider.notifier).submitMatchOptimistic(payload);
      }

      await AdminCrossAppSync.syncMatchMutations(ref);
      ref.invalidate(refereeProvider);
      ref.invalidate(refereeClubWarAssignmentsProvider);
      if (widget.match?['teamChallengeId'] != null) {
        ref.invalidate(
          teamChallengeDetailProvider(widget.match!['teamChallengeId'].toString()),
        );
      }
      ref.invalidate(myTeamsProvider);
      ref.invalidate(exploreTeamsProvider(''));
      ref.invalidate(publicAthleteProfileProvider(challengerId));
      ref.invalidate(publicAthleteProfileProvider(opponentId));
      ref.invalidate(athleteMatchesProvider(challengerId));
      ref.invalidate(athleteMatchesProvider(opponentId));
      ref.invalidate(notificationProvider);

      if (mounted) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(
              normalizedMode == 'OVERRIDE'
                  ? 'Official override recorded. Previous ELO reversed and audit trail updated.'
                  : (normalizedMode == 'NEXT_ROUND'
                      ? 'Next-round tournament match result confirmed.'
                      : 'Match result confirmed by server.'),
            ),
            backgroundColor: AppTheme.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.of(context).maybePop();
      }
    } on OfflineException catch (_) {
      if (mounted) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text(
              'Result saved on this device and queued to sync when connection returns.',
            ),
            backgroundColor: const Color(0xFFF59E0B),
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.of(context).maybePop();
      }
    } catch (e) {
      final apiErr = extractRefereeApiException(e);
      if (apiErr != null && apiErr.isMatchConflict) {
        if (mounted) {
          setState(() => _isLoading = false);
          final resolution = await showRefereeMatchConflictDialog(
            context,
            existingMatch: apiErr.existingMatch,
            fallbackAthleteAName:
                _challenger?['displayName']?.toString() ?? 'Corner Red',
            fallbackAthleteBName:
                _opponent?['displayName']?.toString() ?? 'Corner White',
            fallbackArm: _arm,
            conflictMessage: apiErr.detail,
            canOverride: apiErr.canOverride || apiErr.withinOverrideWindow,
            canRecordNextRound: apiErr.canRecordNextRound,
          );
          if (resolution != null && mounted) {
            if (resolution.submissionMode == 'OVERRIDE') {
              await _submit(
                submissionMode: 'OVERRIDE',
                targetMatchId: resolution.targetMatchId ??
                    apiErr.existingMatch?['id']?.toString(),
                overrideReason: resolution.overrideReason,
              );
              return;
            } else if (resolution.submissionMode == 'NEXT_ROUND') {
              await _submit(submissionMode: 'NEXT_ROUND');
              return;
            }
          }
        }
        return;
      }

      if (mounted) {
        final message = apiErr?.detail ?? e.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(message),
            backgroundColor: AppTheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _handleLiveMatchFinished({
    required int challengerScore,
    required int opponentScore,
    required String winnerSide,
    required String scoreLine,
  }) {
    HapticFeedback.heavyImpact();
    setState(() {
      _winnerSide = winnerSide;
      _score = scoreLine;
    });

    final winnerName = winnerSide == 'challenger'
        ? (_challenger?['displayName'] ?? 'Corner Red')
        : (_opponent?['displayName'] ?? 'Corner White');

    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isDismissible: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CrystalModalSheet(
        title: 'MATCH CONCLUDED',
        subtitle: 'Official Bout Scorepad Verification',
        headerIcon: Icons.emoji_events_rounded,
        secondaryActionLabel: 'Review Score',
        onSecondaryAction: () => Navigator.of(ctx).pop(),
        primaryActionLabel: 'Submit Official Result',
        primaryActionIcon: Icons.verified_rounded,
        isPrimaryLoading: _isLoading,
        onPrimaryAction: _isLoading
            ? null
            : () {
                Navigator.of(ctx).pop();
                _submit();
              },
        child: Text(
          '$winnerName wins the bout with score line $scoreLine.',
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final challengerDisplayName = _challenger?['displayName']?.toString() ?? 'Corner Red (Select)';
    final opponentDisplayName = _opponent?['displayName']?.toString() ?? 'Corner White (Select)';

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const CrystalBackButton(),
        titleSpacing: 8,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'Referee Table Scorepad',
            maxLines: 1,
          ),
        ),
        actions: [
          CrystalIconPillButton(
            tooltip: _isLiveScorepadMode ? 'Switch to Form View' : 'Switch to Table Scorepad',
            icon: _isLiveScorepadMode ? Icons.edit_note : Icons.sports,
            onPressed: () {
              setState(() => _isLiveScorepadMode = !_isLiveScorepadMode);
            },
          ),
          const CrystalHomeButton(),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.referee),
          ),
          SafeArea(
            bottom: false,
            child: CrystalVaporDissolve(
              bottomMargin: 12.0,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.space16,
                  kToolbarHeight + 8,
                  AppTheme.space16,
                  120,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppTheme.space16),
                    const RefereeOfflineConflictNoticeBanner(),
                    // Mode Toggle Bar with Competition Crimson (#E23B3B) active border and transparent interior
                    Container(
                      margin: const EdgeInsets.only(bottom: AppTheme.space16),
                      child: SegmentedButton<bool>(
                        style: ButtonStyle(
                          backgroundColor: WidgetStateProperty.all(Colors.transparent),
                          foregroundColor: WidgetStateProperty.resolveWith((states) {
                            if (states.contains(WidgetState.selected)) {
                              return Colors.white;
                            }
                            return const Color(0xFFCBD5E1);
                          }),
                          iconColor: WidgetStateProperty.resolveWith((states) {
                            if (states.contains(WidgetState.selected)) {
                              return const Color(0xFFD4AF37);
                            }
                            return const Color(0xFFCBD5E1);
                          }),
                          side: WidgetStateProperty.resolveWith((states) {
                            if (states.contains(WidgetState.selected)) {
                              return const BorderSide(color: Color(0x80E23B3B), width: 1.2);
                            }
                            return const BorderSide(color: Color(0x2EFFFFFF), width: 1.0);
                          }),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: true,
                            label: Text('Table Scorepad'),
                            icon: Icon(Icons.touch_app, size: 16),
                          ),
                          ButtonSegment(
                            value: false,
                            label: Text('Quick Entry'),
                            icon: Icon(Icons.list_alt, size: 16),
                          ),
                        ],
                        selected: {_isLiveScorepadMode},
                        onSelectionChanged: (v) {
                          HapticFeedback.lightImpact();
                          setState(() => _isLiveScorepadMode = v.first);
                        },
                      ),
                    ),

                    if (_isLiveScorepadMode) ...[
                      // Live Scorepad View
                      if (_challenger == null || _opponent == null)
                        ElevatedActionCard(
                          watermark: ForgedWatermarkType.refereeStrap,
                          slashVariant: const CrystalSlashVariant.crossedCard(
                            watermark: ForgedWatermarkType.refereeStrap,
                          ),
                          padding: const EdgeInsets.all(AppTheme.space24),
                          child: Column(
                    children: [
                      // 100% transparent crystal wireframe icon badge bordered in 1px crimson with Gold icon
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(0x80E23B3B),
                            width: 1.0,
                          ),
                        ),
                        child: const Icon(
                          Icons.sports,
                          size: 36,
                          color: Color(0xFFD4AF37),
                        ),
                      ),
                      const SizedBox(height: AppTheme.space16),
                      const Text(
                        'Select Table Competitors',
                        style: TextStyle(fontFamily: AppTheme.fontDisplay, fontWeight: FontWeight.bold, fontSize: 18),
                      ),
                      const SizedBox(height: AppTheme.space8),
                      const Text(
                        'Select athletes for Corner Red and Corner White to unlock the live interactive scorepad.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 13, height: 1.4),
                      ),
                      const SizedBox(height: AppTheme.space20),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                side: const BorderSide(color: Color(0x66E23B3B)),
                              ),
                              onPressed: () => _pickAthlete(true),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _challenger?['displayName']?.toString() ?? '+ Red Corner',
                                  maxLines: 1,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: AppTheme.space12),
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                side: const BorderSide(color: Color(0x4DD4AF37)),
                              ),
                              onPressed: () => _pickAthlete(false),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _opponent?['displayName']?.toString() ?? '+ White Corner',
                                  maxLines: 1,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTheme.space16),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'PRE-BOUT FORMAT & ARM CONFIGURATION',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final (int rounds, String label) in const [
                            (1, 'Best of 1'),
                            (3, 'Best of 3'),
                            (5, 'Best of 5'),
                            (7, 'Best of 7'),
                            (99, 'Supermatch Custom'),
                          ])
                            ChoiceChip(
                              label: Text(
                                label,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: _formatRounds == rounds
                                      ? AppTheme.goldPrimary
                                      : AppTheme.textSecondary,
                                ),
                              ),
                              selected: _formatRounds == rounds,
                              selectedColor: const Color(0x26D4AF37),
                              backgroundColor: Colors.transparent,
                              side: BorderSide(
                                color: _formatRounds == rounds
                                    ? AppTheme.goldPrimary
                                    : const Color(0x38FFFFFF),
                              ),
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setState(() => _formatRounds = rounds);
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                )
              else
                LiveScorepadController(
                  challengerName: challengerDisplayName,
                  opponentName: opponentDisplayName,
                  arm: _arm,
                  maxPoints: _targetWins,
                  initialFormatRounds: _formatRounds,
                  onFormatChanged: (r) => setState(() => _formatRounds = r),
                  onMatchFinished: _handleLiveMatchFinished,
                ),
            ] else ...[
              // Standard Manual Result Form
              ElevatedActionCard(
                watermark: ForgedWatermarkType.refereeStrap,
                slashVariant: const CrystalSlashVariant.crossedCard(
                  watermark: ForgedWatermarkType.refereeStrap,
                ),
                padding: const EdgeInsets.all(AppTheme.space20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _athleteTile(label: 'Challenger (Red Corner)', athlete: _challenger, onTap: () => _pickAthlete(true)),
                    const SizedBox(height: AppTheme.space12),
                    _athleteTile(label: 'Opponent (White Corner)', athlete: _opponent, onTap: () => _pickAthlete(false)),
                    const SizedBox(height: AppTheme.space20),
                    SegmentedButton<String>(
                      style: ButtonStyle(
                        backgroundColor: WidgetStateProperty.all(Colors.transparent),
                        foregroundColor: WidgetStateProperty.resolveWith((states) {
                          if (states.contains(WidgetState.selected)) {
                            return Colors.white;
                          }
                          return const Color(0xFFCBD5E1);
                        }),
                        side: WidgetStateProperty.resolveWith((states) {
                          if (states.contains(WidgetState.selected)) {
                            return const BorderSide(color: Color(0x80E23B3B), width: 1.2);
                          }
                          return const BorderSide(color: Color(0x2EFFFFFF), width: 1.0);
                        }),
                      ),
                      segments: const [
                        ButtonSegment(value: 'RIGHT', label: Text('Right Arm')),
                        ButtonSegment(value: 'LEFT', label: Text('Left Arm')),
                      ],
                      selected: {_arm},
                      onSelectionChanged: (v) {
                        HapticFeedback.lightImpact();
                        setState(() => _arm = v.first);
                      },
                    ),
                    const SizedBox(height: AppTheme.space16),
                    SegmentedButton<String>(
                      style: ButtonStyle(
                        backgroundColor: WidgetStateProperty.all(Colors.transparent),
                        foregroundColor: WidgetStateProperty.resolveWith((states) {
                          if (states.contains(WidgetState.selected)) {
                            return Colors.white;
                          }
                          return const Color(0xFFCBD5E1);
                        }),
                        side: WidgetStateProperty.resolveWith((states) {
                          if (states.contains(WidgetState.selected)) {
                            return const BorderSide(color: Color(0x80E23B3B), width: 1.2);
                          }
                          return const BorderSide(color: Color(0x2EFFFFFF), width: 1.0);
                        }),
                      ),
                      segments: [
                        ButtonSegment(value: 'challenger', label: Text(_challenger?['displayName']?.toString() ?? 'Challenger wins')),
                        ButtonSegment(value: 'opponent', label: Text(_opponent?['displayName']?.toString() ?? 'Opponent wins')),
                      ],
                      selected: {_winnerSide},
                      onSelectionChanged: (v) {
                        HapticFeedback.lightImpact();
                        final nextSide = v.first;
                        final parts = _score.split('-');
                        String syncedScore = _score;
                        if (parts.length == 2) {
                          final a = int.tryParse(parts[0].trim()) ?? 3;
                          final b = int.tryParse(parts[1].trim()) ?? 0;
                          if (nextSide == 'challenger' && a < b) {
                            syncedScore = '$b-$a';
                          } else if (nextSide == 'opponent' && a > b) {
                            syncedScore = '$b-$a';
                          }
                        }
                        setState(() {
                          _winnerSide = nextSide;
                          if (_kScoreOptions.contains(syncedScore)) {
                            _score = syncedScore;
                          }
                        });
                      },
                    ),
                    const SizedBox(height: AppTheme.space16),
                    DropdownButtonFormField<String>(
                      key: ValueKey('quick_score_$_score'),
                      initialValue: _score,
                      dropdownColor: AppTheme.overlayG6Surface,
                      style: const TextStyle(color: AppTheme.textPure),
                      decoration: const InputDecoration(labelText: 'Outcome Score'),
                      items: [
                        for (final s in _kScoreOptions)
                          DropdownMenuItem(
                            value: s,
                            child: Text(
                              s,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textPure,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          final parts = val.split('-');
                          final a = int.tryParse(parts.first.trim()) ?? 3;
                          final b = int.tryParse(parts.last.trim()) ?? 0;
                          setState(() {
                            _score = val;
                            if (a > b) {
                              _winnerSide = 'challenger';
                            } else if (b > a) {
                              _winnerSide = 'opponent';
                            }
                          });
                        }
                      },
                    ),
                    const SizedBox(height: AppTheme.space24),
                    ElevatedButton(
                      onPressed: _isLoading ? null : _submit,
                      child: _isLoading
                          ? const CircularProgressIndicator()
                          : const Text('Submit Official Result'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _athleteTile({required String label, required Map<String, dynamic>? athlete, required VoidCallback onTap}) {
    return InkWell(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.person_search, color: AppTheme.textSecondary),
        ),
        child: Text(
          athlete?['displayName']?.toString() ?? 'Tap to search athletes',
          style: TextStyle(
            color: athlete == null ? AppTheme.textMuted : AppTheme.textPrimary,
            fontWeight: athlete != null ? FontWeight.w600 : FontWeight.normal,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// Bottom-sheet athlete picker backed by the real search endpoint.
class _AthleteSearchSheet extends ConsumerStatefulWidget {
  final String? excludeId;

  const _AthleteSearchSheet({this.excludeId});

  @override
  ConsumerState<_AthleteSearchSheet> createState() => _AthleteSearchSheetState();
}

class _AthleteSearchSheetState extends ConsumerState<_AthleteSearchSheet> {
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final list = await ref.read(athleteRepositoryProvider).searchAthletes(query);
      setState(() => _results = list);
    } catch (e) {
      setState(() => _error = 'Search failed: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CrystalModalSheet(
      title: 'SELECT TABLE COMPETITOR',
      subtitle: 'Search Federation Athletes by Name',
      headerIcon: Icons.person_search_rounded,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.55,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              autofocus: true,
              onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
              decoration: CrystalModalSheet.inputDecoration(
                labelText: 'Search athletes by name',
                prefixIcon: Icons.search_rounded,
              ).copyWith(
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded, color: AppTheme.goldPrimary),
                  onPressed: () {
                    CrystalModalSheet.unfocusActiveInput(context);
                    _search();
                  },
                ),
              ),
              onSubmitted: (_) {
                CrystalModalSheet.unfocusActiveInput(context);
                _search();
              },
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12)),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : (_results.isEmpty && _searchController.text.trim().isNotEmpty && _error == null)
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'No athletes matched your search. Try a different name or spelling.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: AppTheme.space8),
                          itemCount: _results.length,
                          separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space8),
                          itemBuilder: (context, index) {
                          final item = _results[index];
                          final id = item['id']?.toString();
                          if (widget.excludeId != null && widget.excludeId == id) return const SizedBox.shrink();
                          return RepaintBoundary(
                            child: ElevatedActionCard(
                              slashVariant: CrystalSlashVariant.sequentialRow(index),
                              onTap: () {
                                HapticFeedback.lightImpact();
                                Navigator.of(context).pop(item);
                              },
                              padding: const EdgeInsets.all(AppTheme.space12),
                              child: Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: const Color(0x80E23B3B),
                                        width: 1.0,
                                      ),
                                    ),
                                    child: Text(
                                      (item['displayName']?.toString() ?? 'A').substring(0, 1).toUpperCase(),
                                      style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryRed),
                                    ),
                                  ),
                                  const SizedBox(width: AppTheme.space12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item['displayName']?.toString() ?? '',
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                        ),
                                        const SizedBox(height: AppTheme.space2),
                                        Text(
                                          [
                                            item['weightClass']?.toString(),
                                            item['province']?.toString(),
                                          ].where((p) => p != null && p.isNotEmpty).join(' • '),
                                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.add_circle_outline, color: AppTheme.primaryRed),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Athlete Search Screen for Officials
class AthleteSearchScreen extends ConsumerStatefulWidget {
  const AthleteSearchScreen({super.key});

  @override
  ConsumerState<AthleteSearchScreen> createState() => _AthleteSearchScreenState();
}

class _AthleteSearchScreenState extends ConsumerState<AthleteSearchScreen> {
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _isLoading = false;

  Future<void> _search() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final repo = ref.read(athleteRepositoryProvider);
      final list = await repo.searchAthletes(query);
      setState(() {
        _results = list;
      });
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const CrystalBackButton(),
        title: const Text('Search Athletes'),
        actions: const [CrystalHomeButton()],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.referee),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.space16,
                kToolbarHeight + 8,
                AppTheme.space16,
                24,
              ),
              child: Column(
                children: [
                  const SizedBox(height: AppTheme.space16),
                  TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      labelText: 'Enter Ring / Real Name',
                      suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search),
                    ),
                    onSubmitted: (_) => _search(),
                  ),
                  const SizedBox(height: AppTheme.space16),
                  if (_isLoading)
                    const Expanded(
                      child: CrystalScreenLoadingView(
                        itemCount: 4,
                        cardHeight: 74,
                        padding: EdgeInsets.zero,
                      ),
                    )
                  else
                    Expanded(
                      child: _results.isEmpty
                          ? Center(
                              child: Text(
                                _searchController.text.isEmpty
                                    ? 'Enter athlete name to verify roster eligibility.'
                                    : 'No matching athletes found.',
                                style: const TextStyle(color: AppTheme.textSecondary),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.only(bottom: 120),
                              itemCount: _results.length,
                              separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space10),
                              itemBuilder: (context, index) {
                                final item = _results[index];
                                final weightClass = item['weightClass']?.toString();
                                final province = item['province']?.toString();
                                return RepaintBoundary(
                                  child: ElevatedActionCard(
                                    slashVariant: CrystalSlashVariant.sequentialRow(index),
                                    padding: const EdgeInsets.all(AppTheme.space14),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: Colors.transparent,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: const Color(0x80E23B3B),
                                              width: 1.0,
                                            ),
                                          ),
                                          child: Text(
                                            (item['displayName']?.toString() ?? 'A').substring(0, 1).toUpperCase(),
                                            style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryRed),
                                          ),
                                        ),
                                        const SizedBox(width: AppTheme.space14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item['displayName'] ?? '',
                                                style: const TextStyle(
                                                  fontFamily: AppTheme.fontDisplay,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 15,
                                                  color: AppTheme.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: AppTheme.space4),
                                              Text(
                                                [weightClass, province].where((p) => p != null && p.isNotEmpty).join(' • '),
                                                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Icon(Icons.chevron_right, color: AppTheme.textMuted),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Evidence Upload Screen — the backend presign contract currently supports
/// AVATAR and DOCUMENT types only, so video evidence cannot be uploaded yet.
/// The screen says so instead of pretending.
class EvidenceUploadScreen extends StatelessWidget {
  const EvidenceUploadScreen({super.key});

  Future<void> _explainUnsupported(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          side: const BorderSide(color: AppTheme.cardBorder),
        ),
        title: const Text('Direct Evidence Protocol', style: TextStyle(fontFamily: AppTheme.fontDisplay)),
        content: const Text(
          'Video evidence upload requires federation high-bandwidth storage tiers that have '
          'not been enabled for this competition level yet. Document and scorepad evidence can be '
          'attached directly through official match dispute submissions.',
          style: TextStyle(color: AppTheme.textSecondary, height: 1.4),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Understood'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const CrystalBackButton(),
        title: const Text('Evidence Upload'),
        actions: const [CrystalHomeButton()],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.referee),
          ),
          SafeArea(
            bottom: false,
            child: CrystalVaporDissolve(
              bottomMargin: 12.0,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.space24,
                  kToolbarHeight + 8,
                  AppTheme.space24,
                  120,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppTheme.space16),
                    ElevatedActionCard(
                      slashVariant: const CrystalSlashVariant.crossedCard(),
                      padding: const EdgeInsets.all(AppTheme.space28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // 100% transparent crystal wireframe icon badge bordered in 1px crimson with Crimson icon
                          Container(
                            padding: const EdgeInsets.all(AppTheme.space16),
                            decoration: BoxDecoration(
                              color: Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0x80E23B3B),
                                width: 1.0,
                              ),
                            ),
                            child: const Icon(
                              Icons.videocam_off_outlined,
                              size: 44,
                              color: Color(0xFFE23B3B),
                            ),
                          ),
                          const SizedBox(height: AppTheme.space20),
                          const Text(
                            'Video Evidence Upload',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppTheme.space8),
                          const Text(
                            'High-bandwidth match video ingest is currently restricted to federation head tables and broadcast feeds.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.4),
                          ),
                          const SizedBox(height: AppTheme.space24),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.info_outline, size: 18),
                            label: const Text('Storage Policy & Protocol'),
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              _explainUnsupported(context);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
