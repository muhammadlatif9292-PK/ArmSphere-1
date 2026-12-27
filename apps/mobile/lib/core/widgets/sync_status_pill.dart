import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/dependency_providers.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';
import 'crystal_modal_sheet.dart';

/// Auto-hiding offline sync status pill with interactive review sheet.
///
/// Stays completely invisible (`SizedBox.shrink()`) when the offline outbox is
/// empty and idle. Surfaces pending offline edits, server rejections/conflicts
/// (never silently dropped!), and brief `Synced` confirmations. Tapping the pill
/// opens a review sheet where the user can inspect each error and choose
/// **Retry**, **Retry All**, or **Discard**.
class SyncStatusPill extends ConsumerStatefulWidget {
  final EdgeInsetsGeometry margin;

  const SyncStatusPill({
    super.key,
    this.margin = EdgeInsets.zero,
  });

  @override
  ConsumerState<SyncStatusPill> createState() => _SyncStatusPillState();
}

enum _SyncPillMode { hidden, pending, justSynced, failed, conflict }

class _SyncStatusPillState extends ConsumerState<SyncStatusPill> {
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _hideTimer;
  _SyncPillMode _mode = _SyncPillMode.hidden;
  int _pendingCount = 0;
  int _failedCount = 0;
  int _conflictCount = 0;

  @override
  void initState() {
    super.initState();
    _refreshFromQueue();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _attachStream();
    });
  }

  void _attachStream() {
    try {
      final manager = ref.read(offlineSyncManagerProvider);
      _sub?.cancel();
      _sub = manager.syncEvents.listen((event) {
        if (!mounted) return;
        final kind = event['event']?.toString().toUpperCase() ?? '';
        final items = _safeQueueItems();
        _updateCountsFrom(items);
        if (_failedCount > 0) {
          _hideTimer?.cancel();
          setState(() => _mode = _SyncPillMode.failed);
          return;
        }
        if (_conflictCount > 0 || kind == 'CONFLICT') {
          _hideTimer?.cancel();
          setState(() => _mode = _SyncPillMode.conflict);
          return;
        }
        if (_pendingCount > 0) {
          _hideTimer?.cancel();
          setState(() => _mode = _SyncPillMode.pending);
          return;
        }
        if (kind == 'SYNCED') {
          _hideTimer?.cancel();
          setState(() => _mode = _SyncPillMode.justSynced);
          _hideTimer = Timer(const Duration(milliseconds: 2200), () {
            if (!mounted) return;
            setState(() => _mode = _SyncPillMode.hidden);
          });
          return;
        }
        setState(() => _mode = _SyncPillMode.hidden);
      });
    } catch (_) {}
  }

  List<Map<String, dynamic>> _safeQueueItems() {
    try {
      return ref.read(offlineSyncManagerProvider).visibleQueueItems();
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  void _updateCountsFrom(List<Map<String, dynamic>> items) {
    int pending = 0;
    int failed = 0;
    int conflict = 0;
    for (final item in items) {
      final status = item['status']?.toString() ?? 'PENDING';
      if (status == 'FAILED_NEEDS_ATTENTION') {
        failed++;
      } else if (status == 'CONFLICT_NEEDS_REVIEW') {
        conflict++;
      } else {
        pending++;
      }
    }
    _pendingCount = pending;
    _failedCount = failed;
    _conflictCount = conflict;
  }

  void _refreshFromQueue() {
    _updateCountsFrom(_safeQueueItems());
    if (_failedCount > 0) {
      _mode = _SyncPillMode.failed;
    } else if (_conflictCount > 0) {
      _mode = _SyncPillMode.conflict;
    } else if (_pendingCount > 0) {
      _mode = _SyncPillMode.pending;
    } else if (_mode != _SyncPillMode.justSynced) {
      _mode = _SyncPillMode.hidden;
    }
  }

  String _humanLabelForAction(String actionType) {
    switch (actionType.toUpperCase()) {
      case 'UPDATE_ORGANIZATION_PROFILE':
        return 'Organization Profile Edit';
      case 'UPDATE_BIOMETRICS':
        return 'Biometrics Update';
      case 'SAVE_TOURNAMENT_DRAFT':
        return 'Tournament Draft';
      case 'UPDATE_RELEASED_TOURNAMENT':
        return 'Tournament Update';
      case 'RELEASE_TOURNAMENT':
        return 'Tournament Release';
      case 'SUBMIT_REFEREE_MATCH_RESULT':
      case 'SUBMIT_MATCH':
      case 'MATCH_SUBMISSION':
        return 'Match Result';
      default:
        return actionType
            .toLowerCase()
            .split('_')
            .where((w) => w.isNotEmpty)
            .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
            .join(' ');
    }
  }

  Future<void> _openReviewSheet() async {
    HapticFeedback.selectionClick();
    await CrystalModalSheet.show<void>(
      context: context,
      title: 'OFFLINE SYNC QUEUE',
      subtitle: 'Pending, rejected, or conflicted changes',
      icon: Icons.cloud_sync_rounded,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final tokens = ArmSphereThemeTokens.of(ctx);
            final items = _safeQueueItems();
            if (items.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'All changes are synced.',
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 13.5,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in items) ...[
                  Builder(
                    builder: (_) {
                      final id = item['id']?.toString() ?? '';
                      final status = item['status']?.toString() ?? 'PENDING';
                      final isFailed = status == 'FAILED_NEEDS_ATTENTION';
                      final isConflict = status == 'CONFLICT_NEEDS_REVIEW';
                      final color = isFailed || isConflict
                          ? tokens.combatCrimson
                          : tokens.primaryAccentLight;
                      final reason = item['lastError']?.toString() ??
                          (item['conflictPayload'] is Map
                              ? item['conflictPayload']['message']?.toString()
                              : null) ??
                          (isConflict
                              ? 'Server conflict — tap Retry or Discard.'
                              : 'Waiting for internet connection.');
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: tokens.recessedSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: color.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  isFailed || isConflict
                                      ? Icons.warning_amber_rounded
                                      : Icons.schedule_rounded,
                                  size: 16,
                                  color: color,
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    _humanLabelForAction(
                                      item['actionType']?.toString() ?? '',
                                    ),
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              reason,
                              style: TextStyle(
                                fontFamily: AppTheme.fontBody,
                                fontSize: 11.5,
                                height: 1.35,
                                color: tokens.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                TextButton(
                                  onPressed: () async {
                                    try {
                                      await ref
                                          .read(offlineSyncManagerProvider)
                                          .discardItem(id);
                                    } catch (_) {}
                                    if (mounted) {
                                      setState(_refreshFromQueue);
                                    }
                                    setSheetState(() {});
                                  },
                                  child: Text(
                                    'Discard',
                                    style: TextStyle(
                                      color: tokens.combatCrimson,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: tokens.primaryAccentLight,
                                    side: BorderSide(
                                      color: tokens.primaryAccent
                                          .withValues(alpha: 0.6),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () async {
                                    try {
                                      await ref
                                          .read(offlineSyncManagerProvider)
                                          .retryItem(id);
                                    } catch (_) {}
                                    if (mounted) {
                                      setState(_refreshFromQueue);
                                    }
                                    setSheetState(() {});
                                  },
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                if (items.any(
                  (e) => e['status']?.toString() == 'FAILED_NEEDS_ATTENTION',
                ))
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent,
                      foregroundColor: const Color(0xFF100C07),
                    ),
                    onPressed: () async {
                      try {
                        await ref
                            .read(offlineSyncManagerProvider)
                            .retryAllFailed();
                      } catch (_) {}
                      if (mounted) {
                        setState(_refreshFromQueue);
                      }
                      setSheetState(() {});
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Retry All Failed'),
                  ),
              ],
            );
          },
        );
      },
    );
    if (mounted) {
      setState(_refreshFromQueue);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final duration = ReducedMotion.duration(
      context,
      const Duration(milliseconds: 220),
    );

    final bool visible = _mode != _SyncPillMode.hidden;
    final Color accent = switch (_mode) {
      _SyncPillMode.justSynced => tokens.semanticEmerald,
      _SyncPillMode.failed || _SyncPillMode.conflict => tokens.combatCrimson,
      _ => tokens.primaryAccentLight,
    };
    final IconData icon = switch (_mode) {
      _SyncPillMode.justSynced => Icons.check_circle_rounded,
      _SyncPillMode.failed || _SyncPillMode.conflict =>
        Icons.warning_amber_rounded,
      _ => Icons.cloud_upload_outlined,
    };
    final String label = switch (_mode) {
      _SyncPillMode.justSynced => 'Synced',
      _SyncPillMode.failed =>
        _failedCount == 1 ? '1 failed — review' : '$_failedCount failed — review',
      _SyncPillMode.conflict => 'Sync needs review',
      _SyncPillMode.pending => _pendingCount == 1
          ? '1 queued offline'
          : '$_pendingCount queued offline',
      _SyncPillMode.hidden => '',
    };

    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: !visible
          ? const SizedBox.shrink(key: ValueKey<String>('sync_pill_hidden'))
          : Padding(
              key: ValueKey<String>(
                'sync_pill_${_mode.name}_${_pendingCount}_${_failedCount}_$_conflictCount',
              ),
              padding: widget.margin,
              child: GestureDetector(
                onTap: _openReviewSheet,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color: tokens.denseCardSurface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.62),
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 13.5, color: accent),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.25,
                          color: tokens.textPure,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
