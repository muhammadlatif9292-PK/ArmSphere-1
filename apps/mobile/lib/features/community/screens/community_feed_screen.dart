import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/providers/community_provider.dart';
import '../../../core/providers/messaging_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/embed_url_builder.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/pulse_indicator.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/providers/visual_preferences_provider.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../auth/providers/auth_provider.dart';
import 'video_player_modal.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/championship_name_marquee.dart';
import '../models/community_video_category.dart';

/// Opens a creative Forged-Crystal Share Sheet for a Community Arena clip.
void _showCreativeShareSheet(
  BuildContext context, {
  required String athleteName,
  required String category,
  required String platform,
  required String caption,
  required String rawUrl,
  required String embedUrl,
  required bool isPortrait,
}) {
  HapticFeedback.mediumImpact();
  final targetUrl = rawUrl.isNotEmpty ? rawUrl : embedUrl;
  final formattedDispatch = [
    'Watch $athleteName • $category (${isPortrait ? "9:16 Short" : "16:9 HD"}) on ArmSphere',
    if (caption.trim().isNotEmpty) '"${caption.trim()}"',
    if (targetUrl.isNotEmpty) targetUrl,
  ].join('\n');

  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) {
      return Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1F28),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(
            color: AppTheme.goldPrimary.withValues(alpha: 0.38),
            width: 1.2,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.textMuted.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0x1FD4AF37),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0x66D4AF37)),
                  ),
                  child: const Icon(
                    Icons.share_rounded,
                    color: AppTheme.goldPrimary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'SHARE COMBAT DISPATCH',
                        style: TextStyle(
                          fontFamily: 'Space Grotesk',
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$athleteName • $category (${isPortrait ? "Vertical Short" : "Widescreen Stream"})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Option 1: Copy Formatted ArmSphere Dispatch
            InkWell(
              onTap: () {
                HapticFeedback.lightImpact();
                Clipboard.setData(ClipboardData(text: formattedDispatch));
                Navigator.of(sheetCtx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  CrystalSnackBar(
                    content: const Text('ArmSphere clip dispatch copied — ready to share'),
                    duration: const Duration(seconds: 2),
                    backgroundColor: AppTheme.elevatedSurface,
                  ),
                );
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(
                  color: const Color(0x19D4AF37),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0x73D4AF37)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, color: AppTheme.goldPrimary, size: 19),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SHARE WITH ATHLETE CAPTION & CARD',
                            style: TextStyle(
                              fontFamily: 'Space Grotesk',
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.goldPrimary,
                              letterSpacing: 0.5,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Copies athlete name, category badge, caption, and video link',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: AppTheme.goldPrimary, size: 18),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Option 2: Copy Direct Link Only
            InkWell(
              onTap: () {
                HapticFeedback.lightImpact();
                Clipboard.setData(ClipboardData(text: targetUrl));
                Navigator.of(sheetCtx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  CrystalSnackBar(
                    content: const Text('Direct video link copied to clipboard'),
                    duration: const Duration(seconds: 2),
                    backgroundColor: AppTheme.elevatedSurface,
                  ),
                );
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0x33FFFFFF)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.link_rounded, color: AppTheme.textPrimary, size: 19),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'COPY DIRECT VIDEO LINK',
                            style: TextStyle(
                              fontFamily: 'Space Grotesk',
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            targetUrl.isNotEmpty ? targetUrl : 'Direct stream URL',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.copy_rounded, color: AppTheme.textSecondary, size: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Canary 6: Community Media & Clip Feed Screen (`/community`)
class CommunityFeedScreen extends ConsumerStatefulWidget {
  const CommunityFeedScreen({super.key});

  @override
  ConsumerState<CommunityFeedScreen> createState() => _CommunityFeedScreenState();
}

class _CommunityFeedScreenState extends ConsumerState<CommunityFeedScreen>
    with WidgetsBindingObserver, RouteAware {
  CommunityVideoCategory? _selectedCategory;
  bool _isVerticalClipsMode = false;
  final ValueNotifier<String?> _activeVideoPostId = ValueNotifier<String?>(null);
  final Map<String, GlobalKey> _videoCardKeys = <String, GlobalKey>{};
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

  GlobalKey _keyForPost(String postId) {
    return _videoCardKeys.putIfAbsent(postId, () => GlobalKey());
  }

  void _checkActiveVideoVisibilityOnScroll(ScrollNotification scrollInfo) {
    final activeId = _activeVideoPostId.value;
    if (activeId == null) return;

    // Immediately pause/unmount on fast drags so Android PlatformView never tears
    if (scrollInfo is ScrollUpdateNotification) {
      final delta = (scrollInfo.scrollDelta ?? 0.0).abs();
      if (delta > 22.0) {
        _stopAllActiveVideos();
        return;
      }
    }

    final cardContext = _videoCardKeys[activeId]?.currentContext;
    if (cardContext == null) {
      _stopAllActiveVideos();
      return;
    }
    final renderObj = cardContext.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.attached || !renderObj.hasSize) {
      return;
    }
    final cardTop = renderObj.localToGlobal(Offset.zero).dy;
    final cardHeight = renderObj.size.height;
    if (cardHeight <= 0) return;
    final cardBottom = cardTop + cardHeight;
    final media = MediaQuery.of(context);
    final viewportTop = media.padding.top + 96.0;
    final viewportBottom = media.size.height - kFloatingDockTotalHeight;
    final visibleTop = cardTop < viewportTop ? viewportTop : cardTop;
    final visibleBottom = cardBottom > viewportBottom ? viewportBottom : cardBottom;
    final visibleHeight = (visibleBottom - visibleTop).clamp(0.0, cardHeight);
    final visibleFraction = visibleHeight / cardHeight;
    if (visibleFraction < 0.60) {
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

  @override
  Widget build(BuildContext context) {
    final feedAsync = ref.watch(communityFeedProvider);
    final shellScope = MainShellScope.maybeOf(context);
    final bool insideRootShell = shellScope != null;
    if (shellScope != null &&
        (shellScope.activeTabIndex != 3 || !shellScope.isRootTab) &&
        _activeVideoPostId.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _stopAllActiveVideos();
      });
    }
    final double bottomDockGap = insideRootShell
        ? (kFloatingDockTotalHeight - 34.0)
        : 0.0;

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.community),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                // ========================================================
                // TOP MINIMAL BRAND HEADER + CATEGORY STRIP (FIXED ABOVE VAPOR SCROLL VIEWPORT)
                // ========================================================
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(0x73D4AF37),
                            width: 1.0,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.asset(
                            ArmSphereAssets.teamCrestDefault,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                            semanticLabel:
                                'Official Federation Community Arena',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'COMMUNITY ARENA',
                                maxLines: 1,
                                style: TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const PulseIndicator(
                                    size: 5.0, color: AppTheme.goldPrimary),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    'LIVE FEED',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'Space Grotesk',
                                      color: AppTheme.goldPrimary
                                          .withValues(alpha: 0.95),
                                      fontWeight: FontWeight.w700,
                                      fontSize: 9.5,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      // Direct 1-on-1 Messages Inbox shortcut
                      CrystalIconPillButton(
                        tooltip: 'Direct 1-on-1 Messages',
                        icon: Icons.forum_outlined,
                        iconColor: AppTheme.goldPrimary,
                        iconSize: 18,
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          _stopAllActiveVideos();
                          context.push('/messages');
                        },
                      ),
                      // Mode Toggle: Stream vs Vertical Clips inside 38x38 circular smoked-crystal pill
                      CrystalIconPillButton(
                        tooltip: _isVerticalClipsMode
                            ? 'Stream Card View'
                            : 'Vertical Clip Reels',
                        icon: _isVerticalClipsMode
                            ? Icons.view_agenda_outlined
                            : Icons.play_lesson_outlined,
                        iconColor: _isVerticalClipsMode
                            ? AppTheme.goldPrimary
                            : AppTheme.textPure,
                        iconSize: 18,
                        onPressed: () {
                          _stopAllActiveVideos();
                          setState(() {
                            _isVerticalClipsMode = !_isVerticalClipsMode;
                          });
                        },
                      ),
                      const SizedBox(width: 2),
                      CrystalHeaderActionPill(
                        label: 'POST CLIP',
                        icon: Icons.add,
                        onTap: () {
                          _stopAllActiveVideos();
                          context.push('/community/post/create');
                        },
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 3),
                    itemCount: _filterOptions.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final cat = _filterOptions[index];
                      final isSelected = cat == _selectedCategory;
                      final pillLabel = cat?.label.toUpperCase() ?? 'ALL';
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _activeVideoPostId.value = null;
                          setState(() {
                            _selectedCategory = cat;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0x1FD4AF37)
                                : Colors.transparent,
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSmall),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0x73D4AF37)
                                  : const Color(0x2EFFFFFF),
                              width: isSelected ? 1.2 : 1.0,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            pillLabel,
                            style: TextStyle(
                              fontFamily: 'Space Grotesk',
                              fontSize: 11,
                              fontWeight: isSelected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: isSelected
                                  ? AppTheme.goldPrimary
                                  : const Color(0xFFCBD5E1),
                              letterSpacing: 0.5,
                              shadows: AppTheme.crystalTextShadows,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 4),
                // ========================================================
                // VAPOR-DISSOLVE SCROLL VIEWPORT (TOP & BOTTOM SCROLL HIDING BORDERS)
                // ========================================================
                Expanded(
                  child: _isVerticalClipsMode
                      ? feedAsync.when(
                          loading: () => const Center(
                            child: CircularProgressIndicator(
                              color: AppTheme.goldPrimary,
                            ),
                          ),
                          error: (error, _) => AppErrorView(
                            error: error,
                            title: 'Could not load feed',
                            onRetry: () =>
                                ref.invalidate(communityFeedProvider),
                            showSecondaryAction: false,
                            onSessionExpired: () =>
                                ref.read(authProvider.notifier).logout(),
                          ),
                          data: (allPosts) {
                            final posts = allPosts
                                .where((p) =>
                                    CommunityVideoCategory.matchesFilter(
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
                              onRefresh: () => ref
                                  .read(communityFeedProvider.notifier)
                                  .refresh(),
                              onLoadMore: () => ref
                                  .read(communityFeedProvider.notifier)
                                  .loadMore(),
                            );
                          },
                        )
                      : CrystalVaporDissolve(
                          bottomMargin: bottomDockGap,
                          child: feedAsync.when(
                            loading: () => ListView.separated(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 10, 16, 66),
                              itemCount: 4,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 16),
                              itemBuilder: (_, __) => const RepaintBoundary(
                                child: SkeletonPlaceholder(height: 280),
                              ),
                            ),
                            error: (error, _) => AppErrorView(
                              error: error,
                              title: 'Could not load feed',
                              onRetry: () =>
                                  ref.invalidate(communityFeedProvider),
                              showSecondaryAction: false,
                              onSessionExpired: () =>
                                  ref.read(authProvider.notifier).logout(),
                            ),
                            data: (allPosts) {
                              final posts = allPosts
                                  .where((p) =>
                                      CommunityVideoCategory.matchesFilter(
                                        p['category']?.toString(),
                                        _selectedCategory,
                                      ))
                                  .toList();

                              if (posts.isEmpty) {
                                return SingleChildScrollView(
                                  padding: const EdgeInsets.fromLTRB(
                                      8, 24, 8, 66),
                                  child: AppEmptyState(
                                    icon: Icons.videocam_off_outlined,
                                    title: 'No clips found',
                                    subtitle: _selectedCategory == null
                                        ? 'Be the first to share a training or match video from YouTube, TikTok, or Facebook.'
                                        : 'No clips currently tagged with ${_selectedCategory!.label}. Check back soon or upload one!',
                                    ctaLabel: 'Share a video',
                                    onCtaTap: () => context
                                        .push('/community/post/create'),
                                  ),
                                );
                              }

                              return RefreshIndicator(
                                color: AppTheme.goldPrimary,
                                backgroundColor: AppTheme.cardSurface,
                                onRefresh: () async {
                                  _activeVideoPostId.value = null;
                                  try {
                                    await ref
                                        .read(communityFeedProvider.notifier)
                                        .refresh();
                                  } catch (_) {}
                                },
                                child:
                                    NotificationListener<ScrollNotification>(
                                  onNotification: (scrollInfo) {
                                    _checkActiveVideoVisibilityOnScroll(
                                      scrollInfo,
                                    );
                                    if (scrollInfo.metrics.pixels >=
                                        scrollInfo.metrics.maxScrollExtent -
                                            400) {
                                      ref
                                          .read(communityFeedProvider.notifier)
                                          .loadMore()
                                          .catchError((_) {});
                                    }
                                    return false;
                                  },
                                  child: ListView.separated(
                                    key: const PageStorageKey<String>(
                                        'community_feed_list_view'),
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 10, 16, 66),
                                    itemCount: posts.length,
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(height: 16),
                                    itemBuilder: (context, index) {
                                      final post = posts[index];
                                      final pid = post['id']?.toString() ?? 'idx_$index';
                                      return KeyedSubtree(
                                        key: _keyForPost(pid),
                                        child: _TacticalFeedCard(
                                          post: post,
                                          activeVideoPostId: _activeVideoPostId,
                                        ),
                                      );
                                    },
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
        ],
      ),
    );
  }
}

/// Tactical Feed Card for Stream View (Canary 6 specification)
class _TacticalFeedCard extends ConsumerWidget {
  final Map<String, dynamic> post;
  final ValueNotifier<String?> activeVideoPostId;

  const _TacticalFeedCard({
    required this.post,
    required this.activeVideoPostId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final athlete = post['athlete'] is Map ? post['athlete'] as Map : null;
    final athleteId = athlete?['id']?.toString() ?? post['athleteId']?.toString() ?? '';
    final athleteName = athlete?['displayName']?.toString() ?? 'Athlete';
    final athletePhoto = athlete?['profilePhoto']?.toString() ?? '';
    final country = athlete?['country']?.toString() ?? 'PAK';
    final platform = (post['platform']?.toString() ?? 'YOUTUBE').toUpperCase();
    final rawUrl = post['externalUrl']?.toString() ?? '';
    final embedUrl = EmbedUrlBuilder.getEmbedUrl(rawUrl, platform) ?? rawUrl;
    final rawCategory = post['category']?.toString();
    final resolvedCategory = CommunityVideoCategory.fromWire(rawCategory);
    final category = CommunityVideoCategory.displayLabelFor(rawCategory).toUpperCase();
    final caption = post['caption']?.toString() ?? '';
    final rawDate = post['createdAt']?.toString() ?? '';
    final dateDisplay = rawDate.isNotEmpty ? rawDate.split('T').first : '';
    final postId = post['id']?.toString() ?? '';
    final ytId = EmbedUrlBuilder.extractYouTubeId(rawUrl);
    final thumbnailUrl = ytId != null ? 'https://img.youtube.com/vi/$ytId/hqdefault.jpg' : null;
    final fallbackCombatAsset =
        (resolvedCategory == CommunityVideoCategory.sparring ||
                resolvedCategory == CommunityVideoCategory.technique)
            ? ArmSphereAssets.clipFallbackSparring
            : ArmSphereAssets.clipFallbackMatch;

    return RepaintBoundary(
      child: Container(
        decoration: AppTheme.machinedTitaniumDecoration(radius: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Card Top Row: Athlete Identity + Category Pill
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: athleteId.isEmpty
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              activeVideoPostId.value = null;
                              context.push('/athlete/$athleteId');
                            },
                      borderRadius: BorderRadius.circular(8),
                      child: Row(
                        children: [
                          // Athlete Avatar with 1.5px Gold Ring
                          Container(
                            padding: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: AppTheme.goldPrimary, width: 1.5),
                            ),
                            child: ArmSphereImage.avatar(
                              imageUrl: athletePhoto.isNotEmpty ? athletePhoto : null,
                              initial: athleteName,
                              size: 36,
                              fallbackAsset: ArmSphereAssets.defaultAvatar,
                              cacheWidth: 108,
                              cacheHeight: 108,
                              semanticLabel: 'Profile photo for $athleteName',
                            ),
                          ),
                          const SizedBox(width: 10),
                          // Athlete Details
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: ChampionshipNameMarquee(
                                        name: athleteName,
                                        style: const TextStyle(
                                          fontFamily: 'Space Grotesk',
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: Colors.transparent,
                                        borderRadius: BorderRadius.circular(3),
                                        border: Border.all(color: const Color(0x26FFFFFF), width: 1.0),
                                      ),
                                      child: Text(
                                        country,
                                        style: const TextStyle(
                                          fontFamily: 'Space Grotesk',
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.textMuted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  dateDisplay,
                                  style: const TextStyle(
                                    fontFamily: 'Space Grotesk',
                                    fontSize: 10.5,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                    color: AppTheme.textMuted,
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
                  // Tactical Category Badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: _getCategoryColor(category).withValues(alpha: 0.65),
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _getCategoryColor(category),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          category,
                          style: TextStyle(
                            fontFamily: 'Space Grotesk',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: _getCategoryColor(category),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Caption Section
            if (caption.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Text(
                  caption,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),

            const SizedBox(height: 8),

            // Tactical Inline Video Player (Adaptive 9:16 Portrait Shorts vs 16:9 Widescreen Stream)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: InlineCombatVideoPlayer(
                postId: postId,
                embedUrl: embedUrl,
                rawUrl: rawUrl,
                platform: platform,
                caption: caption,
                thumbnailUrl: thumbnailUrl,
                fallbackAsset: fallbackCombatAsset,
                activePostIdNotifier: activeVideoPostId,
              ),
            ),

            const SizedBox(height: 10),

            // Card Bottom Action Bar: Theater View & Creative Share Capsule (MESSAGE ATHLETE & DOSSIER removed)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
              child: Builder(
                builder: (context) {
                  final isPortraitClip = EmbedUrlBuilder.isPortraitVideo(
                    rawUrl,
                    platform,
                    caption: caption,
                  );
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Left: Theater Mode Launch Pill
                      InkWell(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          if (activeVideoPostId.value == postId) {
                            activeVideoPostId.value = null;
                          }
                          VideoPlayerModal.show(
                            context,
                            embedUrl: embedUrl,
                            rawUrl: rawUrl,
                            platform: platform,
                            caption: caption,
                            isPortrait: isPortraitClip,
                          );
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0x2EFFFFFF)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isPortraitClip
                                    ? Icons.stay_current_portrait_rounded
                                    : Icons.theaters_rounded,
                                size: 14,
                                color: AppTheme.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'THEATER MODE',
                                style: const TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textSecondary,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Right: Creative Championship Share Capsule
                      InkWell(
                        onTap: () => _showCreativeShareSheet(
                          context,
                          athleteName: athleteName,
                          category: category,
                          platform: platform,
                          caption: caption,
                          rawUrl: rawUrl,
                          embedUrl: embedUrl,
                          isPortrait: isPortraitClip,
                        ),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0x26D4AF37),
                                Color(0x0FD4AF37),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0x80D4AF37),
                              width: 1.0,
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.share_rounded,
                                size: 14,
                                color: AppTheme.goldPrimary,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'SHARE CLIP',
                                style: TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.goldPrimary,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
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

/// Fullscreen Vertical Snapping Clip Reels Mode (9:16 Canary 6 Spec)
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
        final athleteId = athlete?['id']?.toString() ?? post['athleteId']?.toString() ?? '';
        final athleteName = athlete?['displayName']?.toString() ?? 'Athlete';
        final athletePhoto = athlete?['profilePhoto']?.toString() ?? '';
        final platform = (post['platform']?.toString() ?? 'YOUTUBE').toUpperCase();
        final rawUrl = post['externalUrl']?.toString() ?? '';
        final embedUrl = EmbedUrlBuilder.getEmbedUrl(rawUrl, platform) ?? rawUrl;
        final rawCategory = post['category']?.toString();
        final resolvedCategory = CommunityVideoCategory.fromWire(rawCategory);
        final category = CommunityVideoCategory.displayLabelFor(rawCategory).toUpperCase();
        final caption = post['caption']?.toString() ?? '';
        final postId = post['id']?.toString() ?? '';
        final ytId = EmbedUrlBuilder.extractYouTubeId(rawUrl);
        final thumbnailUrl = ytId != null ? 'https://img.youtube.com/vi/$ytId/hqdefault.jpg' : null;
        final fallbackCombatAsset = (resolvedCategory == CommunityVideoCategory.sparring ||
                resolvedCategory == CommunityVideoCategory.technique)
            ? ArmSphereAssets.heroGrip
            : ArmSphereAssets.heroArena;

        return RepaintBoundary(
          child: Container(
            color: const Color(0xFF000000),
            child: Stack(
              children: [
                // Inline Video Player Center
                Positioned.fill(
                  child: InlineCombatVideoPlayer(
                    postId: postId,
                    embedUrl: embedUrl,
                    rawUrl: rawUrl,
                    platform: platform,
                    caption: caption,
                    thumbnailUrl: thumbnailUrl,
                    fallbackAsset: fallbackCombatAsset,
                    activePostIdNotifier: widget.activeVideoPostId,
                    isVerticalReel: true,
                  ),
                ),

                // Right Translucent Action Dock (Creative Share Capsule)
                Positioned(
                  right: 20,
                  bottom: MainShellScope.bottomClearance(context, additionalPadding: 86),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0x9904060B),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: const Color(0x73D4AF37),
                        width: 1.0,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.share_rounded, color: AppTheme.goldPrimary, size: 24),
                          tooltip: 'Share Clip',
                          onPressed: () => _showCreativeShareSheet(
                            context,
                            athleteName: athleteName,
                            category: category,
                            platform: platform,
                            caption: caption,
                            rawUrl: rawUrl,
                            embedUrl: embedUrl,
                            isPortrait: true,
                          ),
                        ),
                        const Text(
                          'SHARE',
                          style: TextStyle(
                            fontFamily: 'Space Grotesk',
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.goldPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom Athlete & Technical HUD Overlay
                Positioned(
                  left: 16,
                  right: 86,
                  bottom: MainShellScope.bottomClearance(context, additionalPadding: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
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
                                  Container(
                                    padding: const EdgeInsets.all(1.5),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AppTheme.goldPrimary,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: ArmSphereImage.avatar(
                                      imageUrl: athletePhoto.isNotEmpty
                                          ? athletePhoto
                                          : null,
                                      initial: athleteName,
                                      size: 32,
                                      fallbackAsset: ArmSphereAssets.defaultAvatar,
                                      cacheWidth: 96,
                                      cacheHeight: 96,
                                      semanticLabel: 'Profile photo for $athleteName',
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      athleteName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'Space Grotesk',
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.transparent,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: _getCategoryColor(category), width: 1.0),
                            ),
                            child: Text(
                              category,
                              style: TextStyle(
                                fontFamily: 'Space Grotesk',
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: _getCategoryColor(category),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (caption.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          caption,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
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

String _initial(String? name) {
  final n = (name ?? '').trim();
  return n.isEmpty ? '?' : n[0].toUpperCase();
}

