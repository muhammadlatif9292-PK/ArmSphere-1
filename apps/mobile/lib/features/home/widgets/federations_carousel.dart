import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/organization_crest_avatar.dart';
import '../../../core/widgets/status_chip.dart';

/// Resolves a responsive card height so enlarged accessibility font scales
/// never trigger `RenderFlex` overflow inside the horizontal carousel viewport.
double computeFederationsCarouselHeight(BuildContext context) {
  final double scale = MediaQuery.textScalerOf(context).scale(1.0);
  if (scale <= 1.0) return 164.0;
  return 164.0 + ((scale - 1.0).clamp(0.0, 1.4) * 96.0);
}

/// Custom scroll behavior enabling smooth mouse, trackpad, stylus, and touch
/// swiping inside the Federations & Leagues carousel across mobile and web.
class _CarouselDragScrollBehavior extends MaterialScrollBehavior {
  const _CarouselDragScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };
}

/// Swipeable horizontal deck carousel for the **Federations & Leagues** section
/// inside the Discover & Explore screen.
///
/// Design highlights:
/// - **1 organization:** renders a clean full-width card (no empty track or dead dots).
/// - **2+ organizations:** snaps smoothly left-to-right with `BouncingScrollPhysics`,
///   inviting peek previews of adjacent cards, subtle scale/opacity depth, gentle
///   horizontal crest/watermark parallax, luminous active pill indicator, tabular
///   counter (`01 / 04`), and prev/next chevron controls.
/// - Zero `BackdropFilter`, 100% dual-theme (`Classic Arena` / `Forged Mythic`),
///   and fully honors `MediaQuery.disableAnimationsOf`.
class FederationsCarousel extends StatefulWidget {
  final List<Map<String, dynamic>> organizations;
  final ValueChanged<String> onOpenOrganization;

  const FederationsCarousel({
    super.key,
    required this.organizations,
    required this.onOpenOrganization,
  });

  @override
  State<FederationsCarousel> createState() => _FederationsCarouselState();
}

class _FederationsCarouselState extends State<FederationsCarousel> {
  static const double _kViewportFraction = 0.86;
  static const int _kMaxVisibleDots = 7;

  late final PageController _pageController;
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(
      viewportFraction: _kViewportFraction,
      keepPage: false,
    );
  }

  @override
  void didUpdateWidget(covariant FederationsCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.organizations.isEmpty) {
      _activeIndex = 0;
      return;
    }
    final int maxIndex = widget.organizations.length - 1;
    if (_activeIndex > maxIndex) {
      _activeIndex = maxIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_pageController.hasClients) return;
        _pageController.jumpToPage(_activeIndex);
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    final int count = widget.organizations.length;
    if (index < 0 || index >= count) return;
    HapticFeedback.selectionClick();
    if (_activeIndex != index) {
      setState(() => _activeIndex = index);
    }
    if (!_pageController.hasClients) return;
    if (ReducedMotion.isReduced(context)) {
      _pageController.jumpToPage(index);
    } else {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> orgs = widget.organizations;
    if (orgs.isEmpty) return const SizedBox.shrink();

    final ArmSphereThemeTokens tokens = ArmSphereThemeTokens.of(context);
    final bool reduceMotion = ReducedMotion.isReduced(context);
    final int count = orgs.length;
    final int safeIndex = _activeIndex.clamp(0, count - 1);

    if (count == 1) {
      return Padding(
        key: const ValueKey<String>('federations_carousel_single'),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: _FederationCarouselCard(
          org: orgs.first,
          tokens: tokens,
          isActive: true,
          parallaxOffset: 0.0,
          reduceMotion: reduceMotion,
          onTap: () {
            final id = (orgs.first['id'] ?? '').toString().trim();
            if (id.isNotEmpty) widget.onOpenOrganization(id);
          },
        ),
      );
    }

    final double carouselHeight = computeFederationsCarouselHeight(context);

    return Column(
      key: const ValueKey<String>('federations_carousel'),
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: carouselHeight,
          child: ScrollConfiguration(
            behavior: const _CarouselDragScrollBehavior(),
            child: PageView.builder(
              key: const ValueKey<String>('federations_carousel_pageview'),
              controller: _pageController,
              itemCount: count,
              padEnds: true,
              physics: const BouncingScrollPhysics(),
              onPageChanged: (index) {
                if (_activeIndex != index) {
                  HapticFeedback.selectionClick();
                  setState(() => _activeIndex = index);
                }
              },
              itemBuilder: (context, index) {
                final org = orgs[index];
                final id = (org['id'] ?? '').toString().trim();

                final Widget staticCard = Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: _FederationCarouselCard(
                    org: org,
                    tokens: tokens,
                    isActive: index == safeIndex,
                    parallaxOffset: 0.0,
                    reduceMotion: reduceMotion,
                    onTap: () {
                      if (id.isNotEmpty) widget.onOpenOrganization(id);
                    },
                  ),
                );

                if (reduceMotion) return staticCard;

                return AnimatedBuilder(
                  animation: _pageController,
                  builder: (context, _) {
                    double signedDelta = (index - safeIndex).toDouble();
                    if (_pageController.hasClients &&
                        _pageController.position.haveDimensions) {
                      final double page = _pageController.page ??
                          _pageController.initialPage.toDouble();
                      signedDelta = index - page;
                    }
                    final double absDelta = signedDelta.abs().clamp(0.0, 1.0);
                    final double scale = 1.0 - (absDelta * 0.055);
                    final double opacity = 1.0 - (absDelta * 0.24);
                    final double parallax =
                        (signedDelta.clamp(-1.0, 1.0)) * 10.0;
                    final bool isFocused = absDelta < 0.35;

                    return Transform.scale(
                      scale: scale,
                      alignment: Alignment.center,
                      child: Opacity(
                        opacity: opacity,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: _FederationCarouselCard(
                            org: org,
                            tokens: tokens,
                            isActive: isFocused,
                            parallaxOffset: parallax,
                            reduceMotion: reduceMotion,
                            onTap: () {
                              if (id.isNotEmpty) widget.onOpenOrganization(id);
                            },
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              // Compact tabular slide counter (01 / 04)
              TabularMetricText(
                '${(safeIndex + 1).toString().padLeft(2, '0')} / ${count.toString().padLeft(2, '0')}',
                key: const ValueKey<String>('federations_carousel_counter'),
                style: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: tokens.primaryAccentLight,
                ),
              ),
              const SizedBox(width: 8),
              // Center luminous pill/dot pagination (capped window for large lists)
              Expanded(
                child: _buildDotStrip(
                  tokens: tokens,
                  count: count,
                  activeIndex: safeIndex,
                  reduceMotion: reduceMotion,
                ),
              ),
              const SizedBox(width: 8),
              // Subtle Prev / Next stepper buttons for one-hand & web navigation
              _CarouselStepButton(
                key: const ValueKey<String>('federations_carousel_prev'),
                icon: Icons.chevron_left_rounded,
                tooltip: 'Previous organization',
                enabled: safeIndex > 0,
                tokens: tokens,
                onTap: () => _goToPage(safeIndex - 1),
              ),
              const SizedBox(width: 6),
              _CarouselStepButton(
                key: const ValueKey<String>('federations_carousel_next'),
                icon: Icons.chevron_right_rounded,
                tooltip: 'Next organization',
                enabled: safeIndex < count - 1,
                tokens: tokens,
                onTap: () => _goToPage(safeIndex + 1),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDotStrip({
    required ArmSphereThemeTokens tokens,
    required int count,
    required int activeIndex,
    required bool reduceMotion,
  }) {
    final int windowSize = count <= _kMaxVisibleDots ? count : _kMaxVisibleDots;
    int start = 0;
    if (count > _kMaxVisibleDots) {
      start = (activeIndex - (_kMaxVisibleDots ~/ 2))
          .clamp(0, count - _kMaxVisibleDots);
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int offset = 0; offset < windowSize; offset++) ...[
          if (offset > 0) const SizedBox(width: 5),
          Builder(
            builder: (context) {
              final int dotIndex = start + offset;
              final bool isActive = dotIndex == activeIndex;
              final bool isEdgeClipped = count > _kMaxVisibleDots &&
                  ((offset == 0 && start > 0) ||
                      (offset == windowSize - 1 &&
                          start + windowSize < count));
              return Semantics(
                button: true,
                selected: isActive,
                label: 'Organization ${dotIndex + 1} of $count',
                child: GestureDetector(
                  key: ValueKey<String>('federations_carousel_dot_$dotIndex'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _goToPage(dotIndex),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: AnimatedContainer(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      width: isActive ? 20.0 : (isEdgeClipped ? 4.5 : 6.0),
                      height: isActive ? 6.0 : (isEdgeClipped ? 4.5 : 6.0),
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusCircular),
                        color: isActive
                            ? tokens.primaryAccent
                            : tokens.textMuted.withValues(alpha: 0.42),
                        boxShadow: isActive
                            ? <BoxShadow>[
                                BoxShadow(
                                  color: tokens.primaryAccent
                                      .withValues(alpha: 0.48),
                                  blurRadius: 8,
                                  spreadRadius: 0.5,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _FederationCarouselCard extends StatelessWidget {
  final Map<String, dynamic> org;
  final ArmSphereThemeTokens tokens;
  final bool isActive;
  final double parallaxOffset;
  final bool reduceMotion;
  final VoidCallback onTap;

  const _FederationCarouselCard({
    required this.org,
    required this.tokens,
    required this.isActive,
    required this.parallaxOffset,
    required this.reduceMotion,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final String name = ArmSphereFormatters.formatOrganizationName(
      org['name']?.toString(),
      fallback: 'Organization',
    );
    final String country = (org['country'] ?? 'PK').toString().trim();
    final String city = (org['city'] ?? '').toString().trim();
    final String locationMeta =
        <String>[city, country].where((p) => p.isNotEmpty).join(' • ');
    final int activeCount = (org['activeEventsCount'] as num?)?.toInt() ?? 0;
    final String eventLabel = activeCount == 1
        ? '1 ACTIVE EVENT'
        : '$activeCount ACTIVE EVENTS';

    final Color borderColor = isActive
        ? tokens.primaryAccent.withValues(alpha: tokens.isLight ? 0.72 : 0.68)
        : tokens.cardBorder;

    return AnimatedContainer(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        boxShadow: isActive
            ? <BoxShadow>[
                BoxShadow(
                  color: tokens.primaryAccent
                      .withValues(alpha: tokens.isLight ? 0.14 : 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                  spreadRadius: -4,
                ),
              ]
            : const <BoxShadow>[],
      ),
      child: ForgedSurfaceCard(
        key: ValueKey<String>(
          'federations_carousel_card_${(org['id'] ?? name).toString()}',
        ),
        onTap: onTap,
        semanticLabel: '$name, $eventLabel',
        borderColor: borderColor,
        edgeAccentColor: isActive ? tokens.primaryAccent : null,
        borderRadius: AppTheme.radiusLarge,
        enableTilt: false,
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge - 1),
          child: Stack(
            children: [
              // Subtle ambient metallic corner glow on active card
              Positioned(
                top: -28,
                right: -24,
                child: IgnorePointer(
                  child: Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: <Color>[
                          tokens.primaryAccent.withValues(
                            alpha: isActive ? 0.16 : 0.05,
                          ),
                          tokens.primaryAccent.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Subtle watermarked shield with horizontal parallax drift
              Positioned(
                right: -8 - parallaxOffset,
                bottom: -14,
                child: IgnorePointer(
                  child: Icon(
                    Icons.shield_outlined,
                    size: 76,
                    color: tokens.primaryAccent.withValues(
                      alpha: isActive ? 0.08 : 0.035,
                    ),
                  ),
                ),
              ),
              // Main content layout
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Transform.translate(
                          offset: Offset(-parallaxOffset * 0.45, 0),
                          child: OrganizationCrestAvatar(
                            logoUrl: org['logoUrl']?.toString(),
                            organizationName: name,
                            abbreviation:
                                (org['abbreviation'] ?? org['shortCode'])
                                    ?.toString(),
                            size: 46,
                            showGlow: isActive && !reduceMotion,
                            borderColor: tokens.primaryAccent.withValues(
                              alpha: isActive ? 0.85 : 0.45,
                            ),
                            borderWidth: isActive ? 1.5 : 1.1,
                            enableFullScreenViewer: true,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: StaticSafeNameText(
                                      name,
                                      maxLines: 2,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                        height: 1.18,
                                        color: tokens.textPrimary,
                                        letterSpacing: 0.1,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Padding(
                                    padding: const EdgeInsets.only(top: 1),
                                    child: Icon(
                                      Icons.verified_rounded,
                                      color: tokens.primaryAccent,
                                      size: 16,
                                    ),
                                  ),
                                ],
                              ),
                              if (locationMeta.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.location_on_outlined,
                                      size: 12,
                                      color: tokens.textMuted,
                                    ),
                                    const SizedBox(width: 3),
                                    Expanded(
                                      child: Text(
                                        locationMeta,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w500,
                                          color: tokens.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.only(top: 10),
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: tokens.cardBorder.withValues(alpha: 0.72),
                            width: 1.0,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: StatusChip(
                                label: eventLabel,
                                color: activeCount > 0
                                    ? tokens.semanticEmerald
                                    : tokens.textSecondary,
                                icon: Icons.emoji_events_outlined,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: isActive
                                  ? tokens.primaryAccent.withValues(
                                      alpha: tokens.isLight ? 0.14 : 0.18,
                                    )
                                  : tokens.recessedSurface,
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusSmall),
                              border: Border.all(
                                color: tokens.primaryAccent.withValues(
                                  alpha: isActive ? 0.55 : 0.25,
                                ),
                                width: 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'EXPLORE',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 10,
                                    letterSpacing: 0.5,
                                    color: tokens.primaryAccent,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 12,
                                  color: tokens.primaryAccent,
                                ),
                              ],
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
        ),
      ),
    );
  }
}

class _CarouselStepButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final ArmSphereThemeTokens tokens;
  final VoidCallback onTap;

  const _CarouselStepButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color fg = enabled
        ? tokens.primaryAccent
        : tokens.textMuted.withValues(alpha: 0.35);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          child: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: enabled
                  ? tokens.recessedSurface
                  : tokens.recessedSurface.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              border: Border.all(
                color: enabled
                    ? tokens.primaryAccent.withValues(alpha: 0.42)
                    : tokens.cardBorder.withValues(alpha: 0.55),
                width: 1.0,
              ),
            ),
            child: Icon(icon, size: 16, color: fg),
          ),
        ),
      ),
    );
  }
}
