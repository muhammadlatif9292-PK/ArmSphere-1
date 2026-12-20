import 'dart:async';
import 'dart:ui' show FontFeature;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/api/offline_sync.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/match_result_semantics.dart';
import '../../../core/widgets/armsphere_qr_scanner_modal.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/providers/referee_provider.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/live_matches_provider.dart';
import '../../../core/security/high_stakes_action_guard.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/rankings_provider.dart';
import '../../../core/providers/social_provider.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../tournament/services/tournament_offline_store.dart';
import '../widgets/live_scorepad_controller.dart';
import '../../../core/widgets/crystal_toast.dart';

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
  final scoreLine = (existing['scoreLine'] ?? existing['score'] ?? 'Not Recorded').toString();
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

  final outerTokens = ArmSphereThemeTokens.of(context);
  return showDialog<RefereeMatchConflictResolution>(
    context: context,
    barrierDismissible: false,
    barrierColor: outerTokens.scrimBase.withValues(alpha: 0.78),
    builder: (dialogCtx) {
      final tokens = ArmSphereThemeTokens.of(dialogCtx);
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return Dialog(
            backgroundColor: tokens.modalSurface,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: tokens.cardBorder, width: 1.0),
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
                          color: tokens.combatCrimson.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: tokens.combatCrimson.withValues(alpha: 0.45),
                            width: 1.0,
                          ),
                        ),
                        child: Icon(
                          Icons.gavel_rounded,
                          color: tokens.combatCrimson,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Recent Match Detected',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: tokens.textPure,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              canOverride
                                  ? '48-Hour Official Override Window Active'
                                  : 'Official Match Lock Active',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.textMuted,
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
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Summary Box
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: tokens.combatCrimson.withValues(alpha: 0.35),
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
                                color: tokens.combatCrimson.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: tokens.combatCrimson.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                armLabel.toUpperCase(),
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.combatCrimson,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'Recorded $recordedAgo',
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.textMuted,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$athleteAName vs $athleteBName',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: tokens.textPure,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '$armLabel • Score: $scoreLine • Winner: $winnerName • Recorded $recordedAgo',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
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
                          backgroundColor: tokens.primaryAccent.withValues(alpha: 0.12),
                          foregroundColor: tokens.primaryAccent,
                          side: BorderSide(
                            color: tokens.primaryAccent.withValues(alpha: 0.7),
                            width: 1.2,
                          ),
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
                          color: tokens.recessedSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.5),
                            width: 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Reason for Override *',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: tokens.primaryAccent,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              key: const ValueKey('referee_override_reason_input'),
                              controller: reasonController,
                              maxLines: 3,
                              minLines: 2,
                              style: TextStyle(
                                color: tokens.textPure,
                                fontSize: 13,
                              ),
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: tokens.cardSurface,
                                hintText:
                                    'e.g., Incorrect winner tapped, score correction after table review',
                                hintStyle: TextStyle(
                                  color: tokens.textMuted,
                                  fontSize: 12,
                                ),
                                errorText: reasonError,
                                contentPadding: const EdgeInsets.all(12),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(
                                    color: tokens.cardBorder,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(
                                    color: tokens.primaryAccent,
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
                                    tokens.primaryAccent.withValues(alpha: 0.16),
                                foregroundColor: tokens.primaryAccent,
                                side: BorderSide(
                                  color: tokens.primaryAccent,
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
                        backgroundColor: tokens.recessedSurface,
                        foregroundColor: tokens.textPure,
                        side: BorderSide(
                          color: tokens.cardBorder,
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
                      icon: Icon(
                        Icons.fast_forward_rounded,
                        size: 18,
                        color: tokens.textSecondary,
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
                      foregroundColor: tokens.textMuted,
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
              'Corner Blue')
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
    final tokens = ArmSphereThemeTokens.of(context);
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
          color: tokens.cardSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: tokens.combatCrimson.withValues(alpha: 0.45),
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
                    color: tokens.combatCrimson.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: tokens.combatCrimson.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    'SYNC REVIEW NEEDED (${conflicted.length})',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: tokens.combatCrimson,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const Spacer(),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.textMuted,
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
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.textPure,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('referee_resolve_offline_conflict_btn'),
              style: OutlinedButton.styleFrom(
                backgroundColor: tokens.primaryAccent.withValues(alpha: 0.14),
                foregroundColor: tokens.primaryAccent,
                side: BorderSide(
                  color: tokens.primaryAccent.withValues(alpha: 0.7),
                  width: 1.1,
                ),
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
  DateTime? _lastBackPressAt;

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

  bool _isSameScannedAthlete(
    Map<String, dynamic>? slot1Athlete,
    String? slot1Raw,
    Map<String, dynamic>? candidateAthlete,
    String candidateRaw,
  ) {
    final cleanCandidate = candidateRaw.trim();
    final cleanSlot1 = (slot1Raw ?? '').trim();
    if (cleanSlot1.isNotEmpty && cleanSlot1 == cleanCandidate) {
      return true;
    }
    if (slot1Athlete == null || candidateAthlete == null) return false;
    final slot1Keys = <String>{
      for (final key in const ['id', 'athleteId', 'userId'])
        if ((slot1Athlete[key] ?? '').toString().trim().isNotEmpty)
          slot1Athlete[key].toString().trim().toLowerCase(),
    };
    final candidateKeys = <String>{
      for (final key in const ['id', 'athleteId', 'userId'])
        if ((candidateAthlete[key] ?? '').toString().trim().isNotEmpty)
          candidateAthlete[key].toString().trim().toLowerCase(),
    };
    if (slot1Keys.any(candidateKeys.contains)) {
      return true;
    }
    final slot1Name =
        (slot1Athlete['athleteName'] ?? slot1Athlete['name'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final candidateName =
        (candidateAthlete['athleteName'] ?? candidateAthlete['name'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    return slot1Name.isNotEmpty && slot1Name == candidateName;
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

    if (_isSameScannedAthlete(_scannedAthlete1, _scannedRaw1, resolved, clean)) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Slot 1 athlete cannot be scanned again for Slot 2.',
          ),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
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

    final List<Widget> quickChips = [
      for (int idx = 0; idx < applied.length; idx++)
        Builder(
          builder: (chipCtx) {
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
                    TournamentOfflineStore.buildSettingsAthleteIdentityQr(
                      athleteId: athUserId,
                    ))
                .toString();
            final isAlreadySlot1 = slotNumber == 2 &&
                _isSameScannedAthlete(
                  _scannedAthlete1,
                  _scannedRaw1,
                  ath,
                  qrPayload,
                );

            final chipTokens = ArmSphereThemeTokens.of(chipCtx);
            return ActionChip(
              backgroundColor: isAlreadySlot1
                  ? chipTokens.recessedSurface.withValues(alpha: 0.45)
                  : chipTokens.recessedSurface,
              disabledColor:
                  chipTokens.recessedSurface.withValues(alpha: 0.45),
              side: BorderSide(
                color: chipTokens.cardBorder,
              ),
              avatar: Icon(
                isAlreadySlot1
                    ? Icons.lock_outline_rounded
                    : Icons.qr_code_2_rounded,
                size: 15,
                color: isAlreadySlot1
                    ? chipTokens.textMuted
                    : chipTokens.primaryAccent,
              ),
              label: Text(
                isAlreadySlot1 ? '$athName (1st Slot)' : athName,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: isAlreadySlot1
                      ? chipTokens.textMuted
                      : chipTokens.textPure,
                ),
              ),
              onPressed: isAlreadySlot1
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      Navigator.of(chipCtx).pop<String>(qrPayload);
                    },
            );
          },
        ),
    ];

    final scannedQr = await showArmSphereQrScanner<String>(
      context: context,
      title: slotNumber == 1
          ? 'Scan 1st Athlete QR'
          : 'Scan 2nd Athlete QR',
      subtitle: slotNumber == 1
          ? 'Scan the first athlete at $assignedTableName'
          : 'Scan the opponent athlete at $assignedTableName to verify matchup',
      manualHint: 'ARMSPHERE-ATHLETE-QR:... or Athlete ID',
      manualButtonLabel: 'Verify Athlete QR',
      quickPickerHeading: slotNumber == 1
          ? 'REGISTERED ATHLETES (1ST SLOT FALLBACK)'
          : 'REGISTERED ATHLETES (2ND SLOT FALLBACK)',
      quickPickerChips: quickChips,
      onValidate: (raw) async {
        final clean = raw.trim();
        if (clean.isEmpty) {
          return const QrScanValidationResult<String>.invalid(
            'Scan or enter a valid Athlete Profile QR code.',
          );
        }
        if (slotNumber == 2) {
          final candidate = TournamentOfflineStore.resolveAthleteFromQrOrQuery(
            tournament: tournament,
            rawInput: clean,
          );
          if (_isSameScannedAthlete(
            _scannedAthlete1,
            _scannedRaw1,
            candidate,
            clean,
          )) {
            return const QrScanValidationResult<String>.invalid(
              'Slot 1 athlete cannot be scanned again for Slot 2.',
            );
          }
        }
        return QrScanValidationResult<String>.valid(clean);
      },
    );

    if (scannedQr != null && scannedQr.trim().isNotEmpty && mounted) {
      _handleSingleAthleteQrScanned(
        slotNumber: slotNumber,
        rawQrInput: scannedQr.trim(),
        tournament: tournament,
        assignedTableNumber: assignedTableNumber,
        assignedTableName: assignedTableName,
      );
    }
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

    final confirmation = await ref.read(highStakesActionGuardProvider).confirm(
          context: context,
          action: isOverride
              ? HighStakesActionType.matchResultOverride48h
              : HighStakesActionType.refereeMatchSubmission,
          summary: isOverride
              ? 'Override completed bout result ($mId)'
              : 'Submit official table bout result ($mId)',
        );
    if (!confirmation.confirmed) {
      if (mounted && confirmation.message != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(content: Text(confirmation.message!)),
        );
      }
      return;
    }
    if (!mounted) return;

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

    final canonicalScoreLine = _isWalkoverForfeit
        ? 'Forfeit / Injury'
        : MatchResultSemanticsHelper.toCornerOrderedScoreLine(
            winnerPerspectiveScore: _scoreLine,
            isWinnerAthleteA: _selectedWinSide == 'A',
          );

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
      scoreLine: canonicalScoreLine,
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

    final tokens = ArmSphereThemeTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Simple, Clean Assignment Summary Card (Organization, Tournament Name, Table Number, Queued Count)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: tokens.cardSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: tokens.primaryAccent.withValues(alpha: 0.5),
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
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.primaryAccent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: tokens.primaryAccent),
                    ),
                    child: Text(
                      'TABLE $tableNumber',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tournamentTitle,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w900,
                  fontSize: 19,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.combatSteelBlue.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: tokens.combatSteelBlue.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Text(
                        '${myTablePending.length} Matches Queued on Table $tableNumber',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: tokens.combatSteelBlue,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.semanticEmerald.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: tokens.semanticEmerald.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Text(
                        '${myTableDone.length} Completed',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: tokens.semanticEmerald,
                        ),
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
              color: tokens.semanticEmerald.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tokens.semanticEmerald, width: 1.3),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  color: tokens.semanticEmerald,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _lastConfirmedSubmissionMessage!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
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
            color: tokens.cardSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: hasRedError
                  ? tokens.combatCrimson
                  : (isMatchVerified
                      ? tokens.semanticEmerald
                      : tokens.primaryAccent.withValues(alpha: 0.5)),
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
                        Flexible(
                          child: Text(
                            _scannedRaw1 == null
                                ? 'SCAN 1ST ATHLETE QR CODE'
                                : 'SCAN 2ND ATHLETE QR CODE',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w900,
                              fontSize: 13.5,
                              color: AppTheme.textPrimary,
                              letterSpacing: 0.5,
                            ),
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
                      color: tokens.modalSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: tokens.cardBorder,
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
                                color: tokens.combatCrimson
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: tokens.combatCrimson
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                '48H REFEREE OVERRIDE WINDOW',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.combatCrimson,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'Prior: ${(validation.matchedBout!['scoreLine'] ?? validation.matchedBout!['score'] ?? 'Not Recorded')}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'SELECT CORRECTED WINNER',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: _selectedWinSide == 'A'
                                      ? tokens.primaryAccent.withValues(alpha: 0.14)
                                      : tokens.recessedSurface,
                                  foregroundColor: _selectedWinSide == 'A'
                                      ? tokens.primaryAccent
                                      : tokens.textPure,
                                  side: BorderSide(
                                    color: _selectedWinSide == 'A'
                                        ? tokens.primaryAccent
                                        : tokens.cardBorder,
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
                                      ? tokens.primaryAccent.withValues(alpha: 0.14)
                                      : tokens.recessedSurface,
                                  foregroundColor: _selectedWinSide == 'B'
                                      ? tokens.primaryAccent
                                      : tokens.textPure,
                                  side: BorderSide(
                                    color: _selectedWinSide == 'B'
                                        ? tokens.primaryAccent
                                        : tokens.cardBorder,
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
                                selectedColor: const Color(0xFFD4AF5A)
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
                            backgroundColor: const Color(0xFFD4AF5A)
                                .withValues(alpha: 0.16),
                            foregroundColor: const Color(0xFFD4AF5A),
                            side: const BorderSide(
                              color: Color(0xFFD4AF5A),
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
                          ? tokens.semanticEmerald.withValues(alpha: 0.20)
                          : tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedWinSide == 'A'
                            ? tokens.semanticEmerald
                            : tokens.cardBorder,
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
                              ? tokens.semanticEmerald
                              : tokens.textSecondary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            (validatedBout['athleteAName'] ??
                                    validatedBout['player1Name'] ??
                                    'Athlete 1')
                                .toString(),
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w900,
                              fontSize: 14.5,
                              color: tokens.textPrimary,
                            ),
                          ),
                        ),
                        if (_selectedWinSide == 'A')
                          Text(
                            'WINNER',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: tokens.semanticEmerald,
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
                          ? tokens.semanticEmerald.withValues(alpha: 0.20)
                          : tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _selectedWinSide == 'B'
                            ? tokens.semanticEmerald
                            : tokens.cardBorder,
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
                              ? tokens.semanticEmerald
                              : tokens.textSecondary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            (validatedBout['athleteBName'] ??
                                    validatedBout['player2Name'] ??
                                    'Athlete 2')
                                .toString(),
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w900,
                              fontSize: 14.5,
                              color: tokens.textPrimary,
                            ),
                          ),
                        ),
                        if (_selectedWinSide == 'B')
                          Text(
                            'WINNER',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: tokens.semanticEmerald,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                Text(
                  'MATCH RESULT / SCORE',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.7,
                    color: tokens.textSecondary,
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
                        selectedColor: tokens.semanticEmerald.withValues(alpha: 0.28),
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
                          tokens.primaryAccent.withValues(alpha: 0.28),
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
                      backgroundColor: tokens.semanticEmerald,
                      foregroundColor:
                          tokens.isLight ? Colors.white : Colors.black,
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
    final tokens = ArmSphereThemeTokens.of(context);
    final bool isScanned = rawScan != null;
    final String athleteName = scannedAthlete != null
        ? (scannedAthlete['athleteName'] ?? scannedAthlete['name'] ?? 'Athlete')
            .toString()
        : (isScanned ? rawScan : 'Waiting for QR...');

    final Color borderColor = isError
        ? tokens.combatCrimson
        : (isVerified
            ? tokens.semanticEmerald
            : (isScanned
                ? tokens.primaryAccent
                : tokens.cardBorder));

    final Color bgColor = isError
        ? tokens.combatCrimson.withValues(alpha: 0.14)
        : (isVerified
            ? tokens.semanticEmerald.withValues(alpha: 0.14)
            : tokens.recessedSurface);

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

    final tokens = ArmSphereThemeTokens.of(context);
    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final router = GoRouter.maybeOf(context);
    final bool canRouterPop = router?.canPop() ?? false;
    final bool isStandaloneRoot =
        !insideRootShell && !canRouterPop && _activeAssignment == null;
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double listBottomPadding = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 20.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: PopScope(
        canPop: _activeAssignment == null && !isStandaloneRoot,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          if (_activeAssignment != null) {
            setState(() {
              _activeAssignment = null;
              _resetScannedAthletes();
            });
            return;
          }
          if (isStandaloneRoot) {
            final now = DateTime.now();
            if (_lastBackPressAt != null &&
                now.difference(_lastBackPressAt!) <= const Duration(seconds: 2)) {
              SystemNavigator.pop();
              return;
            }
            _lastBackPressAt = now;
            HapticFeedback.selectionClick();
            final messenger = ScaffoldMessenger.maybeOf(context);
            messenger?.hideCurrentSnackBar();
            messenger?.showSnackBar(
              CrystalSnackBar(
                content: const Text('Press back again to exit ArmSphere'),
                duration: const Duration(seconds: 2),
              ),
            );
          }
        },
        child: MythicBackdropScaffold(
          visualSlot: ArmSphereVisualSlot.refereeTable,
          backdropMode: MythicBackdropMode.ambient,
          extendBody: true,
          appBar: MythicAppBar(
            leading: _activeAssignment != null
                ? CrystalBackButton(
                    onPressed: () => setState(() {
                      _activeAssignment = null;
                      _resetScannedAthletes();
                    }),
                  )
                : (canRouterPop && !insideRootShell
                    ? const CrystalBackButton(fallbackRoute: '/referee/dashboard')
                    : null),
            title: _activeAssignment != null ? 'Referee Assignment' : 'Referee Panel',
            actions: [
              if (_activeAssignment == null) ...[
                CrystalIconPillButton(
                  tooltip: 'Switch Role',
                  icon: Icons.swap_horiz_rounded,
                  onPressed: () => context.push('/settings/roles'),
                ),
                const SizedBox(width: 4),
                CrystalIconPillButton(
                  tooltip: 'Settings',
                  icon: Icons.settings_outlined,
                  onPressed: () => context.push('/settings'),
                ),
                if (canRouterPop) ...[
                  const SizedBox(width: 4),
                  const CrystalHomeButton(homeRoute: '/referee/dashboard'),
                ],
              ] else
                CrystalHomeButton(
                  homeRoute: '/referee/dashboard',
                  tooltip: 'Referee Panel',
                  onPressed: () => setState(() {
                    _activeAssignment = null;
                    _resetScannedAthletes();
                  }),
                ),
            ],
          ),
          body: CrystalVaporDissolve(
            bottomMargin: bottomDockGap,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AppTheme.space16,
              10,
              AppTheme.space16,
              listBottomPadding,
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
                        color: tokens.primaryAccent,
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
                                      ? tokens.semanticEmerald
                                      : tokens.textMuted,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                CrystalSnackBar(
                                  content: Text(e.toString()),
                                  backgroundColor: tokens.combatCrimson,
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
                      color: tokens.primaryAccent,
                    ),
                  ),
                  const SizedBox(height: AppTheme.space12),
                  if (refereeAssignments.isEmpty && acceptedClubWars.isEmpty)
                    ElevatedActionCard(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'No tournament or Official Club War assignments for your referee account yet. Assignments appear here when a Tournament Operator selects you for a table or when you accept an Official Rated Club War invitation.',
                        style: TextStyle(
                          fontSize: 13,
                          color: tokens.textSecondary,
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
                          borderColor: tokens.primaryAccent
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
                                  color: tokens.primaryAccent
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: tokens.primaryAccent,
                                  ),
                                ),
                                child: Icon(
                                  Icons.table_restaurant_rounded,
                                  color: tokens.primaryAccent,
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
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: tokens.primaryAccent,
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
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 16,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Table ${assignment['assignedTableNumber']}',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: tokens.semanticEmerald,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 16,
                                color: tokens.primaryAccent,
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
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppTheme.space12),
                  _RefereeScorepadHeroCard(
                    onTap: () => context.push('/referee/submit-scorepad'),
                  ),
                  const SizedBox(height: AppTheme.space12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  ),
                ],
              ],
            ),
          ),
        ),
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
    final outerTokens = ArmSphereThemeTokens.of(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: outerTokens.modalSurface,
      barrierColor: outerTokens.scrimBase.withValues(alpha: 0.78),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: outerTokens.cardBorder, width: 1.2),
      ),
      builder: (ctx) {
        final tokens = ArmSphereThemeTokens.of(ctx);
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
                      Icon(
                        Icons.qr_code_scanner_rounded,
                        color: tokens.primaryAccent,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Verify Bout #${bout['boutOrder'] ?? 1} Profile QRs',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: tokens.textPure,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(modalCtx).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Scan or enter each athlete\'s permanent Settings Profile QR code before starting the bout.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      onPressed: isVerifying
                          ? null
                          : () async {
                              final scanned = await showArmSphereRawQrScanner(
                                context: modalCtx,
                                title: 'Bout #${bout['boutOrder'] ?? 1} Profile QR',
                                subtitle:
                                    "Align the athlete's permanent Profile QR inside the frame",
                                manualHint: 'ARMSPHERE-ATHLETE-QR:... or Athlete ID',
                                manualButtonLabel: 'Verify Athlete QR',
                              );
                              if (scanned != null && scanned.trim().isNotEmpty) {
                                qrTextCtrl.text = scanned.trim();
                                await verifyQrPayload(scanned.trim());
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        backgroundColor: tokens.primaryAccent.withValues(alpha: 0.14),
                        foregroundColor: tokens.textPure,
                        side: BorderSide(
                          color: tokens.primaryAccent,
                          width: 1.2,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: Icon(
                        Icons.qr_code_scanner_rounded,
                        size: 19,
                        color: tokens.primaryAccent,
                      ),
                      label: Text(
                        'OPEN CAMERA QR SCANNER',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          color: tokens.textPure,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: qrTextCtrl,
                    onSubmitted: verifyQrPayload,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: tokens.recessedSurface,
                      hintText: 'Or paste permanent Profile QR...',
                      prefixIcon: Icon(
                        Icons.qr_code_2_rounded,
                        color: tokens.primaryAccent,
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(
                          Icons.check_circle_outline_rounded,
                          color: tokens.primaryAccent,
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
                            backgroundColor: tokens.recessedSurface,
                            foregroundColor: tokens.textPure,
                            side: BorderSide(
                              color: challengerVerified
                                  ? tokens.semanticEmerald
                                  : tokens.primaryAccent.withValues(alpha: 0.45),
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
                                ? tokens.semanticEmerald
                                : tokens.primaryAccent,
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
                            backgroundColor: tokens.recessedSurface,
                            foregroundColor: tokens.textPure,
                            side: BorderSide(
                              color: opponentVerified
                                  ? tokens.semanticEmerald
                                  : tokens.primaryAccent.withValues(alpha: 0.45),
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
                                ? tokens.semanticEmerald
                                : tokens.primaryAccent,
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
                            ? tokens.combatCrimson.withValues(alpha: 0.14)
                            : tokens.semanticEmerald.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: feedbackIsError
                              ? tokens.combatCrimson
                              : tokens.semanticEmerald,
                        ),
                      ),
                      child: Text(
                        feedbackMsg!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: feedbackIsError
                              ? tokens.combatCrimson
                              : tokens.textPure,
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
    final tokens = ArmSphereThemeTokens.of(context);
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
        borderColor: tokens.primaryAccent.withValues(alpha: 0.45),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tokens.primaryAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    'OFFICIAL CLUB WAR INVITE',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: tokens.primaryAccentLight,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  boutCount == 1 ? '1 Bout' : '$boutCount Bouts',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '$cName vs. $oName',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: tokens.textPure,
              ),
            ),
            if (locationName.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Venue: $locationName',
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => onRespond('DECLINE'),
                  child: Text(
                    'Decline',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w700,
                      color: tokens.combatCrimson,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: tokens.primaryAccent.withValues(alpha: 0.14),
                    foregroundColor: tokens.textPure,
                    side: BorderSide(
                      color: tokens.primaryAccent.withValues(alpha: 0.55),
                      width: 1.1,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => onRespond('ACCEPT'),
                  icon: Icon(
                    Icons.verified_outlined,
                    size: 16,
                    color: tokens.primaryAccent,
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
    final tokens = ArmSphereThemeTokens.of(context);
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
        borderColor: tokens.primaryAccent.withValues(alpha: 0.45),
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tokens.primaryAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    'OFFICIAL RATED CLUB WAR',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: tokens.primaryAccentLight,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'Score $cScore – $oScore',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.primaryAccent,
                    fontFeatures: const [FontFeature.tabularFigures()],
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
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 15.5,
                      fontWeight: FontWeight.bold,
                      color: tokens.textPure,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onOpenFightCard,
                  child: Text(
                    'Fight Card',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tokens.primaryAccent,
                    ),
                  ),
                ),
              ],
            ),
            if (bouts.isNotEmpty) ...[
              Divider(height: 14, color: tokens.cardBorder),
              for (final bout in bouts) ...[
                _buildBoutRow(bout, tokens),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBoutRow(
    Map<String, dynamic> bout,
    ArmSphereThemeTokens tokens,
  ) {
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
          color: tokens.recessedSurface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tokens.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Bout #$order • $wc • $arm',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.primaryAccentLight,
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
                        ? tokens.primaryAccent
                        : tokens.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '$cAthName vs. $oAthName',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.textPure,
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
                    icon: Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 14,
                      color: tokens.primaryAccent,
                    ),
                    label: Text(
                      'Verify QRs',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent.withValues(alpha: 0.14),
                      foregroundColor: tokens.textPure,
                      side: BorderSide(
                        color: tokens.primaryAccent.withValues(alpha: 0.5),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () => onOpenBoutScorepad(bout),
                    icon: Icon(
                      Icons.timer_outlined,
                      size: 14,
                      color: tokens.primaryAccent,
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
            ? const Color(0x4DD4AF5A)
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
    final tokens = ArmSphereThemeTokens.of(context);
    return ElevatedActionCard(
      onTap: () {
        HapticFeedback.mediumImpact();
        onTap();
      },
      borderColor: tokens.combatCrimson.withValues(alpha: 0.45),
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
                color: tokens.combatCrimson.withValues(alpha: 0.55),
                width: 1.0,
              ),
              boxShadow: const [],
            ),
            child: Icon(
              Icons.sports_score_rounded,
              size: 26,
              color: tokens.combatCrimson,
            ),
          ),
          const SizedBox(width: AppTheme.space16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Live Table Scorepad',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: tokens.textPrimary,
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
                          color: tokens.combatCrimson.withValues(alpha: 0.55),
                          width: 1.0,
                        ),
                      ),
                      child: Text(
                        'LIVE',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: tokens.combatCrimson,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Icon(
            Icons.arrow_forward_ios_rounded,
            size: 16,
            color: tokens.textSecondary,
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
    final tokens = ArmSphereThemeTokens.of(context);
    return ElevatedActionCard(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      borderRadius: 18,
      borderColor: tokens.cardBorder,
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
                color: tokens.primaryAccent.withValues(alpha: 0.5),
                width: 1.0,
              ),
            ),
            child: Icon(icon, size: 22, color: tokens.primaryAccent),
          ),
          const SizedBox(height: AppTheme.space8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: tokens.textPure,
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
    final tokens = ArmSphereThemeTokens.of(context);
    final certsAsync = ref.watch(refereeCertificationsProvider);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.refereeTable,
      backdropMode: MythicBackdropMode.ambient,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Certifications',
        actions: [CrystalHomeButton()],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: MediaQuery.paddingOf(context).bottom + 8.0,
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
                    Icon(Icons.error_outline, size: 40, color: tokens.combatCrimson),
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
                padding: EdgeInsets.fromLTRB(
                  AppTheme.space24,
                  12,
                  AppTheme.space24,
                  MediaQuery.paddingOf(context).bottom + 36,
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
                                color: tokens.primaryAccent.withValues(alpha: 0.55),
                                width: 1.0,
                              ),
                            ),
                            child: Icon(
                              Icons.workspace_premium_outlined,
                              size: 36,
                              color: tokens.primaryAccent,
                            ),
                          ),
                          const SizedBox(height: AppTheme.space12),
                          Text(
                            'No referee certifications yet',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppTheme.space8),
                          Text(
                            'Referee certifications are issued by ArmSphere Administration, registered sanctioning organizations, or eligible teams. Apply for a referee role to receive your official credential.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: tokens.textSecondary,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: AppTheme.space16),
                          OutlinedButton.icon(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              context.push('/settings/roles/apply');
                            },
                            icon: Icon(
                              Icons.how_to_reg_rounded,
                              size: 16,
                              color: tokens.primaryAccent,
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: tokens.primaryAccent.withValues(alpha: 0.55),
                              ),
                            ),
                            label: Text(
                              'Apply for Referee Role',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                                color: tokens.primaryAccent,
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
              padding: EdgeInsets.fromLTRB(
                AppTheme.space16,
                12,
                AppTheme.space16,
                MediaQuery.paddingOf(context).bottom + 36,
              ),
              itemCount: certs.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space12),
              itemBuilder: (context, index) {
                final c = certs[index];
                final status = c['status']?.toString() ?? 'ACTIVE';
                final issuedAt = c['issuedAt']?.toString();
                final expires = c['expiresAt']?.toString();
                final issuerType =
                    (c['issuerType'] ?? '').toString().trim().toUpperCase();
                final rawIssuer = (c['issuerDisplayName'] ??
                        c['issuingOrganizationName'] ??
                        c['issuingTeamName'] ??
                        c['issuingBody'] ??
                        '')
                    .toString()
                    .trim();
                final badgeLabel = (c['badgeLabel'] ?? '').toString().trim();
                final issuerName = issuerType == 'ARMSPHERE'
                    ? 'ArmSphere'
                    : ArmSphereFormatters.formatOrganizationName(
                        rawIssuer,
                        fallback: 'ArmSphere',
                      );
                final displayIssuerBadge = badgeLabel.isNotEmpty
                    ? badgeLabel
                    : 'Certified by $issuerName';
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
                              color: tokens.primaryAccent.withValues(alpha: 0.5),
                              width: 1.0,
                            ),
                          ),
                          child: Icon(Icons.verified, size: 24, color: tokens.primaryAccent),
                        ),
                        const SizedBox(width: AppTheme.space14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c['certificationLevel']?.toString() ?? 'Official Referee',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              const SizedBox(height: AppTheme.space4),
                              Text(
                                displayIssuerBadge,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.primaryAccent,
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
  String _quickFormat = 'BO5';
  int _customWinnerPins = 3;
  int _customLoserPins = 0;
  String _winnerPerspectiveScore = '3-0';
  String _quickResultMethod = 'SCORE_LINE';
  String _score = '3-0';
  int _formatRounds = 5;
  bool _isLoading = false;
  bool _isLiveScorepadMode = true;

  int get _targetWins => _formatRounds >= 99 ? 999 : (_formatRounds ~/ 2) + 1;

  List<String> _quickScoreOptionsForFormat(String format) {
    switch (format) {
      case 'BO1':
        return const ['1-0'];
      case 'BO3':
        return const ['2-0', '2-1'];
      case 'BO5':
        return const ['3-0', '3-1', '3-2'];
      case 'BO7':
        return const ['4-0', '4-1', '4-2', '4-3'];
      case 'CUSTOM':
      default:
        return const [];
    }
  }

  void _selectQuickFormat(String format) {
    HapticFeedback.selectionClick();
    setState(() {
      _quickFormat = format;
      _quickResultMethod = 'SCORE_LINE';
      switch (format) {
        case 'BO1':
          _formatRounds = 1;
          _winnerPerspectiveScore = '1-0';
          break;
        case 'BO3':
          _formatRounds = 3;
          _winnerPerspectiveScore = '2-0';
          break;
        case 'BO5':
          _formatRounds = 5;
          _winnerPerspectiveScore = '3-0';
          break;
        case 'BO7':
          _formatRounds = 7;
          _winnerPerspectiveScore = '4-0';
          break;
        case 'CUSTOM':
          _formatRounds = 99;
          if (_customWinnerPins <= _customLoserPins) {
            _customWinnerPins = _customLoserPins + 1;
          }
          _winnerPerspectiveScore = '$_customWinnerPins-$_customLoserPins';
          break;
      }
      _score = _canonicalQuickScoreLine;
    });
  }

  void _adjustCustomWinnerPins(int delta) {
    final minWinner = _customLoserPins + 1;
    final next = (_customWinnerPins + delta).clamp(minWinner, 25);
    if (next == _customWinnerPins) return;
    HapticFeedback.selectionClick();
    setState(() {
      _quickResultMethod = 'SCORE_LINE';
      _customWinnerPins = next;
      _winnerPerspectiveScore = '$_customWinnerPins-$_customLoserPins';
      _score = _canonicalQuickScoreLine;
    });
  }

  void _adjustCustomLoserPins(int delta) {
    final maxLoser = _customWinnerPins - 1;
    if (maxLoser < 0) return;
    final next = (_customLoserPins + delta).clamp(0, maxLoser);
    if (next == _customLoserPins) return;
    HapticFeedback.selectionClick();
    setState(() {
      _quickResultMethod = 'SCORE_LINE';
      _customLoserPins = next;
      _winnerPerspectiveScore = '$_customWinnerPins-$_customLoserPins';
      _score = _canonicalQuickScoreLine;
    });
  }

  bool get _isTournamentMatchContext =>
      widget.match != null &&
      widget.match!['id'] != null &&
      (widget.match!['bracketId'] != null ||
          widget.match!['tournamentId'] != null ||
          widget.match!['eventId'] != null ||
          widget.match!['round'] != null ||
          widget.match!['roundNumber'] != null);

  String get _canonicalQuickScoreLine {
    if (_quickResultMethod == 'FORFEIT_INJURY') {
      return 'Forfeit / Injury';
    }
    if (_quickResultMethod == 'WALKOVER') {
      return 'Walkover';
    }
    return MatchResultSemanticsHelper.toCornerOrderedScoreLine(
      winnerPerspectiveScore: _winnerPerspectiveScore,
      isWinnerAthleteA: _winnerSide == 'challenger',
    );
  }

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
          'displayName': (bName != null && bName.isNotEmpty) ? bName : 'Opponent (Blue)',
        };
      }
      if (m['arm'] != null && m['arm'].toString().isNotEmpty) {
        final rawArm = m['arm'].toString().trim().toUpperCase();
        _arm = rawArm.contains('LEFT') ? 'LEFT' : 'RIGHT';
      }
    }
    _score = _canonicalQuickScoreLine;
  }

  Widget _buildArmSegmentedToggle(ArmSphereThemeTokens tokens) {
    Widget buildSegment({
      required String value,
      required String label,
      required bool isLeft,
    }) {
      final bool isSelected = _arm == value;
      final BorderRadius segmentRadius = isLeft
          ? const BorderRadius.horizontal(left: Radius.circular(11))
          : const BorderRadius.horizontal(right: Radius.circular(11));
      return Expanded(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey<String>('quick_entry_arm_${value.toLowerCase()}'),
            borderRadius: segmentRadius,
            onTap: () {
              if (_arm == value) return;
              HapticFeedback.lightImpact();
              setState(() => _arm = value);
            },
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              height: 38,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: isSelected
                    ? tokens.primaryAccent.withValues(alpha: 0.16)
                    : Colors.transparent,
                borderRadius: segmentRadius,
                border: Border.all(
                  color: isSelected ? tokens.primaryAccent : tokens.cardBorder,
                  width: isSelected ? 1.2 : 1.0,
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (isSelected) ...[
                      Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: tokens.primaryAccent,
                      ),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      label,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12.5,
                        fontWeight:
                            isSelected ? FontWeight.w800 : FontWeight.w600,
                        height: 1.0,
                        color:
                            isSelected ? tokens.textPure : tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 38,
      width: double.infinity,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          buildSegment(value: 'RIGHT', label: 'Right Arm', isLeft: true),
          buildSegment(value: 'LEFT', label: 'Left Arm', isLeft: false),
        ],
      ),
    );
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
        cornerLabel: forChallenger ? 'Red Corner' : 'Blue Corner',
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

  void _confirmAndSubmitQuickEntry() {
    if (_isLoading) return;
    final challengerId = _challenger?['id']?.toString() ?? '';
    final opponentId = _opponent?['id']?.toString() ?? '';
    if (challengerId.isEmpty || opponentId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Select both the challenger and the opponent.'),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final canonicalScore = _canonicalQuickScoreLine;
    final redName = _challenger?['displayName']?.toString() ?? 'Corner Red';
    final blueName = _opponent?['displayName']?.toString() ?? 'Corner Blue';
    final winnerName = _winnerSide == 'challenger' ? redName : blueName;
    final armLabel = _arm == 'LEFT' ? 'Left Arm' : 'Right Arm';
    final outcomeSummary = _quickResultMethod == 'SCORE_LINE'
        ? '$winnerName ($_winnerPerspectiveScore winner • Corner score $canonicalScore)'
        : '$winnerName ($canonicalScore)';

    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final tokens = ArmSphereThemeTokens.of(ctx);
        return CrystalModalSheet(
          title: 'CONFIRM OFFICIAL RESULT',
          subtitle: '$armLabel • Quick Entry Audit Lock',
          headerIcon: Icons.verified_rounded,
          accentColor: tokens.primaryAccent,
          secondaryActionLabel: 'Edit Result',
          onSecondaryAction: () => Navigator.of(ctx).pop(),
          primaryActionLabel: 'Confirm & Submit Result',
          primaryActionIcon: Icons.gavel_rounded,
          isPrimaryLoading: _isLoading,
          onPrimaryAction: _isLoading
              ? null
              : () {
                  Navigator.of(ctx).pop();
                  _submit();
                },
          child: Container(
            padding: const EdgeInsets.all(AppTheme.space14),
            decoration: BoxDecoration(
              color: tokens.recessedSurface,
              borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
              border: Border.all(color: tokens.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$redName (Red)  vs  $blueName (Blue)',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: tokens.textPure,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Arm: $armLabel',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Official Outcome: $outcomeSummary',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: tokens.primaryAccent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _submit({
    String submissionMode = 'NORMAL',
    String? targetMatchId,
    String? overrideReason,
  }) async {
    if (_isLoading) return;

    final challengerId = _challenger?['id']?.toString();
    final opponentId = _opponent?['id']?.toString();
    if (challengerId == null ||
        opponentId == null ||
        challengerId.isEmpty ||
        opponentId.isEmpty) {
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

    final isTournamentMatch = _isTournamentMatchContext;
    final isQuickNonNumeric = !_isLiveScorepadMode &&
        isTournamentMatch &&
        (_quickResultMethod == 'FORFEIT_INJURY' ||
            _quickResultMethod == 'WALKOVER');
    final effectiveScoreLine = _isLiveScorepadMode
        ? _score
        : _canonicalQuickScoreLine;
    if (!_isLiveScorepadMode) {
      _score = effectiveScoreLine;
    }

    late final String derivedWinnerSide;
    if (isQuickNonNumeric) {
      derivedWinnerSide = _winnerSide == 'opponent' ? 'opponent' : 'challenger';
    } else {
      // Derive winner strictly from the canonical Corner-Ordered scoreline
      // so score and winner can never contradict.
      final scoreParts =
          effectiveScoreLine.split('-').map((p) => int.tryParse(p.trim())).toList();
      if (scoreParts.length != 2 ||
          scoreParts[0] == null ||
          scoreParts[1] == null ||
          scoreParts[0] == scoreParts[1]) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('Select a decisive non-tie scoreline before submitting.'),
            backgroundColor: AppTheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      derivedWinnerSide =
          scoreParts[0]! > scoreParts[1]! ? 'challenger' : 'opponent';
    }
    final winnerId =
        derivedWinnerSide == 'challenger' ? challengerId : opponentId;

    final normalizedMode = submissionMode.trim().toUpperCase();
    final isOverrideMode = normalizedMode == 'OVERRIDE';
    final idempotencyKey =
        'idem_scorepad_${challengerId}_${opponentId}_${_arm}_${effectiveScoreLine}_${normalizedMode}_${DateTime.now().millisecondsSinceEpoch}';

    setState(() => _isLoading = true);

    final confirmation = await ref.read(highStakesActionGuardProvider).confirm(
          context: context,
          action: isOverrideMode
              ? HighStakesActionType.matchResultOverride48h
              : HighStakesActionType.refereeMatchSubmission,
          summary: isOverrideMode
              ? 'Override official match result ($effectiveScoreLine)'
              : 'Submit official match result ($effectiveScoreLine)',
        );
    if (!confirmation.confirmed) {
      if (mounted) {
        setState(() => _isLoading = false);
        if (confirmation.message != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            CrystalSnackBar(content: Text(confirmation.message!)),
          );
        }
      }
      return;
    }
    if (!mounted) return;

    try {
      if (isTournamentMatch && normalizedMode != 'NEXT_ROUND') {
        await ref.read(tournamentRepositoryProvider).submitTournamentResult(
              matchId: widget.match!['id'].toString(),
              winnerId: winnerId,
              scoreLine: effectiveScoreLine,
              scorePerspective: 'CORNER_ORDERED',
              winMethod: isQuickNonNumeric ? _quickResultMethod : 'SCORE_LINE',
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
          'scoreLine': effectiveScoreLine,
          'scorePerspective': 'CORNER_ORDERED',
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
            backgroundColor: AppTheme.goldPrimary,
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
                _opponent?['displayName']?.toString() ?? 'Corner Blue',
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
        : (_opponent?['displayName'] ?? 'Corner Blue');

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
    final tokens = ArmSphereThemeTokens.of(context);
    final challengerDisplayName = _challenger?['displayName']?.toString() ?? 'Corner Red (Select)';
    final opponentDisplayName = _opponent?['displayName']?.toString() ?? 'Corner Blue (Select)';

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.refereeTable,
      backdropMode: MythicBackdropMode.ambient,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(),
        title: 'Referee Table Scorepad',
        actions: [
          const CrystalHomeButton(),
        ],
        // Pinned mode toggle: always reachable regardless of scroll position.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.space16,
              0,
              AppTheme.space16,
              10,
            ),
            child: SegmentedButton<bool>(
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return tokens.primaryAccent.withValues(alpha: 0.14);
                  }
                  return Colors.transparent;
                }),
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return tokens.textPure;
                  }
                  return tokens.textSecondary;
                }),
                iconColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return tokens.primaryAccent;
                  }
                  return tokens.textSecondary;
                }),
                side: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return BorderSide(color: tokens.primaryAccent, width: 1.2);
                  }
                  return BorderSide(color: tokens.cardBorder, width: 1.0);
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
        ),
      ),
      body: CrystalVaporDissolve(
        bottomMargin: MediaQuery.paddingOf(context).bottom + 8.0,
        child: _isLiveScorepadMode
            ? SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.space16,
                  10,
                  AppTheme.space16,
                  MediaQuery.paddingOf(context).bottom + 36,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const RefereeOfflineConflictNoticeBanner(),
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
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: tokens.primaryAccent.withValues(alpha: 0.55),
                              width: 1.0,
                            ),
                          ),
                          child: Icon(
                            Icons.sports,
                            size: 36,
                            color: tokens.primaryAccent,
                          ),
                        ),
                        const SizedBox(height: AppTheme.space16),
                        Text(
                          'Select Table Competitors',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                            color: tokens.textPure,
                          ),
                        ),
                        const SizedBox(height: AppTheme.space8),
                        Text(
                          'Select athletes for Corner Red and Corner Blue to unlock the live interactive scorepad.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: tokens.textSecondary, fontSize: 13, height: 1.4),
                        ),
                        const SizedBox(height: AppTheme.space20),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                  side: BorderSide(color: tokens.combatCrimson.withValues(alpha: 0.55)),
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
                                  side: BorderSide(color: tokens.combatSteelBlue.withValues(alpha: 0.65)),
                                ),
                                onPressed: () => _pickAthlete(false),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _opponent?['displayName']?.toString() ?? '+ Blue Corner',
                                    maxLines: 1,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppTheme.space16),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'PRE-BOUT FORMAT & ARM CONFIGURATION',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: _buildArmSegmentedToggle(tokens),
                        ),
                        const SizedBox(height: 10),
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
                                        ? tokens.primaryAccent
                                        : tokens.textSecondary,
                                  ),
                                ),
                                selected: _formatRounds == rounds,
                                selectedColor: tokens.primaryAccent.withValues(alpha: 0.16),
                                backgroundColor: Colors.transparent,
                                side: BorderSide(
                                  color: _formatRounds == rounds
                                      ? tokens.primaryAccent
                                      : tokens.cardBorder,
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
                else ...[
                  ElevatedActionCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTheme.space14,
                      vertical: AppTheme.space12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'PRE-BOUT FORMAT & ARM CONFIGURATION',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _buildArmSegmentedToggle(tokens),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTheme.space12),
                  LiveScorepadController(
                    challengerName: challengerDisplayName,
                    opponentName: opponentDisplayName,
                    arm: _arm,
                    maxPoints: _targetWins,
                    initialFormatRounds: _formatRounds,
                    onFormatChanged: (r) => setState(() => _formatRounds = r),
                    onMatchFinished: _handleLiveMatchFinished,
                  ),
                ],
                  ],
                ),
              )
            : _buildZeroScrollQuickEntry(tokens),
      ),
    );
  }

  Widget _buildZeroScrollQuickEntry(ArmSphereThemeTokens tokens) {
    final bottomPad = MediaQuery.paddingOf(context).bottom + 14.0;
    final scoreOptions = _quickScoreOptionsForFormat(_quickFormat);
    const formats = <(String, String)>[
      ('BO1', 'BO1'),
      ('BO3', 'BO3'),
      ('BO5', 'BO5'),
      ('BO7', 'BO7'),
      ('CUSTOM', 'Custom'),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          key: const ValueKey('quick_entry_scroll'),
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            AppTheme.space14,
            8,
            AppTheme.space14,
            bottomPad,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 8 - bottomPad)
                  .clamp(0.0, double.infinity),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const RefereeOfflineConflictNoticeBanner(),
                    ElevatedActionCard(
                      watermark: ForgedWatermarkType.refereeStrap,
                      slashVariant: const CrystalSlashVariant.crossedCard(
                        watermark: ForgedWatermarkType.refereeStrap,
                      ),
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // 1. Side-by-side 2-column Corner Competitor Cards
                          Row(
                            children: [
                              Expanded(
                                child: _quickCornerCard(
                                  key: const ValueKey('quick_entry_red_corner_card'),
                                  tokens: tokens,
                                  cornerTitle: 'RED CORNER',
                                  accentColor: tokens.combatCrimson,
                                  athlete: _challenger,
                                  fallbackLabel: 'Tap / Scan',
                                  isWinner: _winnerSide == 'challenger',
                                  onTap: () => _pickAthlete(true),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _quickCornerCard(
                                  key: const ValueKey('quick_entry_blue_corner_card'),
                                  tokens: tokens,
                                  cornerTitle: 'BLUE CORNER',
                                  accentColor: tokens.combatSteelBlue,
                                  athlete: _opponent,
                                  fallbackLabel: 'Tap / Scan',
                                  isWinner: _winnerSide == 'opponent',
                                  onTap: () => _pickAthlete(false),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // 2. Compact Arm Toggle
                          SizedBox(
                            height: 38,
                            child: _buildArmSegmentedToggle(tokens),
                          ),
                          const SizedBox(height: 10),

                          // 3. Single-row Format Selector: BO1 | BO3 | BO5 | BO7 | Custom
                          Text(
                            'MATCH FORMAT',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              for (int i = 0; i < formats.length; i++) ...[
                                if (i > 0) const SizedBox(width: 5),
                                Expanded(
                                  child: _quickFormatPill(
                                    key: ValueKey('quick_entry_format_${formats[i].$1}'),
                                    tokens: tokens,
                                    label: formats[i].$2,
                                    isSelected: _quickFormat == formats[i].$1,
                                    onTap: () => _selectQuickFormat(formats[i].$1),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),

                          // 4. Clean non-truncating Red Wins | Blue Wins toggle
                          Text(
                            'WINNER',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          SizedBox(
                            height: 38,
                            child: Row(
                              children: [
                                Expanded(
                                  child: _quickWinnerSegment(
                                    key: const ValueKey('quick_entry_winner_red'),
                                    tokens: tokens,
                                    label: 'Red Wins',
                                    accentColor: tokens.combatCrimson,
                                    isSelected: _winnerSide == 'challenger',
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      setState(() {
                                        _winnerSide = 'challenger';
                                        _score = _canonicalQuickScoreLine;
                                      });
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _quickWinnerSegment(
                                    key: const ValueKey('quick_entry_winner_blue'),
                                    tokens: tokens,
                                    label: 'Blue Wins',
                                    accentColor: tokens.combatSteelBlue,
                                    isSelected: _winnerSide == 'opponent',
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      setState(() {
                                        _winnerSide = 'opponent';
                                        _score = _canonicalQuickScoreLine;
                                      });
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),

                          // 5. Dynamic Perspective-Locked Score Selector / Custom Steppers
                          Text(
                            _quickFormat == 'CUSTOM'
                                ? 'CUSTOM PIN SCORE'
                                : 'WINNING SCORE',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          if (_quickFormat == 'CUSTOM')
                            Row(
                              children: [
                                Expanded(
                                  child: _quickPinStepper(
                                    tokens: tokens,
                                    label: 'Winner Pins',
                                    value: _customWinnerPins,
                                    valueKey: const ValueKey('quick_entry_custom_winner_val'),
                                    decKey: const ValueKey('quick_entry_custom_winner_dec'),
                                    incKey: const ValueKey('quick_entry_custom_winner_inc'),
                                    canDecrement: _customWinnerPins > _customLoserPins + 1,
                                    canIncrement: _customWinnerPins < 25,
                                    accentColor: tokens.primaryAccent,
                                    onDecrement: () => _adjustCustomWinnerPins(-1),
                                    onIncrement: () => _adjustCustomWinnerPins(1),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _quickPinStepper(
                                    tokens: tokens,
                                    label: 'Loser Pins',
                                    value: _customLoserPins,
                                    valueKey: const ValueKey('quick_entry_custom_loser_val'),
                                    decKey: const ValueKey('quick_entry_custom_loser_dec'),
                                    incKey: const ValueKey('quick_entry_custom_loser_inc'),
                                    canDecrement: _customLoserPins > 0,
                                    canIncrement: _customLoserPins < _customWinnerPins - 1,
                                    accentColor: tokens.textSecondary,
                                    onDecrement: () => _adjustCustomLoserPins(-1),
                                    onIncrement: () => _adjustCustomLoserPins(1),
                                  ),
                                ),
                              ],
                            )
                          else
                            Row(
                              children: [
                                for (int i = 0; i < scoreOptions.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 6),
                                  Expanded(
                                    child: _quickScorePill(
                                      key: ValueKey('quick_entry_score_${scoreOptions[i]}'),
                                      tokens: tokens,
                                      label: scoreOptions[i],
                                      isSelected: _quickResultMethod == 'SCORE_LINE' &&
                                          _winnerPerspectiveScore == scoreOptions[i],
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        setState(() {
                                          _quickResultMethod = 'SCORE_LINE';
                                          _winnerPerspectiveScore = scoreOptions[i];
                                          _score = _canonicalQuickScoreLine;
                                        });
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),

                          if (_isTournamentMatchContext) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: _quickScorePill(
                                    key: const ValueKey('quick_entry_forfeit_injury'),
                                    tokens: tokens,
                                    label: 'Forfeit / Injury',
                                    fontSize: 11,
                                    isSelected: _quickResultMethod == 'FORFEIT_INJURY',
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        _quickResultMethod = 'FORFEIT_INJURY';
                                        _score = _canonicalQuickScoreLine;
                                      });
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _quickScorePill(
                                    key: const ValueKey('quick_entry_walkover'),
                                    tokens: tokens,
                                    label: 'Walkover',
                                    fontSize: 11,
                                    isSelected: _quickResultMethod == 'WALKOVER',
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        _quickResultMethod = 'WALKOVER';
                                        _score = _canonicalQuickScoreLine;
                                      });
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],

                          const SizedBox(height: 10),

                          // 6. Crisp single-line Canonical Red–Blue preview bar
                          Container(
                            key: const ValueKey('quick_entry_canonical_preview'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.recessedSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: tokens.primaryAccent.withValues(alpha: 0.38),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.verified_outlined,
                                  size: 14,
                                  color: tokens.primaryAccent,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _quickResultMethod == 'SCORE_LINE'
                                        ? 'Corner Score (Red–Blue)'
                                        : 'Result Method',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _canonicalQuickScoreLine,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14.5,
                                    color: tokens.primaryAccentLight,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SizedBox(
                    height: 48,
                    width: double.infinity,
                    child: ElevatedButton(
                      key: const ValueKey('quick_entry_submit_btn'),
                      onPressed: _isLoading ? null : _confirmAndSubmitQuickEntry,
                      child: _isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2.2),
                            )
                          : const Text('Submit Official Result'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _quickCornerCard({
    required Key key,
    required ArmSphereThemeTokens tokens,
    required String cornerTitle,
    required Color accentColor,
    required Map<String, dynamic>? athlete,
    required String fallbackLabel,
    required bool isWinner,
    required VoidCallback onTap,
  }) {
    final rawName = athlete?['displayName']?.toString().trim() ?? '';
    final hasAthlete = rawName.isNotEmpty;
    final initial = hasAthlete ? rawName[0].toUpperCase() : '+';

    return Material(
      key: key,
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: isWinner
                ? accentColor.withValues(alpha: 0.14)
                : tokens.recessedSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isWinner
                  ? accentColor
                  : accentColor.withValues(alpha: 0.40),
              width: isWinner ? 1.4 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: accentColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      cornerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.55,
                        color: accentColor,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.qr_code_scanner_rounded,
                    size: 13,
                    color: tokens.textMuted,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  MythicFighterAvatar(
                    imageUrl: athlete?['avatarUrl']?.toString(),
                    initial: initial,
                    size: 28,
                    borderColor: accentColor,
                    borderWidth: 1.1,
                    useDefaultSilhouetteWhenEmpty: hasAthlete,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      hasAthlete ? rawName : fallbackLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12.5,
                        fontWeight: hasAthlete ? FontWeight.w800 : FontWeight.w600,
                        color: hasAthlete ? tokens.textPure : tokens.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickFormatPill({
    required Key key,
    required ArmSphereThemeTokens tokens,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          height: 34,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected
                ? tokens.primaryAccent.withValues(alpha: 0.18)
                : tokens.recessedSurface,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: isSelected ? tokens.primaryAccent : tokens.cardBorder,
              width: isSelected ? 1.3 : 0.9,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: isSelected
                    ? tokens.primaryAccentLight
                    : tokens.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickWinnerSegment({
    required Key key,
    required ArmSphereThemeTokens tokens,
    required String label,
    required Color accentColor,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected
                ? accentColor.withValues(alpha: 0.18)
                : tokens.recessedSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? accentColor : tokens.cardBorder,
              width: isSelected ? 1.35 : 0.95,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isSelected) ...[
                Icon(Icons.check_rounded, size: 15, color: accentColor),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? tokens.textPure : tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickScorePill({
    required Key key,
    required ArmSphereThemeTokens tokens,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    double fontSize = 12.5,
  }) {
    return Material(
      key: key,
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 38,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? tokens.primaryAccent.withValues(alpha: 0.18)
                : tokens.recessedSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? tokens.primaryAccent : tokens.cardBorder,
              width: isSelected ? 1.3 : 0.9,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: fontSize,
                fontWeight: FontWeight.w900,
                color: isSelected
                    ? tokens.primaryAccentLight
                    : tokens.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickPinStepper({
    required ArmSphereThemeTokens tokens,
    required String label,
    required int value,
    required Key valueKey,
    required Key decKey,
    required Key incKey,
    required bool canDecrement,
    required bool canIncrement,
    required Color accentColor,
    required VoidCallback onDecrement,
    required VoidCallback onIncrement,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.recessedSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.cardBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: accentColor,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _stepperMiniButton(
                key: decKey,
                tokens: tokens,
                icon: Icons.remove_rounded,
                enabled: canDecrement,
                onTap: onDecrement,
              ),
              Text(
                '$value',
                key: valueKey,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: tokens.textPure,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              _stepperMiniButton(
                key: incKey,
                tokens: tokens,
                icon: Icons.add_rounded,
                enabled: canIncrement,
                onTap: onIncrement,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stepperMiniButton({
    required Key key,
    required ArmSphereThemeTokens tokens,
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: enabled
                ? tokens.cardSurface
                : tokens.cardSurface.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: enabled
                  ? tokens.primaryAccent.withValues(alpha: 0.55)
                  : tokens.cardBorder.withValues(alpha: 0.45),
            ),
          ),
          child: Icon(
            icon,
            size: 16,
            color: enabled ? tokens.primaryAccentLight : tokens.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _athleteTile({required String label, required Map<String, dynamic>? athlete, required VoidCallback onTap}) {
    final tokens = ArmSphereThemeTokens.of(context);
    return InkWell(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: Icon(Icons.person_search, color: tokens.textSecondary),
        ),
        child: Text(
          athlete?['displayName']?.toString() ?? 'Tap to search athletes',
          style: TextStyle(
            color: athlete == null ? tokens.textMuted : tokens.textPrimary,
            fontWeight: athlete != null ? FontWeight.w600 : FontWeight.normal,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// Bottom-sheet athlete picker backed by roster preload, debounced search, and live QR scanning.
class _AthleteSearchSheet extends ConsumerStatefulWidget {
  final String? excludeId;
  final String cornerLabel;
  final List<Map<String, dynamic>> eventAthletes;

  const _AthleteSearchSheet({
    this.excludeId,
    this.cornerLabel = 'Selected Corner',
    this.eventAthletes = const [],
  });

  @override
  ConsumerState<_AthleteSearchSheet> createState() => _AthleteSearchSheetState();
}

class _AthleteSearchSheetState extends ConsumerState<_AthleteSearchSheet> {
  final _searchController = TextEditingController();
  Timer? _debounceTimer;
  List<Map<String, dynamic>> _baseRoster = [];
  List<Map<String, dynamic>> _results = [];
  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _baseRoster = _dedupeAthletes(widget.eventAthletes);
    _results = _filterLocal('');
    unawaited(_preloadRoster());
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  String _athletePrimaryId(Map<String, dynamic> item) =>
      (item['userId'] ?? item['athleteId'] ?? item['id'] ?? '').toString().trim();

  bool _isExcludedAthlete(Map<String, dynamic> item, {String? candidateUserId}) {
    final exclude = widget.excludeId?.trim() ?? '';
    if (exclude.isEmpty) return false;
    final ids = <String>{
      if (item['id'] != null) item['id'].toString().trim(),
      if (item['userId'] != null) item['userId'].toString().trim(),
      if (item['athleteId'] != null) item['athleteId'].toString().trim(),
      if (candidateUserId != null && candidateUserId.trim().isNotEmpty)
        candidateUserId.trim(),
    };
    return ids.contains(exclude);
  }

  List<Map<String, dynamic>> _dedupeAthletes(List<Map<String, dynamic>> items) {
    final byId = <String, Map<String, dynamic>>{};
    for (final item in items) {
      final key = _athletePrimaryId(item);
      if (key.isEmpty) continue;
      byId.putIfAbsent(key, () => item);
    }
    return byId.values.toList();
  }

  List<Map<String, dynamic>> _filterLocal(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    return _baseRoster.where((item) {
      if (_isExcludedAthlete(item)) return false;
      if (q.isEmpty) return true;
      final name = (item['displayName'] ?? item['fullName'] ?? item['name'] ?? '')
          .toString()
          .toLowerCase();
      final club = (item['clubName'] ?? item['club'] ?? '').toString().toLowerCase();
      final city = (item['city'] ?? item['province'] ?? '').toString().toLowerCase();
      final weight = (item['weightClass'] ?? '').toString().toLowerCase();
      final handle = (item['username'] ?? item['email'] ?? '').toString().toLowerCase();
      return name.contains(q) ||
          club.contains(q) ||
          city.contains(q) ||
          weight.contains(q) ||
          handle.contains(q);
    }).toList();
  }

  Future<void> _preloadRoster() async {
    if (mounted) {
      setState(() {
        _isLoading = _baseRoster.isEmpty;
        _error = null;
      });
    }
    try {
      final repo = ref.read(athleteRepositoryProvider);
      final list = await repo.searchAthletes('');
      if (!mounted) return;
      _baseRoster = _dedupeAthletes(<Map<String, dynamic>>[
        ...widget.eventAthletes,
        ...list,
      ]);
      final currentQuery = _searchController.text.trim();
      setState(() {
        _results = _filterLocal(currentQuery);
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _results = _filterLocal(_searchController.text);
        _isLoading = false;
      });
    }
  }

  void _onQueryChanged(String value) {
    _debounceTimer?.cancel();
    final trimmed = value.trim();
    // Immediately filter preloaded roster from 1+ chars so typing "h" responds instantaneously.
    setState(() {
      _error = null;
      _results = _filterLocal(trimmed);
    });
    if (trimmed.isEmpty) {
      return;
    }
    _debounceTimer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) {
        unawaited(_search(trimmed));
      }
    });
  }

  Future<void> _search([String? explicitQuery]) async {
    final query = (explicitQuery ?? _searchController.text).trim();
    if (query.isEmpty) {
      setState(() {
        _error = null;
        _results = _filterLocal('');
      });
      return;
    }
    final localMatches = _filterLocal(query);
    setState(() {
      _isLoading = localMatches.isEmpty;
      _error = null;
      _results = localMatches;
    });
    try {
      final list = await ref.read(athleteRepositoryProvider).searchAthletes(query);
      if (!mounted) return;
      if (_searchController.text.trim() != query) return;
      if (list.isNotEmpty) {
        _baseRoster = _dedupeAthletes(<Map<String, dynamic>>[
          ..._baseRoster,
          ...list,
        ]);
      }
      final mergedServer = list.where((item) => !_isExcludedAthlete(item)).toList();
      final combined = _dedupeAthletes(<Map<String, dynamic>>[
        ...mergedServer,
        ..._filterLocal(query),
      ]);
      setState(() {
        _results = combined;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (localMatches.isEmpty) {
        setState(() => _error = 'Search failed: $e');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _extractUserIdFromQr(String raw) {
    final clean = raw.trim();
    const prefix = 'ARMSPHERE-ATHLETE-QR:';
    if (clean.toUpperCase().startsWith(prefix)) {
      return clean.substring(prefix.length).trim();
    }
    return clean;
  }

  Future<Map<String, dynamic>?> _resolveAthleteFromQr(String rawQr) async {
    final extractedId = _extractUserIdFromQr(rawQr);
    if (extractedId.isEmpty) return null;
    final lowerTarget = extractedId.toLowerCase();

    for (final candidate in _baseRoster) {
      final ids = <String>{
        if (candidate['id'] != null) candidate['id'].toString().trim().toLowerCase(),
        if (candidate['userId'] != null)
          candidate['userId'].toString().trim().toLowerCase(),
        if (candidate['athleteId'] != null)
          candidate['athleteId'].toString().trim().toLowerCase(),
      };
      if (ids.contains(lowerTarget)) {
        return candidate;
      }
    }

    try {
      final repo = ref.read(athleteRepositoryProvider);
      try {
        final profile = await repo.getProfile(extractedId);
        if (profile.isNotEmpty) {
          return profile;
        }
      } catch (_) {}
      final matches = await repo.searchAthletes(extractedId);
      for (final candidate in matches) {
        final ids = <String>{
          if (candidate['id'] != null)
            candidate['id'].toString().trim().toLowerCase(),
          if (candidate['userId'] != null)
            candidate['userId'].toString().trim().toLowerCase(),
          if (candidate['athleteId'] != null)
            candidate['athleteId'].toString().trim().toLowerCase(),
        };
        if (ids.contains(lowerTarget)) {
          return candidate;
        }
      }
      if (matches.length == 1) {
        return matches.first;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _openQrScanner() async {
    HapticFeedback.lightImpact();
    CrystalModalSheet.unfocusActiveInput(context);
    final scannedAthlete = await showArmSphereQrScanner<Map<String, dynamic>>(
      context: context,
      title: 'Scan ${widget.cornerLabel} QR',
      subtitle: "Align the athlete's permanent Profile QR to fill ${widget.cornerLabel}",
      manualHint: 'ARMSPHERE-ATHLETE-QR:... or User ID',
      manualButtonLabel: 'Assign Athlete',
      searchableAthletes: _baseRoster,
      onValidate: (raw) async {
        final clean = raw.trim();
        if (clean.isEmpty) {
          return const QrScanValidationResult<Map<String, dynamic>>.invalid(
            'Scan or enter a valid Athlete Profile QR code.',
          );
        }
        final extractedId = _extractUserIdFromQr(clean);
        if (extractedId.isEmpty) {
          return const QrScanValidationResult<Map<String, dynamic>>.invalid(
            'Invalid ArmSphere athlete QR payload.',
          );
        }
        if (widget.excludeId != null &&
            widget.excludeId!.trim().isNotEmpty &&
            widget.excludeId!.trim().toLowerCase() == extractedId.toLowerCase()) {
          return const QrScanValidationResult<Map<String, dynamic>>.invalid(
            'This athlete is already assigned to the opposite corner.',
          );
        }
        final resolved = await _resolveAthleteFromQr(clean);
        if (resolved == null) {
          return const QrScanValidationResult<Map<String, dynamic>>.invalid(
            'No matching ArmSphere athlete found for that QR pass.',
          );
        }
        if (_isExcludedAthlete(resolved, candidateUserId: extractedId)) {
          return const QrScanValidationResult<Map<String, dynamic>>.invalid(
            'This athlete is already assigned to the opposite corner.',
          );
        }
        return QrScanValidationResult<Map<String, dynamic>>.valid(resolved);
      },
    );
    if (scannedAthlete != null && mounted) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(scannedAthlete);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return CrystalModalSheet(
      title: 'SELECT TABLE COMPETITOR',
      subtitle: 'Assign ${widget.cornerLabel} • Search or Scan Athlete QR',
      headerIcon: Icons.person_search_rounded,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.55,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    autofocus: true,
                    onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
                    onChanged: _onQueryChanged,
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Search athletes by name',
                      prefixIcon: Icons.search_rounded,
                      tokens: tokens,
                    ).copyWith(
                      suffixIcon: IconButton(
                        icon: Icon(Icons.arrow_forward_rounded, color: tokens.primaryAccent),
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
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Scan Athlete QR Code',
                  child: Material(
                    color: tokens.primaryAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      key: const ValueKey('scorepad_competitor_qr_scan_btn'),
                      onTap: _openQrScanner,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.65),
                            width: 1.2,
                          ),
                        ),
                        child: Icon(
                          Icons.qr_code_scanner_rounded,
                          color: tokens.primaryAccent,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: TextStyle(color: tokens.combatCrimson, fontSize: 12)),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : (_results.isEmpty && _error == null)
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _searchController.text.trim().isNotEmpty
                                  ? 'No athletes matched your search. Try a different name or scan their QR.'
                                  : 'No athletes loaded yet. Type a name or scan an Athlete QR.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: tokens.textSecondary, fontSize: 13),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: AppTheme.space8),
                          itemCount: _results.length,
                          separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space8),
                          itemBuilder: (context, index) {
                          final item = _results[index];
                          if (_isExcludedAthlete(item)) return const SizedBox.shrink();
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
                                  MythicFighterAvatar(
                                    imageUrl: (item['avatarUrl'] ??
                                            item['profileImageUrl'] ??
                                            item['photoUrl'])
                                        ?.toString(),
                                    initial: (item['displayName']?.toString() ?? 'A')
                                            .trim()
                                            .isNotEmpty
                                        ? item['displayName']
                                            .toString()
                                            .trim()
                                            .substring(0, 1)
                                            .toUpperCase()
                                        : 'A',
                                    size: 40,
                                    borderColor: tokens.primaryAccent,
                                  ),
                                  const SizedBox(width: AppTheme.space12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item['displayName']?.toString() ?? '',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: tokens.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: AppTheme.space2),
                                        Text(
                                          [
                                            item['weightClass']?.toString(),
                                            item['province']?.toString(),
                                          ].where((p) => p != null && p.isNotEmpty).join(' • '),
                                          style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(Icons.add_circle_outline, color: tokens.primaryAccent),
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
  String? _error;

  Future<void> _search() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final repo = ref.read(athleteRepositoryProvider);
      final list = await repo.searchAthletes(query);
      if (mounted) {
        setState(() {
          _results = list;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not load athlete search results.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _showEligibilityDossier(Map<String, dynamic> item) async {
    HapticFeedback.lightImpact();
    FocusManager.instance.primaryFocus?.unfocus();
    final displayName =
        (item['displayName'] ?? item['fullName'] ?? 'Athlete').toString().trim();
    final athleteId =
        (item['id'] ?? item['athleteId'] ?? item['userId'] ?? '').toString().trim();
    final avatarUrl = (item['avatarUrl'] ?? item['profileImageUrl'] ?? item['photoUrl'])
        ?.toString();
    final weightClass = item['weightClass']?.toString().trim();
    final province = item['province']?.toString().trim();
    final rightElo = item['rightArmElo']?.toString();
    final leftElo = item['leftArmElo']?.toString();
    final isVerified = item['isVerified'] == true ||
        item['identityVerified'] == true ||
        item['verificationStatus']?.toString().toUpperCase() == 'VERIFIED';

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final tokens = ArmSphereThemeTokens.of(sheetCtx);
        return CrystalModalSheet(
          title: 'ELIGIBILITY DOSSIER',
          subtitle: 'Roster Identity & Sanctioned Standing',
          headerIcon: Icons.badge_outlined,
          accentColor: isVerified ? tokens.semanticEmerald : tokens.primaryAccent,
          primaryActionLabel: athleteId.isNotEmpty ? 'View Athlete Profile' : null,
          primaryActionIcon: Icons.open_in_new_rounded,
          onPrimaryAction: athleteId.isNotEmpty
              ? () {
                  Navigator.of(sheetCtx).pop();
                  context.push('/athlete/$athleteId');
                }
              : null,
          secondaryActionLabel: 'Close',
          onSecondaryAction: () => Navigator.of(sheetCtx).pop(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  MythicFighterAvatar(
                    imageUrl: avatarUrl,
                    initial: displayName.isNotEmpty
                        ? displayName.substring(0, 1).toUpperCase()
                        : 'A',
                    size: 52,
                    borderColor: isVerified
                        ? tokens.semanticEmerald
                        : tokens.primaryAccent,
                  ),
                  const SizedBox(width: AppTheme.space12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName.isNotEmpty ? displayName : 'Athlete',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: tokens.textPure,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (weightClass != null && weightClass.isNotEmpty) weightClass,
                            if (province != null && province.isNotEmpty) province,
                          ].join(' • '),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  isVerified
                      ? const StatusChip.success(label: 'VERIFIED')
                      : const StatusChip.warning(label: 'UNVERIFIED'),
                ],
              ),
              const SizedBox(height: AppTheme.space16),
              Container(
                padding: const EdgeInsets.all(AppTheme.space12),
                decoration: BoxDecoration(
                  color: tokens.recessedSurface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                  border: Border.all(color: tokens.cardBorder),
                ),
                child: Column(
                  children: [
                    if (rightElo != null || leftElo != null) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'ELO Rating (R / L)',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                            ),
                          ),
                          Text(
                            '${rightElo ?? '—'} R  •  ${leftElo ?? '—'} L',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                              color: tokens.primaryAccent,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Table Roster ID',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.textSecondary,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            athleteId.isNotEmpty ? athleteId : 'Not Issued',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontMono,
                              fontSize: 11.5,
                              color: tokens.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.refereeTable,
      backdropMode: MythicBackdropMode.ambient,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Search Athletes',
        actions: [CrystalHomeButton()],
      ),
      body: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTheme.space16,
          10,
          AppTheme.space16,
          MediaQuery.paddingOf(context).bottom + 16,
        ),
        child: Column(
          children: [
            const SizedBox(height: AppTheme.space8),
            TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              decoration: InputDecoration(
                labelText: 'Enter Ring / Real Name',
                suffixIcon: IconButton(
                  icon: Icon(Icons.search, color: tokens.primaryAccent),
                  onPressed: _search,
                ),
              ),
              onSubmitted: (_) => _search(),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppTheme.space10),
              Text(
                _error!,
                style: TextStyle(color: tokens.combatCrimson, fontSize: 12.5),
              ),
            ],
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
                          _searchController.text.trim().isEmpty
                              ? 'Enter athlete name to verify roster eligibility.'
                              : 'No matching athletes found.',
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      )
                    : CrystalVaporDissolve(
                        bottomMargin: 8.0,
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 120),
                          itemCount: _results.length,
                          separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space10),
                          itemBuilder: (context, index) {
                            final item = _results[index];
                            final displayName =
                                (item['displayName'] ?? item['fullName'] ?? '').toString().trim();
                            final weightClass = item['weightClass']?.toString();
                            final province = item['province']?.toString();
                            final avatarUrl = (item['avatarUrl'] ??
                                    item['profileImageUrl'] ??
                                    item['photoUrl'])
                                ?.toString();
                            final isVerified = item['isVerified'] == true ||
                                item['identityVerified'] == true ||
                                item['verificationStatus']?.toString().toUpperCase() ==
                                    'VERIFIED';
                            final subtitleParts = [
                              if (weightClass != null && weightClass.isNotEmpty) weightClass,
                              if (province != null && province.isNotEmpty) province,
                              if (isVerified) 'Verified',
                            ];

                            return RepaintBoundary(
                              child: ElevatedActionCard(
                                slashVariant: CrystalSlashVariant.sequentialRow(index),
                                onTap: () => _showEligibilityDossier(item),
                                padding: const EdgeInsets.all(AppTheme.space14),
                                child: Row(
                                  children: [
                                    MythicFighterAvatar(
                                      imageUrl: avatarUrl,
                                      initial: displayName.isNotEmpty
                                          ? displayName.substring(0, 1).toUpperCase()
                                          : 'A',
                                      size: 42,
                                      borderColor: isVerified
                                          ? tokens.semanticEmerald.withValues(alpha: 0.75)
                                          : tokens.primaryAccent.withValues(alpha: 0.55),
                                      borderWidth: 1.2,
                                    ),
                                    const SizedBox(width: AppTheme.space14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                              color: tokens.textPrimary,
                                            ),
                                          ),
                                          if (subtitleParts.isNotEmpty) ...[
                                            const SizedBox(height: AppTheme.space4),
                                            Text(
                                              subtitleParts.join(' • '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: tokens.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    Icon(Icons.chevron_right, color: tokens.textMuted),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
          ],
        ),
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
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final tokens = ArmSphereThemeTokens.of(ctx);
        return CrystalModalSheet(
          title: 'Direct Evidence Protocol',
          subtitle: 'Sanctioned Storage & Dispute Tiers',
          headerIcon: Icons.policy_outlined,
          accentColor: tokens.primaryAccent,
          primaryActionLabel: 'Understood',
          onPrimaryAction: () => Navigator.of(ctx).pop(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(AppTheme.space12),
                decoration: BoxDecoration(
                  color: tokens.recessedSurface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                  border: Border.all(
                    color: tokens.semanticEmerald.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.description_outlined,
                      size: 18,
                      color: tokens.semanticEmerald,
                    ),
                    const SizedBox(width: AppTheme.space10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Supported: Scorepad & Document Proof',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Attach photo/PDF scorepad logs directly inside an active match dispute submission.',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTheme.space10),
              Container(
                padding: const EdgeInsets.all(AppTheme.space12),
                decoration: BoxDecoration(
                  color: tokens.recessedSurface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                  border: Border.all(
                    color: tokens.combatCrimson.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.videocam_off_outlined,
                      size: 18,
                      color: tokens.combatCrimson,
                    ),
                    const SizedBox(width: AppTheme.space10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Restricted: Match Video Ingest',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'High-bandwidth video upload is enabled only for sanctioned head tables and broadcast feeds.',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.refereeTable,
      backdropMode: MythicBackdropMode.ambient,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Evidence Upload',
        actions: [CrystalHomeButton()],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: MediaQuery.paddingOf(context).bottom + 8.0,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppTheme.space24,
            10,
            AppTheme.space24,
            MediaQuery.paddingOf(context).bottom + 36,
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
                      padding: const EdgeInsets.all(AppTheme.space16),
                      decoration: BoxDecoration(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: tokens.combatCrimson.withValues(alpha: 0.55),
                          width: 1.0,
                        ),
                      ),
                      child: Icon(
                        Icons.videocam_off_outlined,
                        size: 42,
                        color: tokens.combatCrimson,
                      ),
                    ),
                    const SizedBox(height: AppTheme.space16),
                    Text(
                      'Video Evidence Upload',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppTheme.space8),
                    Text(
                      'Match video ingest is restricted to head tables. Attach document or scorepad proof inside match disputes.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: tokens.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: AppTheme.space20),
                    CrystalActionButton(
                      label: 'Storage Policy & Protocol',
                      icon: Icons.info_outline,
                      isPrimary: false,
                      fullWidth: true,
                      onTap: () => _explainUnsupported(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
