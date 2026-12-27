import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/dependency_providers.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// Auto-hiding offline sync status pill.
///
/// Stays completely invisible (`SizedBox.shrink()`) when the offline outbox is
/// empty and idle. Appears smoothly only when actions are queued offline,
/// actively replaying, awaiting conflict review, or just completed syncing
/// (briefly flashing a check before sliding away).
class SyncStatusPill extends ConsumerStatefulWidget {
  final EdgeInsetsGeometry margin;

  const SyncStatusPill({
    super.key,
    this.margin = EdgeInsets.zero,
  });

  @override
  ConsumerState<SyncStatusPill> createState() => _SyncStatusPillState();
}

enum _SyncPillMode { hidden, pending, justSynced, conflict }

class _SyncStatusPillState extends ConsumerState<SyncStatusPill> {
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _hideTimer;
  _SyncPillMode _mode = _SyncPillMode.hidden;
  int _pendingCount = 0;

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
        final remaining = _safeQueueCount();
        if (kind == 'CONFLICT') {
          _hideTimer?.cancel();
          setState(() {
            _pendingCount = remaining;
            _mode = _SyncPillMode.conflict;
          });
          return;
        }
        if (remaining > 0) {
          _hideTimer?.cancel();
          setState(() {
            _pendingCount = remaining;
            _mode = _SyncPillMode.pending;
          });
          return;
        }
        if (kind == 'SYNCED') {
          _hideTimer?.cancel();
          setState(() {
            _pendingCount = 0;
            _mode = _SyncPillMode.justSynced;
          });
          _hideTimer = Timer(const Duration(milliseconds: 2200), () {
            if (!mounted) return;
            setState(() => _mode = _SyncPillMode.hidden);
          });
        }
      });
    } catch (_) {}
  }

  int _safeQueueCount() {
    try {
      final items = ref.read(hiveStorageProvider).getQueueItems();
      return items.length;
    } catch (_) {
      return 0;
    }
  }

  void _refreshFromQueue() {
    final count = _safeQueueCount();
    _pendingCount = count;
    if (count > 0) {
      _mode = _SyncPillMode.pending;
    } else if (_mode == _SyncPillMode.pending) {
      _mode = _SyncPillMode.hidden;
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
      _SyncPillMode.conflict => tokens.combatCrimson,
      _ => tokens.primaryAccentLight,
    };
    final IconData icon = switch (_mode) {
      _SyncPillMode.justSynced => Icons.check_circle_rounded,
      _SyncPillMode.conflict => Icons.warning_amber_rounded,
      _ => Icons.cloud_upload_outlined,
    };
    final String label = switch (_mode) {
      _SyncPillMode.justSynced => 'Synced',
      _SyncPillMode.conflict => 'Sync needs review',
      _SyncPillMode.pending =>
        _pendingCount == 1 ? '1 change queued offline' : '$_pendingCount changes queued offline',
      _SyncPillMode.hidden => '',
    };

    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: !visible
          ? const SizedBox.shrink(key: ValueKey<String>('sync_pill_hidden'))
          : Padding(
              key: ValueKey<String>('sync_pill_${_mode.name}_$_pendingCount'),
              padding: widget.margin,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: tokens.denseCardSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.58),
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
    );
  }
}
