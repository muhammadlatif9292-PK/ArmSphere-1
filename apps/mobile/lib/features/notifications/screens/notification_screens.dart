import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/motion/armsphere_motion.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../auth/providers/auth_provider.dart';
import '../../match/widgets/peer_match_confirmation_sheet.dart';

/// Semantic tone classification for an Athlete notification strictly derived
/// from backend category/type enum fields (never body-text heuristics and never
/// blanket crimson HIGH pills).
enum NotificationSemanticTone {
  gold,
  emerald,
  slate,
  crimson,
}

@immutable
class NotificationSemanticStyle {
  final NotificationSemanticTone tone;
  final Color color;
  final String label;
  final IconData icon;

  const NotificationSemanticStyle({
    required this.tone,
    required this.color,
    required this.label,
    required this.icon,
  });
}

/// Resolves semantic alert color, icon, and category label strictly from backend
/// `category` / `type` enum values (and `priority == 'URGENT'` only as fallback):
/// - Gold: certification, championship title, team challenge, ELO/ranking updates
/// - Emerald: victory, verification, weigh-in clearance, approval
/// - Slate: match concluded, tournament/event updates, officiating, federation
/// - Crimson: dispute, action required, urgent alert
NotificationSemanticStyle resolveNotificationSemanticStyle(
  Map<String, dynamic> n,
  ArmSphereThemeTokens tokens,
) {
  final metadata = n['metadata'] is Map
      ? Map<String, dynamic>.from(n['metadata'] as Map)
      : const <String, dynamic>{};
  final rawMetaType =
      (metadata['type'] ?? '').toString().trim().toUpperCase();
  final rawCategory = rawMetaType.isNotEmpty
      ? rawMetaType
      : (n['category'] ?? n['type'] ?? '').toString().trim().toUpperCase();
  final priority = (n['priority'] ?? '').toString().trim().toUpperCase();

  switch (rawCategory) {
    // Payment verification alerts (PKR Manual v1)
    case 'PAYMENT_VERIFIED':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.emerald,
        color: tokens.semanticEmerald,
        label: 'PAYMENT VERIFIED',
        icon: Icons.verified_rounded,
      );
    case 'PAYMENT_REJECTED':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.crimson,
        color: tokens.combatCrimson,
        label: 'PAYMENT REJECTED',
        icon: Icons.error_outline_rounded,
      );
    case 'PAYMENT_REQUIRED':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.gold,
        color: tokens.primaryAccent,
        label: 'PAYMENT REQUIRED',
        icon: Icons.account_balance_wallet_outlined,
      );

    // Gold: certification, championship title, team challenge, ELO milestone
    case 'TITLE':
    case 'CHAMPIONSHIP':
    case 'CHAMPIONSHIP_TITLE':
    case 'CERTIFICATION':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.gold,
        color: tokens.primaryAccent,
        label: rawCategory == 'CERTIFICATION'
            ? 'CERTIFICATION'
            : 'CHAMPIONSHIP TITLE',
        icon: Icons.workspace_premium_rounded,
      );
    case 'TEAM_CHALLENGE':
    case 'CLUB_WAR':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.gold,
        color: tokens.primaryAccent,
        label: 'TEAM CHALLENGE',
        icon: Icons.shield_rounded,
      );
    case 'ELO':
    case 'RANKING':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.gold,
        color: tokens.primaryAccent,
        label: 'ELO UPDATE',
        icon: Icons.trending_up_rounded,
      );

    // Emerald: victory, verification, weigh-in clearance, approval
    case 'VICTORY':
    case 'WIN':
    case 'MATCH_VICTORY':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.emerald,
        color: tokens.semanticEmerald,
        label: 'VICTORY',
        icon: Icons.military_tech_rounded,
      );
    case 'VERIFICATION':
    case 'IDENTITY_VERIFICATION':
    case 'PHONE_VERIFICATION':
    case 'WEIGH_IN':
    case 'APPROVED':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.emerald,
        color: tokens.semanticEmerald,
        label: rawCategory == 'WEIGH_IN' ? 'WEIGH-IN' : 'VERIFICATION',
        icon: Icons.verified_outlined,
      );

    // Slate: match concluded (or Emerald VICTORY when backend marks WIN/VICTORY)
    case 'MATCH':
    case 'RESULT':
    case 'MATCH_RESULT':
    case 'MATCH_CONCLUDED':
      final outcome = (metadata['outcome'] ?? metadata['result'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
      final titleUpper = (n['title'] ?? '').toString().trim().toUpperCase();
      final isVictory = outcome == 'WIN' ||
          outcome == 'VICTORY' ||
          outcome == 'WON' ||
          titleUpper.contains('VICTORY');
      if (isVictory) {
        return NotificationSemanticStyle(
          tone: NotificationSemanticTone.emerald,
          color: tokens.semanticEmerald,
          label: 'VICTORY',
          icon: Icons.military_tech_rounded,
        );
      }
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.slate,
        color: tokens.combatSteelBlue,
        label: 'MATCH CONCLUDED',
        icon: Icons.sports_kabaddi_rounded,
      );
    case 'TOURNAMENT':
    case 'EVENT':
    case 'REGISTRATION':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.slate,
        color: tokens.combatSteelBlue,
        label: 'TOURNAMENT',
        icon: Icons.emoji_events_outlined,
      );
    case 'REFEREE_ASSIGNMENT':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.slate,
        color: tokens.combatSteelBlue,
        label: 'OFFICIATING',
        icon: Icons.sports_score_rounded,
      );

    // Peer-Confirmed 1v1 Matches (non-HIGH, calm semantic tones)
    case 'PEER_MATCH_PROPOSAL':
    case 'PEER_MATCH_COUNTER':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.slate,
        color: tokens.combatSteelBlue,
        label: rawCategory == 'PEER_MATCH_COUNTER'
            ? 'SCORE UPDATE'
            : 'PEER MATCH',
        icon: Icons.sports_kabaddi_rounded,
      );
    case 'PEER_MATCH_CONFIRMED':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.emerald,
        color: tokens.semanticEmerald,
        label: 'PEER CONFIRMED',
        icon: Icons.handshake_outlined,
      );
    case 'PEER_MATCH_DECLINED':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.slate,
        color: tokens.textSecondary,
        label: 'PEER DECLINED',
        icon: Icons.close_rounded,
      );

    // Crimson: dispute, action required, urgent alert
    case 'DISPUTE':
    case 'ACTION_REQUIRED':
    case 'ALERT':
    case 'URGENT':
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.crimson,
        color: tokens.combatCrimson,
        label: rawCategory == 'DISPUTE'
            ? 'DISPUTE'
            : rawCategory == 'ACTION_REQUIRED'
                ? 'ACTION REQUIRED'
                : 'URGENT ALERT',
        icon: Icons.gpp_maybe_outlined,
      );

    default:
      if (priority == 'URGENT') {
        return NotificationSemanticStyle(
          tone: NotificationSemanticTone.crimson,
          color: tokens.combatCrimson,
          label: 'ACTION REQUIRED',
          icon: Icons.priority_high_rounded,
        );
      }
      return NotificationSemanticStyle(
        tone: NotificationSemanticTone.slate,
        color: tokens.textSecondary,
        label: 'FEDERATION',
        icon: Icons.notifications_none_rounded,
      );
  }
}

/// MYTH-06C: Notifications List Screen (Dual-Theme: Classic Arena + Forged Mythic)
///
/// - Backed by `MythicBackdropScaffold(visualSlot: ArmSphereVisualSlot.arenaBackdrop)`
///   with calm dark scrim and guaranteed gradient fallback when mythic assets are absent.
/// - Semantic left accent + icon tone strictly keyed on backend category/type enum
///   (zero blanket red `[HIGH]` pills).
/// - Preserves Mark All Read, read/unread state, and deep-link precedence
///   (`matchId` before `eventId`, verification -> `/verification`).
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
    final unread = n['status']?.toString().toUpperCase() == 'UNREAD' ||
        (n['isRead'] == false);
    if (unread && n['id'] != null) {
      try {
        await ref
            .read(notificationProvider.notifier)
            .markAsRead(n['id'].toString());
      } catch (_) {
        // markAsRead enqueues offline; do not block navigation on failure.
      }
    }
    if (!mounted) return;

    final router = GoRouter.maybeOf(context);
    if (router == null) return;

    final category =
        (n['category'] ?? n['type'] ?? '').toString().trim().toUpperCase();
    final metadata = n['metadata'] is Map
        ? Map<String, dynamic>.from(n['metadata'] as Map)
        : const <String, dynamic>{};

    final challengeId =
        (metadata['challengeId'] ?? n['challengeId'])?.toString().trim() ?? '';
    final targetRole =
        metadata['role']?.toString().trim().toUpperCase() ?? '';
    final teamId =
        (metadata['teamId'] ?? n['teamId'])?.toString().trim() ?? '';
    final eventId =
        (metadata['eventId'] ?? metadata['tournamentId'] ?? n['eventId'])
                ?.toString()
                .trim() ??
            '';
    final matchId =
        (metadata['matchId'] ?? n['matchId'])?.toString().trim() ?? '';

    final authState = ref.read(authProvider);
    final activeRole =
        (authState.activeRole ?? authState.userProfile?['role'] ?? '')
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

    // Peer-confirmed 1v1 proposal / counter-proposal -> open confirmation sheet
    final metaTypeUpper =
        (metadata['type'] ?? '').toString().trim().toUpperCase();
    final isPeerActionable = category == 'PEER_MATCH_PROPOSAL' ||
        category == 'PEER_MATCH_COUNTER' ||
        metaTypeUpper == 'PEER_MATCH_PROPOSAL' ||
        metaTypeUpper == 'PEER_MATCH_COUNTER';
    if (isPeerActionable && matchId.isNotEmpty) {
      try {
        final matchData = await ref
            .read(matchRepositoryProvider)
            .getMatchById(matchId, forceRefresh: true);
        final statusUpper =
            (matchData['status'] ?? '').toString().toUpperCase();
        if (mounted &&
            (statusUpper == 'PENDING_OPPONENT_CONFIRMATION' ||
                statusUpper == 'COUNTER_PROPOSED')) {
          final currentUserId =
              (authState.userProfile?['userId'] ??
                      authState.userProfile?['id'] ??
                      '')
                  .toString();
          final awaiting =
              (matchData['awaitingActionByUserId'] ?? '').toString();
          if (awaiting.isEmpty || awaiting == currentUserId) {
            await PeerMatchConfirmationSheet.show(
              context,
              matchData: matchData,
            );
            return;
          }
        }
      } catch (_) {
        // Fallback smoothly to Bout Dossier if fetch fails.
      }
      if (mounted) {
        router.push('/matches/$matchId');
      }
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
      final metaType =
          (metadata['type'] ?? '').toString().trim().toUpperCase();
      final metaRoute = (metadata['route'] ?? '').toString().trim();
      final isPaymentAlert = metaType == 'PAYMENT_VERIFIED' ||
          metaType == 'PAYMENT_REJECTED' ||
          metaType == 'PAYMENT_REQUIRED' ||
          category == 'PAYMENT_VERIFIED' ||
          category == 'PAYMENT_REJECTED' ||
          category == 'PAYMENT_REQUIRED';
      if (isPaymentAlert || metaRoute == '/tournament/$eventId/register') {
        router.push('/tournament/$eventId/register');
        return;
      }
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
        final tokens = ArmSphereThemeTokens.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('All alerts marked as read'),
            backgroundColor: tokens.semanticEmerald,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final tokens = ArmSphereThemeTokens.of(context);
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Could not mark all as read: $e'),
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final notificationsAsync = ref.watch(notificationProvider);

    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double listBottomPadding = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 20.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stageCommunity9x16,
      enableEmberVignette: true,
      backdropDimming: 0.24,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(),
        title: 'Notifications',
        actions: [
          if (_markingAll)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.primaryAccent,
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
      body: CrystalVaporDissolve(
        bottomMargin: bottomDockGap,
        child: notificationsAsync.when(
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
                subtitle:
                    'Match calls, weigh-in clearances, and federation circulars will appear here.',
              );
            }
            return RefreshIndicator(
              color: tokens.primaryAccent,
              backgroundColor: tokens.cardSurface,
              onRefresh: () async => ref.invalidate(notificationProvider),
              child: ListView.separated(
                key: const ValueKey<String>('notifications_list_view'),
                padding: EdgeInsets.fromLTRB(
                  AppTheme.space16,
                  AppTheme.space12,
                  AppTheme.space16,
                  listBottomPadding,
                ),
                itemCount: items.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: AppTheme.space12),
              itemBuilder: (context, index) {
                final n = items[index];
                final unread =
                    n['status']?.toString().toUpperCase() == 'UNREAD' ||
                        (n['isRead'] == false);
                final sem = resolveNotificationSemanticStyle(n, tokens);
                final rawDate = n['createdAt']?.toString() ?? '';
                final dateFormatted = rawDate.contains('T')
                    ? rawDate.split('T').first
                    : rawDate;
                final notificationId = n['id']?.toString() ?? 'idx_$index';

                return AnimatedOpacity(
                  duration: ArmSphereMotion.resolveFade(
                    context,
                    ArmSphereMotion.everyday,
                  ),
                  curve: ArmSphereMotion.knuckleAlignCurve,
                  opacity: unread ? 1.0 : 0.76,
                  child: RepaintBoundary(
                    child: ForgedSurfaceCard(
                      key: ValueKey<String>(
                          'notification_card_$notificationId'),
                      personality: CardPersonality.row,
                      padding: const EdgeInsets.fromLTRB(0, 14, 14, 14),
                      borderColor: unread
                          ? sem.color.withValues(alpha: 0.48)
                          : tokens.cardBorder,
                      onTap: () => _openNotification(n),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Semantic 3px Left Accent Bar keyed strictly on backend enum
                            Container(
                              key: ValueKey<String>(
                                  'notification_accent_$notificationId'),
                              width: 3,
                              margin: const EdgeInsets.only(right: 12),
                              decoration: BoxDecoration(
                                color: sem.color,
                                borderRadius: const BorderRadius.horizontal(
                                  right: Radius.circular(3),
                                ),
                              ),
                            ),
                            // Category Icon Emblem
                            Align(
                              alignment: Alignment.topCenter,
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: sem.color.withValues(alpha: 0.14),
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
                                        child: StaticSafeNameText(
                                          n['title']?.toString() ?? 'Alert',
                                          maxLines: 2,
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontWeight: unread
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            fontSize: 14,
                                            color: tokens.textPure,
                                          ),
                                        ),
                                      ),
                                      if (unread)
                                        Container(
                                          width: 8,
                                          height: 8,
                                          margin:
                                              const EdgeInsets.only(left: 6),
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
                                      color: unread
                                          ? tokens.textPrimary
                                          : tokens.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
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
                                        TabularMetricText(
                                          dateFormatted,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: tokens.textMuted,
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
      ),
    );
  }
}
