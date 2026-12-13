import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/arena_backdrop_scrim.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_toast.dart';

/// Domain 8 / Stage 6 Convergence: Notifications List Screen
///
/// Implements Real-time Athlete & Tournament Alert Center:
/// - Pulls alerts from GET /communication/notifications with mark-as-read and mark-all-as-read actions.
/// - Unbundled notification tiles with category iconography, priority pills, and monospace tabular timestamps.
/// - Eradication of nested `GlassCard` inside `ListView` in compliance with Audit Rule Item 2.2.
/// - Full `RepaintBoundary` raster isolation for smooth 60fps scrolling.
class NotificationsListScreen extends ConsumerStatefulWidget {
  const NotificationsListScreen({super.key});

  @override
  ConsumerState<NotificationsListScreen> createState() =>
      _NotificationsListScreenState();
}

class _NotificationsListScreenState
    extends ConsumerState<NotificationsListScreen> {
  bool _markingAll = false;

  Future<void> _openNotification(Map<String, dynamic> n) async {
    HapticFeedback.lightImpact();
    final unread = n['status']?.toString().toUpperCase() == 'UNREAD';
    if (unread && n['id'] != null) {
      try {
        await ref.read(notificationProvider.notifier).markAsRead(n['id'].toString());
      } catch (_) {
        // markAsRead enqueues offline; do not block navigation on failure.
      }
    }
    if (!mounted) return;

    final router = GoRouter.maybeOf(context);
    if (router == null) return;

    final category = (n['category'] ?? '').toString().trim().toUpperCase();
    final metadata = n['metadata'] is Map
        ? Map<String, dynamic>.from(n['metadata'] as Map)
        : const <String, dynamic>{};

    final challengeId = (metadata['challengeId'] ?? n['challengeId'])?.toString().trim() ?? '';
    final targetRole = metadata['role']?.toString().trim().toUpperCase() ?? '';
    final teamId = (metadata['teamId'] ?? n['teamId'])?.toString().trim() ?? '';
    final eventId =
        (metadata['eventId'] ?? metadata['tournamentId'] ?? n['eventId'])?.toString().trim() ?? '';
    final matchId = (metadata['matchId'] ?? n['matchId'])?.toString().trim() ?? '';

    final authState = ref.read(authProvider);
    final activeRole = (authState.activeRole ?? authState.userProfile?['role'] ?? '')
        .toString()
        .toUpperCase();
    final hasRefereeAccess = activeRole == 'REFEREE' ||
        authState.verifiedRoles.any((r) => r.toUpperCase() == 'REFEREE');

    if (category == 'REFEREE_ASSIGNMENT' || targetRole == 'REFEREE') {
      if (hasRefereeAccess) {
        router.push('/referee/dashboard');
        return;
      }
      if (challengeId.isNotEmpty) {
        router.push('/team-challenges/$challengeId');
        return;
      }
    }

    if (challengeId.isNotEmpty) {
      router.push('/team-challenges/$challengeId');
      return;
    }

    if (category == 'TEAM_CHALLENGE' || category == 'CLUB_WAR') {
      if (teamId.isNotEmpty) {
        router.push('/teams/$teamId');
        return;
      }
    }

    if (category == 'VERIFICATION' ||
        category == 'IDENTITY_VERIFICATION' ||
        category == 'PHONE_VERIFICATION') {
      router.push('/verification');
      return;
    }

    // Prioritize Official Bout Dossier whenever a notification references a specific
    // match (e.g. MATCH, MATCH_RESULT, RESULT, ELO, RANKING, DISPUTE alerts that
    // may also carry teamId or eventId metadata).
    if (matchId.isNotEmpty) {
      router.push('/matches/$matchId');
      return;
    }

    if (teamId.isNotEmpty) {
      router.push('/teams/$teamId');
      return;
    }

    if (eventId.isNotEmpty) {
      router.push('/tournament/$eventId');
      return;
    }
  }

  Future<void> _markAllRead() async {
    if (_markingAll) return;
    HapticFeedback.lightImpact();
    setState(() => _markingAll = true);
    try {
      final repo = ref.read(notificationRepositoryProvider);
      await repo.markAllAsRead();
      ref.invalidate(notificationProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('All alerts marked as read'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Could not mark all as read: $e'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }

  ({Color color, String label, IconData icon}) _semanticStyleForNotification(
    Map<String, dynamic> n,
  ) {
    final category = (n['category'] ?? '').toString().trim().toUpperCase();
    final priority = (n['priority'] ?? '').toString().trim().toUpperCase();
    switch (category) {
      case 'MATCH':
      case 'RESULT':
      case 'MATCH_RESULT':
      case 'ELO':
      case 'RANKING':
        return (
          color: AppTheme.goldPrimary,
          label: category == 'ELO' || category == 'RANKING' ? 'ELO UPDATE' : 'MATCH RESULT',
          icon: category == 'ELO' || category == 'RANKING'
              ? Icons.trending_up_rounded
              : Icons.sports_kabaddi_rounded,
        );
      case 'TOURNAMENT':
      case 'EVENT':
      case 'REGISTRATION':
        return (
          color: AppTheme.cyan,
          label: 'TOURNAMENT',
          icon: Icons.emoji_events_outlined,
        );
      case 'VERIFICATION':
      case 'WEIGH_IN':
      case 'APPROVED':
        return (
          color: AppTheme.emerald,
          label: 'VERIFICATION',
          icon: Icons.verified_outlined,
        );
      case 'TEAM_CHALLENGE':
      case 'CLUB_WAR':
        return (
          color: AppTheme.goldPrimary,
          label: 'TEAM CHALLENGE',
          icon: Icons.shield_rounded,
        );
      case 'REFEREE_ASSIGNMENT':
        return (
          color: AppTheme.cyan,
          label: 'OFFICIATING',
          icon: Icons.sports_score_rounded,
        );
      case 'DISPUTE':
      case 'ALERT':
      case 'URGENT':
        return (
          color: AppTheme.crimson,
          label: category == 'DISPUTE' ? 'DISPUTE' : 'URGENT ALERT',
          icon: Icons.gpp_maybe_outlined,
        );
      default:
        if (priority == 'URGENT') {
          return (
            color: AppTheme.crimson,
            label: 'ACTION REQUIRED',
            icon: Icons.priority_high_rounded,
          );
        }
        return (
          color: AppTheme.textSecondary,
          label: 'FEDERATION',
          icon: Icons.notifications_none_rounded,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final notificationsAsync = ref.watch(notificationProvider);

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      appBar: AppBar(
        backgroundColor: AppTheme.voidBackground,
        elevation: 0,
        flexibleSpace: const CrystalHeaderStageBar(
          domain: ArmSphereStageDomain.community,
        ),
        leading: const CrystalBackButton(),
        title: const Text(
          'Notifications',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPrimary,
          ),
        ),
        actions: [
          if (_markingAll)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.goldPrimary,
                  ),
                ),
              ),
            )
          else
            CrystalHeaderActionPill(
              label: 'Mark all read',
              icon: Icons.done_all_rounded,
              onTap: _markAllRead,
            ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.community),
          ),
          const Positioned.fill(child: ArenaBackdropScrim()),
          notificationsAsync.when(
        loading: () => const CrystalScreenLoadingView(
          itemCount: 5,
          cardHeight: 88,
        ),
        error: (error, _) => AppEmptyState(
          icon: Icons.error_outline,
          title: 'Could not load notifications',
          subtitle: error.toString(),
          ctaLabel: 'Retry',
          onCtaTap: () => ref.invalidate(notificationProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const AppEmptyState(
              icon: Icons.notifications_off_outlined,
              title: 'No notifications',
              subtitle: 'Match calls, weigh-in clearances, and federation circulars will appear here.',
            );
          }
          return RefreshIndicator(
            color: AppTheme.goldPrimary,
            backgroundColor: AppTheme.cardSurface,
            onRefresh: () async => ref.invalidate(notificationProvider),
            child: ListView.separated(
              key: const ValueKey<String>('notifications_list_view'),
              padding: EdgeInsets.fromLTRB(
                AppTheme.space16,
                AppTheme.space16,
                AppTheme.space16,
                MainShellScope.isInsideShell(context)
                    ? MainShellScope.bottomClearance(context, additionalPadding: 36)
                    : kFloatingDockTotalHeight + MediaQuery.paddingOf(context).bottom + 36,
              ),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space12),
              itemBuilder: (context, index) {
                final n = items[index];
                final unread = n['status']?.toString().toUpperCase() == 'UNREAD' ||
                    (n['isRead'] == false);
                final sem = _semanticStyleForNotification(n);
                final rawDate = n['createdAt']?.toString() ?? '';
                final dateFormatted = rawDate.contains('T')
                    ? rawDate.split('T').first
                    : rawDate;

                return Opacity(
                  opacity: unread ? 1.0 : 0.72,
                  child: RepaintBoundary(
                    child: ElevatedActionCard(
                      padding: const EdgeInsets.fromLTRB(0, 14, 14, 14),
                      borderColor: unread
                          ? sem.color.withValues(alpha: 0.45)
                          : AppTheme.border,
                      onTap: () => _openNotification(n),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Semantic 2.5px Left Accent Bar (WO-09: replaces blanket crimson HIGH pills)
                            Container(
                              width: 3,
                              margin: const EdgeInsets.only(right: 12),
                              decoration: BoxDecoration(
                                color: sem.color,
                                borderRadius: const BorderRadius.horizontal(
                                  right: Radius.circular(3),
                                ),
                              ),
                            ),
                            // Category Icon Avatar
                            Align(
                              alignment: Alignment.topCenter,
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: sem.color.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: sem.color.withValues(alpha: 0.50),
                                    width: 1.0,
                                  ),
                                ),
                                child: Icon(
                                  sem.icon,
                                  color: sem.color,
                                  size: 19,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppTheme.space12),
                            // Content Column
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          n['title']?.toString() ?? 'Alert',
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontWeight: unread ? FontWeight.bold : FontWeight.w600,
                                            fontSize: 14,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (unread)
                                        Container(
                                          width: 8,
                                          height: 8,
                                          margin: const EdgeInsets.only(left: 6),
                                          decoration: BoxDecoration(
                                            color: sem.color,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    n['content']?.toString() ?? '',
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.4,
                                      color: unread ? AppTheme.textPrimary : AppTheme.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        sem.label,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.7,
                                          color: sem.color,
                                        ),
                                      ),
                                      if (dateFormatted.isNotEmpty)
                                        Text(
                                          dateFormatted,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.textMuted,
                                            fontFeatures: [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
        ],
      ),
    );
  }
}
