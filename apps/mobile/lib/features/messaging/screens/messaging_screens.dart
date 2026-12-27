import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/cache/mythic_swr_cache.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/providers/messaging_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_swr_banner.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../auth/providers/auth_provider.dart';

/// MYTH-06C: Athlete Inbox (Conversations List Screen)
///
/// - Backed by `MythicBackdropScaffold(visualSlot: ArmSphereVisualSlot.arenaBackdrop)`
///   with calm dark scrim and guaranteed gradient fallback when mythic assets are absent.
/// - Cache-First / SWR via `conversationsProvider` + `inboxSwrMetaProvider`:
///   revisits display cached threads immediately without loading freeze, while
///   background refresh failures surface a non-destructive retry banner.
class ConversationsListScreen extends ConsumerWidget {
  const ConversationsListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = ArmSphereThemeTokens.of(context);
    final conversationsAsync = ref.watch(conversationsProvider);
    final inboxSwrMeta = ref.watch(inboxSwrMetaProvider);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stageCommunity9x16,
      enableEmberVignette: true,
      backdropDimming: 0.24,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Athlete Inbox',
        actions: [
          CrystalHomeButton(),
        ],
      ),
      body: conversationsAsync.when(
        loading: () => const CrystalScreenLoadingView(
          itemCount: 5,
          cardHeight: 76,
        ),
        error: (error, _) => AppErrorView(
          error: error,
          title: 'Could not load inbox',
          onRetry: () => ref.invalidate(conversationsProvider),
          onSecondaryAction: () => context.go('/'),
          secondaryActionLabel: 'Return to Home',
        ),
        data: (conversations) {
          if (conversations.isEmpty) {
            return Column(
              children: [
                MythicSwrStatusBanner(
                  meta: inboxSwrMeta,
                  refreshingLabel: 'Checking for new messages…',
                  errorLabel: 'Showing cached inbox · Refresh failed',
                  onRetry: () =>
                      ref.read(conversationsProvider.notifier).refresh(),
                ),
                Expanded(
                  child: AppEmptyState(
                    icon: Icons.forum_outlined,
                    title: 'No conversations yet',
                    subtitle:
                        'Open an athlete\'s profile and tap Message to coordinate sparring or discuss matchups.',
                    ctaLabel: 'Find Sparring Partners',
                    onCtaTap: () => context.push('/search'),
                    secondaryCtaLabel: 'Return to Home',
                    onSecondaryCtaTap: () => context.go('/'),
                  ),
                ),
              ],
            );
          }

          return Column(
            children: [
              MythicSwrStatusBanner(
                meta: inboxSwrMeta,
                refreshingLabel: 'Updating Athlete Inbox…',
                errorLabel: 'Showing cached inbox · Refresh failed',
                onRetry: () =>
                    ref.read(conversationsProvider.notifier).refresh(),
              ),
              Expanded(
                child: RefreshIndicator(
                  color: tokens.primaryAccent,
                  backgroundColor: tokens.cardSurface,
                  onRefresh: () =>
                      ref.read(conversationsProvider.notifier).refresh(),
                  child: ListView.separated(
                    key: const ValueKey<String>('conversations_list_view'),
                    padding: const EdgeInsets.all(AppTheme.space16),
                    itemCount: conversations.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: AppTheme.space12),
                    itemBuilder: (context, index) {
                      final c = conversations[index];
                      final other = c['otherParticipant'] is Map
                          ? c['otherParticipant'] as Map
                          : null;
                      final name =
                          other?['displayName']?.toString() ?? 'Athlete';
                      final photo = other?['profilePhoto']?.toString() ?? '';
                      final lastMessage = c['lastMessage'] is Map
                          ? c['lastMessage'] as Map
                          : null;
                      final snippet =
                          lastMessage?['content']?.toString() ?? '';
                      final unread = (c['unreadCount'] as num?)?.toInt() ?? 0;

                      return RepaintBoundary(
                        child: ForgedSurfaceCard(
                          personality: CardPersonality.row,
                          padding: const EdgeInsets.all(AppTheme.space14),
                          borderColor: unread > 0
                              ? tokens.primaryAccent.withValues(alpha: 0.48)
                              : tokens.cardBorder,
                          onTap: () => context.push(
                            '/messages/${c['id']}',
                            extra: {'recipientName': name},
                          ),
                          child: Row(
                            children: [
                              MythicFighterAvatar(
                                imageUrl: photo.isNotEmpty ? photo : null,
                                initial: name,
                                size: 44,
                                borderColor: unread > 0
                                    ? tokens.primaryAccent
                                    : tokens.cardBorder,
                                borderWidth: unread > 0 ? 2.0 : 1.0,
                                semanticLabel: 'Profile photo for $name',
                                enableFullScreenViewer: true,
                                fullScreenTitle: name,
                              ),
                              const SizedBox(width: AppTheme.space12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: StaticSafeNameText(
                                            name,
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontWeight: unread > 0
                                                  ? FontWeight.w700
                                                  : FontWeight.w600,
                                              fontSize: 15,
                                              color: tokens.textPure,
                                            ),
                                          ),
                                        ),
                                        if (unread > 0)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: tokens.primaryAccent
                                                  .withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: tokens.primaryAccent
                                                    .withValues(alpha: 0.55),
                                                width: 1.0,
                                              ),
                                            ),
                                            child: TabularMetricText(
                                              unread > 99 ? '99+' : '$unread',
                                              style: TextStyle(
                                                fontFamily:
                                                    AppTheme.fontDisplay,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: tokens.primaryAccent,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      snippet.isEmpty
                                          ? 'No messages yet'
                                          : snippet,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: unread > 0
                                            ? tokens.textPrimary
                                            : tokens.textSecondary,
                                        fontWeight: unread > 0
                                            ? FontWeight.w500
                                            : FontWeight.normal,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: tokens.textMuted,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// MYTH-06C: Athlete Direct Chat Screen
///
/// - Backed by `MythicBackdropScaffold(visualSlot: ArmSphereVisualSlot.arenaBackdrop)`
///   with opaque matte bubbles & composer bar for WCAG-AA legibility.
/// - Cache-First / SWR via `messageThreadProvider(conversationId)` +
///   `chatThreadSwrMetaProvider(conversationId)`: revisits render cached messages
///   immediately while silently revalidating; refresh failures keep cached
///   messages visible with a non-destructive retry banner.
class ChatScreen extends ConsumerStatefulWidget {
  final String conversationId;
  final String? recipientName;

  const ChatScreen({
    super.key,
    required this.conversationId,
    this.recipientName,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _messageController = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;

    HapticFeedback.lightImpact();
    setState(() => _sending = true);
    try {
      final ok = await ref
          .read(messageThreadProvider(widget.conversationId).notifier)
          .sendMessage(text);
      if (!ok && mounted) {
        final tokens = ArmSphereThemeTokens.of(context);
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text(
                'Could not send message. Please verify connection.'),
            backgroundColor: tokens.combatCrimson,
          ),
        );
      } else if (mounted) {
        _messageController.clear();
      }
    } catch (e) {
      if (mounted) {
        final tokens = ArmSphereThemeTokens.of(context);
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _resolveRecipientName({
    required AsyncValue<List<Map<String, dynamic>>> conversationsAsync,
    required AsyncValue<List<Map<String, dynamic>>> messagesAsync,
    required String? myUserId,
  }) {
    final direct = widget.recipientName?.trim();
    if (direct != null && direct.isNotEmpty) return direct;

    final conversations = conversationsAsync.valueOrNull;
    if (conversations != null) {
      for (final c in conversations) {
        if (c['id']?.toString() == widget.conversationId) {
          final other = c['otherParticipant'] is Map
              ? c['otherParticipant'] as Map
              : null;
          final candidate = (other?['displayName'] ??
                  other?['fullName'] ??
                  other?['name'] ??
                  c['participantName'] ??
                  c['otherParticipantName'] ??
                  c['title'])
              ?.toString()
              .trim();
          if (candidate != null && candidate.isNotEmpty) {
            return candidate;
          }
        }
      }
    }

    final messages = messagesAsync.valueOrNull;
    if (messages != null) {
      for (final m in messages) {
        final senderId = m['senderId']?.toString();
        if (myUserId == null || senderId != myUserId) {
          final sender = m['sender'] is Map ? m['sender'] as Map : null;
          final candidate = (m['senderName'] ??
                  sender?['displayName'] ??
                  sender?['fullName'] ??
                  sender?['name'])
              ?.toString()
              .trim();
          if (candidate != null && candidate.isNotEmpty) {
            return candidate;
          }
        }
      }
    }

    return 'Direct Message';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final messagesAsync =
        ref.watch(messageThreadProvider(widget.conversationId));
    final chatSwrMeta =
        ref.watch(chatThreadSwrMetaProvider(widget.conversationId));
    final conversationsAsync = ref.watch(conversationsProvider);
    final myUserId =
        ref.watch(authProvider).userProfile?['id']?.toString();
    final isDisconnected = messagesAsync.hasError;
    final headerTitle = _resolveRecipientName(
      conversationsAsync: conversationsAsync,
      messagesAsync: messagesAsync,
      myUserId: myUserId,
    );

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stageCommunity9x16,
      enableEmberVignette: true,
      backdropDimming: 0.24,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(),
        title: headerTitle,
        actions: const [
          CrystalHomeButton(),
        ],
      ),
      body: Column(
        children: [
          MythicSwrStatusBanner(
            meta: chatSwrMeta,
            refreshingLabel: 'Syncing messages…',
            errorLabel: 'Showing cached messages · Refresh failed',
            onRetry: () => ref
                .read(messageThreadProvider(widget.conversationId).notifier)
                .refresh(),
          ),
          Expanded(
            child: messagesAsync.when(
              loading: () => const CrystalScreenLoadingView(
                itemCount: 4,
                cardHeight: 74,
              ),
              error: (error, _) => AppErrorView(
                error: error,
                title: 'Could not load messages',
                onRetry: () => ref.invalidate(
                    messageThreadProvider(widget.conversationId)),
                onSecondaryAction: () => context.pop(),
                secondaryActionLabel: 'Leave Chat',
              ),
              data: (messages) {
                if (messages.isEmpty) {
                  return const AppEmptyState(
                    icon: Icons.chat_bubble_outline,
                    title: 'No messages yet',
                    subtitle:
                        'Initiate match discussion or table arrangements below.',
                  );
                }
                // Newest at the bottom; list is ordered by sequence ascending.
                return ListView.builder(
                  key: PageStorageKey<String>(
                      'chat_thread_${widget.conversationId}'),
                  reverse: true,
                  padding: const EdgeInsets.all(AppTheme.space16),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final m = messages[messages.length - 1 - index];
                    final isMine = m['senderId']?.toString() == myUserId;
                    final isDeleted = m['isDeleted'] == true;
                    final content = isDeleted
                        ? 'Message deleted by author'
                        : m['content']?.toString() ?? '';
                    final rawDate = m['createdAt']?.toString() ?? '';
                    final timeStr = rawDate.contains('T') &&
                            rawDate.split('T').last.length >= 5
                        ? rawDate.split('T').last.substring(0, 5)
                        : '';

                    final bubbleFill = isMine
                        ? Color.alphaBlend(
                            tokens.primaryAccent.withValues(alpha: 0.14),
                            tokens.cardSurface,
                          )
                        : tokens.cardSurface;

                    return Align(
                      alignment: isMine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.78,
                        ),
                        decoration: BoxDecoration(
                          color: bubbleFill,
                          borderRadius: BorderRadius.only(
                            topLeft:
                                const Radius.circular(AppTheme.radiusMedium),
                            topRight:
                                const Radius.circular(AppTheme.radiusMedium),
                            bottomLeft: Radius.circular(
                                isMine ? AppTheme.radiusMedium : 4),
                            bottomRight: Radius.circular(
                                isMine ? 4 : AppTheme.radiusMedium),
                          ),
                          border: Border.all(
                            color: isMine
                                ? tokens.primaryAccent.withValues(alpha: 0.50)
                                : tokens.cardBorder,
                            width: 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: isMine
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: [
                            Text(
                              content,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.4,
                                color: isDeleted
                                    ? tokens.textMuted
                                    : tokens.textPure,
                                fontStyle: isDeleted
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                              ),
                            ),
                            if (timeStr.isNotEmpty && !isDeleted) ...[
                              const SizedBox(height: 4),
                              TabularMetricText(
                                timeStr,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: tokens.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          // Matte Composer Bar
          Container(
            padding: const EdgeInsets.all(AppTheme.space12),
            decoration: BoxDecoration(
              color: tokens.appBarSurface,
              border: Border(
                top: BorderSide(color: tokens.cardBorder, width: 1.0),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      enabled: !isDisconnected && !_sending,
                      style: TextStyle(color: tokens.textPure),
                      decoration: InputDecoration(
                        hintText: isDisconnected
                            ? 'Messaging unavailable while disconnected'
                            : 'Type your message...',
                        hintStyle: TextStyle(color: tokens.textMuted),
                        filled: true,
                        fillColor: tokens.cardSurface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusMedium),
                          borderSide: BorderSide(color: tokens.cardBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusMedium),
                          borderSide: BorderSide(color: tokens.cardBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusMedium),
                          borderSide: BorderSide(color: tokens.primaryAccent),
                        ),
                      ),
                      onSubmitted: isDisconnected ? null : (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: isDisconnected
                          ? tokens.cardSurface
                          : tokens.primaryAccent.withValues(alpha: 0.14),
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusSmall),
                      border: Border.all(
                        color: isDisconnected
                            ? tokens.cardBorder
                            : tokens.primaryAccent.withValues(alpha: 0.55),
                        width: 1.0,
                      ),
                    ),
                    child: IconButton(
                      icon: _sending
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: tokens.primaryAccent,
                              ),
                            )
                          : Icon(
                              Icons.send_rounded,
                              color: isDisconnected
                                  ? tokens.textMuted
                                  : tokens.primaryAccent,
                              size: 20,
                            ),
                      onPressed: (isDisconnected || _sending) ? null : _send,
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
