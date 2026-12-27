import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/providers/community_provider.dart';
import '../../../core/providers/messaging_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/embed_url_builder.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/community_video_category.dart';
import 'video_player_modal.dart';

/// Builds an attributed share payload preserving the real platform URL and
/// athlete/category context.
String buildAttributedClipShareText({
  required String athleteName,
  required String category,
  required String caption,
  required String rawUrl,
  required String embedUrl,
  required bool isPortrait,
}) {
  final targetUrl = rawUrl.trim().isNotEmpty ? rawUrl.trim() : embedUrl.trim();
  return [
    'Watch $athleteName • $category (${isPortrait ? "9:16 Short" : "16:9 HD"}) on ArmSphere',
    if (caption.trim().isNotEmpty) '"${caption.trim()}"',
    if (targetUrl.isNotEmpty) targetUrl,
  ].join('\n');
}

/// Resolves a real validated provider thumbnail/poster URL for a community post.
/// Returns `null` if no verified provider poster exists so the player renders
/// a branded neutral placeholder rather than a generic stock match photo.
String? resolveVerifiedClipThumbnailUrl(
  Map<String, dynamic> post,
  String rawUrl,
) {
  for (final key in const ['thumbnailUrl', 'posterUrl']) {
    final candidate = post[key]?.toString().trim() ?? '';
    final uri = Uri.tryParse(candidate);
    if (candidate.isNotEmpty &&
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return candidate;
    }
  }
  final ytId = EmbedUrlBuilder.extractYouTubeId(rawUrl);
  if (ytId != null && ytId.isNotEmpty) {
    return 'https://img.youtube.com/vi/$ytId/hqdefault.jpg';
  }
  return null;
}

/// Direct share action: copies the attributed clip link directly without an
/// intermediate dead-end dispatch sheet.
Future<void> _shareClipDirect(
  BuildContext context, {
  required String athleteName,
  required String category,
  required String caption,
  required String rawUrl,
  required String embedUrl,
  required bool isPortrait,
}) async {
  HapticFeedback.lightImpact();
  final tokens = ArmSphereThemeTokens.of(context);
  final shareText = buildAttributedClipShareText(
    athleteName: athleteName,
    category: category,
    caption: caption,
    rawUrl: rawUrl,
    embedUrl: embedUrl,
    isPortrait: isPortrait,
  );
  await Clipboard.setData(ClipboardData(text: shareText));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    CrystalSnackBar(
      content: Text(
        'Clip link & attribution copied — ready to share',
        style: TextStyle(color: tokens.textPure),
      ),
      duration: const Duration(seconds: 2),
      backgroundColor: tokens.cardSurface,
    ),
  );
}

/// Opens a direct "Send to Athlete Chat" picker powered by the athlete's real
/// existing Inbox conversations (`conversationsProvider`).
Future<void> _showSendClipToAthleteChatSheet(
  BuildContext context,
  WidgetRef ref, {
  required String athleteName,
  required String category,
  required String caption,
  required String rawUrl,
  required String embedUrl,
  required bool isPortrait,
}) async {
  HapticFeedback.selectionClick();
  final shareText = buildAttributedClipShareText(
    athleteName: athleteName,
    category: category,
    caption: caption,
    rawUrl: rawUrl,
    embedUrl: embedUrl,
    isPortrait: isPortrait,
  );

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    barrierColor: AppTheme.overlayG6Barrier,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      return _SendClipToChatSheet(
        shareText: shareText,
        clipTitle: '$athleteName • $category',
      );
    },
  );
}

class _SendClipToChatSheet extends ConsumerStatefulWidget {
  final String shareText;
  final String clipTitle;

  const _SendClipToChatSheet({
    required this.shareText,
    required this.clipTitle,
  });

  @override
  ConsumerState<_SendClipToChatSheet> createState() =>
      _SendClipToChatSheetState();
}

class _SendClipToChatSheetState extends ConsumerState<_SendClipToChatSheet> {
  String? _sendingConversationId;

  Future<void> _sendToConversation(
    BuildContext context,
    String conversationId,
    String recipientName,
  ) async {
    if (_sendingConversationId != null) return;
    setState(() => _sendingConversationId = conversationId);
    final tokens = ArmSphereThemeTokens.of(context);
    try {
      await ref
          .read(messagingRepositoryProvider)
          .sendMessage(conversationId, widget.shareText);
      ref.invalidate(messageThreadProvider(conversationId));
      ref.invalidate(conversationsProvider);
      if (!context.mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            'Sent clip to $recipientName',
            style: TextStyle(color: tokens.textPure),
          ),
          backgroundColor: tokens.cardSurface,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _sendingConversationId = null);
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Could not send clip: $e'),
          backgroundColor: AppTheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final conversationsAsync = ref.watch(conversationsProvider);
    final myUserId = ref.watch(authProvider).userProfile?['id']?.toString();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.65,
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        14,
        18,
        MediaQuery.paddingOf(context).bottom + 20,
      ),
      decoration: BoxDecoration(
        color: tokens.modalSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(
            color: tokens.primaryAccent.withValues(alpha: 0.4),
            width: 1.2,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: tokens.textMuted.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(
                Icons.send_rounded,
                size: 18,
                color: tokens.primaryAccent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SEND TO ATHLETE CHAT',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: tokens.textPure,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.clipTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: tokens.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Flexible(
            child: conversationsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (err, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Could not load chats: $err',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
                ),
              ),
              data: (conversations) {
                if (conversations.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'No athlete chats yet. Copy the clip link or open Athlete Inbox to start a conversation.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            context.push('/messages');
                          },
                          icon: const Icon(Icons.forum_outlined, size: 16),
                          label: const Text('Open Athlete Inbox'),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  shrinkWrap: true,
                  itemCount: conversations.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final convo = conversations[i];
                    final convoId = convo['id']?.toString() ?? '';
                    Map<String, dynamic>? otherUser;
                    if (convo['otherParticipant'] is Map) {
                      otherUser = Map<String, dynamic>.from(
                          convo['otherParticipant'] as Map);
                    } else {
                      final participants =
                          convo['participants'] as List? ?? [];
                      for (final p in participants) {
                        if (p is Map) {
                          final uid =
                              p['userId']?.toString() ?? p['id']?.toString();
                          if (uid != myUserId) {
                            otherUser = Map<String, dynamic>.from(p);
                            break;
                          }
                        }
                      }
                    }
                    final otherName = (otherUser?['displayName'] ??
                            otherUser?['name'] ??
                            'Athlete')
                        .toString();
                    final otherPhoto = otherUser?['profilePhoto']?.toString();
                    final isSending = _sendingConversationId == convoId;

                    return ForgedSurfaceCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      borderRadius: 12,
                      onTap: convoId.isEmpty || isSending
                          ? null
                          : () => _sendToConversation(
                                context,
                                convoId,
                                otherName,
                              ),
                      child: Row(
                        children: [
                          MythicFighterAvatar(
                            imageUrl: otherPhoto,
                            initial: otherName,
                            size: 36,
                            borderWidth: 1.2,
                            enableFullScreenViewer: true,
                            fullScreenTitle: otherName,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: StaticSafeNameText(
                              otherName,
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.textPure,
                              ),
                            ),
                          ),
                          if (isSending)
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: tokens.primaryAccent,
                              ),
                            )
                          else
                            Icon(
                              Icons.send_rounded,
                              size: 16,
                              color: tokens.primaryAccent,
                            ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Community Media & Clip Feed Screen (`/community`, MYTH-06C).
class CommunityFeedScreen extends ConsumerStatefulWidget {
  const CommunityFeedScreen({super.key});

  @override
  ConsumerState<CommunityFeedScreen> createState() =>
      _CommunityFeedScreenState();
}

class _CommunityFeedScreenState extends ConsumerState<CommunityFeedScreen>
    with WidgetsBindingObserver, RouteAware {
  CommunityVideoCategory? _selectedCategory;
  final ValueNotifier<String?> _activeVideoPostId = ValueNotifier<String?>(null);
  GoRouterDelegate? _attachedRouterDelegate;
  ModalRoute<dynamic>? _subscribedRoute;

  static const List<CommunityVideoCategory?> _filterOptions = [
    null, // All
    ...CommunityVideoCategory.values,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _stopAllActiveVideos() {
    if (_activeVideoPostId.value != null) {
      _activeVideoPostId.value = null;
    }
  }

  void _handleRouteChanged() {
    if (!mounted) return;
    final routerDelegate = _attachedRouterDelegate;
    if (routerDelegate == null) return;
    final currentUri = routerDelegate.currentConfiguration.uri.path;
    if (currentUri != '/community' && currentUri != '/community/feed') {
      _stopAllActiveVideos();
    }
  }

  @override
  void didPushNext() {
    _stopAllActiveVideos();
  }

  @override
  void didPopNext() {
    _stopAllActiveVideos();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final modalRoute = ModalRoute.of(context);
    if (modalRoute != null && modalRoute != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = modalRoute;
      appRouteObserver.subscribe(this, modalRoute);
    }
    final shellScope = MainShellScope.maybeOf(context);
    if (shellScope != null) {
      final tabIndex = shellScope.activeTabIndex;
      if (tabIndex != 3 || !shellScope.isRootTab) {
        _stopAllActiveVideos();
      }
    }
    try {
      final routerDelegate = GoRouter.of(context).routerDelegate;
      if (_attachedRouterDelegate != routerDelegate) {
        _attachedRouterDelegate?.removeListener(_handleRouteChanged);
        _attachedRouterDelegate = routerDelegate;
        _attachedRouterDelegate!.addListener(_handleRouteChanged);
      }
    } catch (_) {
      // Gracefully ignore when rendered outside GoRouter (e.g. isolated widget tests)
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _stopAllActiveVideos();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_subscribedRoute != null) {
      appRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _attachedRouterDelegate?.removeListener(_handleRouteChanged);
    _attachedRouterDelegate = null;
    _stopAllActiveVideos();
    _activeVideoPostId.dispose();
    super.dispose();
  }

  void _exitReelsToArena(BuildContext context) {
    HapticFeedback.selectionClick();
    _stopAllActiveVideos();
    final shellScope = MainShellScope.maybeOf(context);
    if (shellScope != null) {
      MainShellScope.goToMainTab(context, 0);
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
      } else {
        router.go('/home');
      }
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _openCategoryPickerSheet(BuildContext context) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      barrierColor: AppTheme.overlayG6Barrier,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final tokens = ArmSphereThemeTokens.of(sheetCtx);
        return Material(
          color: tokens.modalSurface,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            side: BorderSide(
              color: tokens.primaryAccent.withValues(alpha: 0.4),
              width: 1.2,
            ),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              MediaQuery.paddingOf(sheetCtx).bottom + 18,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tokens.textMuted.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'FILTER CLIPS',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                    color: tokens.primaryAccent,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _filterOptions.map((cat) {
                    final isSelected = cat == _selectedCategory;
                    final label = cat?.label.toUpperCase() ?? 'ALL';
                    return ChoiceChip(
                      label: Text(label),
                      selected: isSelected,
                      selectedColor: tokens.primaryAccent.withValues(alpha: 0.2),
                      backgroundColor: tokens.recessedSurface,
                      labelStyle: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11.5,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        color: isSelected
                            ? tokens.primaryAccent
                            : tokens.textSecondary,
                      ),
                      side: BorderSide(
                        color: isSelected
                            ? tokens.primaryAccent
                            : tokens.cardBorder,
                      ),
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        _stopAllActiveVideos();
                        setState(() => _selectedCategory = cat);
                        Navigator.of(sheetCtx).pop();
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final feedAsync = ref.watch(communityFeedProvider);
    final shellScope = MainShellScope.maybeOf(context);
    if (shellScope != null &&
        (shellScope.activeTabIndex != 3 || !shellScope.isRootTab) &&
        _activeVideoPostId.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _stopAllActiveVideos();
      });
    }
    final activeCategoryLabel =
        _selectedCategory?.label.toUpperCase() ?? 'COMMUNITY';

    // Sole Community presentation: fullscreen vertical Reels / Shorts experience.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _exitReelsToArena(context);
        }
      },
      child: Scaffold(
        key: const ValueKey<String>('community_reels_scaffold'),
        backgroundColor: const Color(0xFF090A0E),
        extendBody: false,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Zone 1: Dedicated Top Bar (#090A0E) strictly above video
              Container(
                key: const ValueKey<String>('community_reels_top_bar'),
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: const BoxDecoration(
                  color: Color(0xFF090A0E),
                  border: Border(
                    bottom: BorderSide(color: Color(0x1FFFFFFF), width: 1.0),
                  ),
                ),
                child: Row(
                  children: [
                    Material(
                      color: const Color(0xFF14161D),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        key: const ValueKey<String>('community_reels_back_btn'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _exitReelsToArena(context),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                          child: const Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Material(
                        color: const Color(0xFF14161D),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          key: const ValueKey<String>(
                              'community_reels_category_chip'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _openCategoryPickerSheet(context),
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: tokens.primaryAccent
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    activeCategoryLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 15,
                                  color: tokens.primaryAccent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Material(
                      color: tokens.primaryAccent.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        key: const ValueKey<String>('community_reels_post_btn'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _stopAllActiveVideos();
                          context.push('/community/post/create');
                        },
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: tokens.primaryAccent,
                              width: 1.0,
                            ),
                          ),
                          child: Icon(
                            Icons.add_rounded,
                            size: 19,
                            color: tokens.textPure,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Zone 2: Dedicated Center Video Stage (pure unobstructed WebView)
              Expanded(
                child: Container(
                  color: const Color(0xFF000000),
                  child: feedAsync.when(
                    loading: () => Center(
                      child: CircularProgressIndicator(
                        color: tokens.primaryAccent,
                      ),
                    ),
                    error: (error, _) => AppErrorView(
                      error: error,
                      title: 'Could not load feed',
                      onRetry: () => ref.invalidate(communityFeedProvider),
                      showSecondaryAction: false,
                      onSessionExpired: () =>
                          ref.read(authProvider.notifier).logout(),
                    ),
                    data: (allPosts) {
                      final posts = allPosts
                          .where((p) => CommunityVideoCategory.matchesFilter(
                                p['category']?.toString(),
                                _selectedCategory,
                              ))
                          .toList();
                      if (posts.isEmpty) {
                        return Center(
                          child: AppEmptyState(
                            icon: Icons.videocam_off_outlined,
                            title: 'No clips found',
                            subtitle: _selectedCategory == null
                                ? 'Be the first to share a training or match video.'
                                : 'No clips currently tagged with ${_selectedCategory!.label}.',
                            ctaLabel: 'Share a video',
                            onCtaTap: () =>
                                context.push('/community/post/create'),
                          ),
                        );
                      }
                      return _VerticalClipsFeed(
                        posts: posts,
                        activeVideoPostId: _activeVideoPostId,
                        onRefresh: () =>
                            ref.read(communityFeedProvider.notifier).refresh(),
                        onLoadMore: () =>
                            ref.read(communityFeedProvider.notifier).loadMore(),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fullscreen Vertical Snapping Clip Reels Mode (9:16 Portrait Theater).
class _VerticalClipsFeed extends ConsumerStatefulWidget {
  final List<Map<String, dynamic>> posts;
  final ValueNotifier<String?> activeVideoPostId;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onLoadMore;

  const _VerticalClipsFeed({
    required this.posts,
    required this.activeVideoPostId,
    required this.onRefresh,
    required this.onLoadMore,
  });

  @override
  ConsumerState<_VerticalClipsFeed> createState() => _VerticalClipsFeedState();
}

class _VerticalClipsFeedState extends ConsumerState<_VerticalClipsFeed> {
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);

    return PageView.builder(
      controller: _pageController,
      scrollDirection: Axis.vertical,
      physics: const PageScrollPhysics(),
      itemCount: widget.posts.length,
      onPageChanged: (index) {
        widget.activeVideoPostId.value = null;
        if (index >= widget.posts.length - 2) {
          widget.onLoadMore();
        }
      },
      itemBuilder: (context, index) {
        final post = widget.posts[index];
        final athlete = post['athlete'] is Map ? post['athlete'] as Map : null;
        final athleteId =
            athlete?['id']?.toString() ?? post['athleteId']?.toString() ?? '';
        final athleteName = athlete?['displayName']?.toString() ?? 'Athlete';
        final athletePhoto = athlete?['profilePhoto']?.toString() ?? '';
        final platform =
            (post['platform']?.toString() ?? 'YOUTUBE').toUpperCase();
        final rawUrl = post['externalUrl']?.toString() ?? '';
        final embedUrl =
            EmbedUrlBuilder.getEmbedUrl(rawUrl, platform) ?? rawUrl;
        final rawCategory = post['category']?.toString();
        final category =
            CommunityVideoCategory.displayLabelFor(rawCategory).toUpperCase();
        final caption = post['caption']?.toString() ?? '';
        final postId = post['id']?.toString() ?? '';
        final thumbnailUrl = resolveVerifiedClipThumbnailUrl(post, rawUrl);

        return RepaintBoundary(
          child: Container(
            color: const Color(0xFF000000),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Pure unobstructed WebView stage
                Expanded(
                  child: InlineCombatVideoPlayer(
                    postId: postId,
                    embedUrl: embedUrl,
                    rawUrl: rawUrl,
                    platform: platform,
                    caption: caption,
                    thumbnailUrl: thumbnailUrl,
                    fallbackAsset: null,
                    activePostIdNotifier: widget.activeVideoPostId,
                    isVerticalReel: true,
                  ),
                ),

                // Zone 3: Dedicated Bottom Action Bar (#090A0E) strictly below video
                Container(
                  key: const ValueKey<String>('community_reels_bottom_bar'),
                  padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                  decoration: const BoxDecoration(
                    color: Color(0xFF090A0E),
                    border: Border(
                      top: BorderSide(color: Color(0x1FFFFFFF), width: 1.0),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.posts.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SizedBox(
                            height: 2.0,
                            width: double.infinity,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(2),
                              ),
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: ((index + 1) / widget.posts.length)
                                    .clamp(0.04, 1.0),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: tokens.primaryAccent,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              key: ValueKey<String>(
                                  'community_author_tap_$postId'),
                              onTap: athleteId.isEmpty
                                  ? null
                                  : () {
                                      HapticFeedback.selectionClick();
                                      widget.activeVideoPostId.value = null;
                                      context.push('/athlete/$athleteId');
                                    },
                              borderRadius: BorderRadius.circular(10),
                              child: Row(
                                children: [
                                  MythicFighterAvatar(
                                    imageUrl: athletePhoto.isNotEmpty
                                        ? athletePhoto
                                        : null,
                                    initial: athleteName,
                                    size: 32,
                                    borderColor: tokens.primaryAccent,
                                    borderWidth: 1.4,
                                    semanticLabel:
                                        'Profile photo for $athleteName',
                                    enableFullScreenViewer: true,
                                    fullScreenTitle: athleteName,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        StaticSafeNameText(
                                          athleteName,
                                          maxLines: 1,
                                          style: const TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 5,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            border: Border.all(
                                              color: _getCategoryColor(category)
                                                  .withValues(alpha: 0.7),
                                              width: 0.9,
                                            ),
                                          ),
                                          child: Text(
                                            category,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.bold,
                                              color: _getCategoryColor(category),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.share_rounded,
                              color: tokens.primaryAccent,
                              size: 20,
                            ),
                            tooltip: 'Share Clip',
                            onPressed: () => _shareClipDirect(
                              context,
                              athleteName: athleteName,
                              category: category,
                              caption: caption,
                              rawUrl: rawUrl,
                              embedUrl: embedUrl,
                              isPortrait: true,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.send_rounded,
                              color: Colors.white,
                              size: 19,
                            ),
                            tooltip: 'Send to Athlete Chat',
                            onPressed: () => _showSendClipToAthleteChatSheet(
                              context,
                              ref,
                              athleteName: athleteName,
                              category: category,
                              caption: caption,
                              rawUrl: rawUrl,
                              embedUrl: embedUrl,
                              isPortrait: true,
                            ),
                          ),
                        ],
                      ),
                      if (caption.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          caption,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Color _getCategoryColor(String cat) {
  return CommunityVideoCategory.accentColorFor(cat);
}
