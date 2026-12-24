import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/mythic_typography.dart';

/// Computes the exact inner scroll viewport height so [maxVisibleItems] cards
/// fit cleanly with [itemSpacing] gaps between them.
double computeDiscoverBoundedViewportHeight({
  required int maxVisibleItems,
  required double estimatedItemHeight,
  double itemSpacing = 8.0,
}) {
  final int safeCount = maxVisibleItems < 1 ? 1 : maxVisibleItems;
  final double safeHeight =
      estimatedItemHeight < 36.0 ? 36.0 : estimatedItemHeight;
  return (safeCount * safeHeight) + ((safeCount - 1) * itemSpacing);
}

/// Computes the 1-indexed inclusive visible window (`start`, `end`) for the
/// compact tabular counter below a scrollable Discover section block.
({int start, int end}) computeDiscoverVisibleWindow({
  required double scrollOffset,
  required double maxScrollExtent,
  required int itemCount,
  required int maxVisibleItems,
}) {
  if (itemCount <= 0) return (start: 0, end: 0);
  if (itemCount <= maxVisibleItems || maxScrollExtent <= 0) {
    return (
      start: 1,
      end: itemCount < maxVisibleItems ? itemCount : maxVisibleItems,
    );
  }
  final double fraction = (scrollOffset / maxScrollExtent).clamp(0.0, 1.0);
  final int maxStartIdx = (itemCount - maxVisibleItems).clamp(0, itemCount - 1);
  final int startIdx = (fraction * maxStartIdx).round().clamp(0, maxStartIdx);
  final int endIdx = (startIdx + maxVisibleItems - 1).clamp(0, itemCount - 1);
  return (start: startIdx + 1, end: endIdx + 1);
}

/// Reusable bounded, independently scrollable section list for Discover blocks.
///
/// - When `itemCount <= maxVisibleItems`: renders a natural shrink-wrapped [Column]
///   so short lists (e.g., 1 venue) never show empty space or capture scroll gestures.
/// - When `itemCount > maxVisibleItems`: renders a lazy [ListView.separated] capped
///   to [maxVisibleItems] visible rows with a themed [RawScrollbar], edge fade scrims,
///   a live tabular range counter (`SHOWING 1–3 OF 120`), and a quick `↑ TOP` button.
///   Scrolling directly over the cards scrolls only this block; scrolling anywhere
///   else on the screen scrolls the outer Discover page.
/// - Zero `BackdropFilter` inside scrollables.
class DiscoverBoundedSectionList extends StatefulWidget {
  final String sectionKey;
  final int itemCount;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final Color accentColor;
  final int maxVisibleItems;
  final double estimatedItemHeight;
  final double itemSpacing;
  final Widget? footer;

  const DiscoverBoundedSectionList({
    super.key,
    required this.sectionKey,
    required this.itemCount,
    required this.itemBuilder,
    required this.accentColor,
    this.maxVisibleItems = 3,
    this.estimatedItemHeight = 68.0,
    this.itemSpacing = 8.0,
    this.footer,
  });

  @override
  State<DiscoverBoundedSectionList> createState() =>
      _DiscoverBoundedSectionListState();
}

class _DiscoverBoundedSectionListState
    extends State<DiscoverBoundedSectionList> {
  late final ScrollController _scrollController;
  bool _canScrollUp = false;
  bool _canScrollDown = true;
  int _windowStart = 1;
  int _windowEnd = 3;

  bool get _isScrollable => widget.itemCount > widget.maxVisibleItems;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController()..addListener(_handleScrollChange);
    _windowEnd = widget.itemCount < widget.maxVisibleItems
        ? widget.itemCount
        : widget.maxVisibleItems;
    _canScrollDown = _isScrollable;
  }

  @override
  void didUpdateWidget(covariant DiscoverBoundedSectionList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemCount != widget.itemCount ||
        oldWidget.maxVisibleItems != widget.maxVisibleItems) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_scrollController.hasClients) {
          final maxExt = _scrollController.position.maxScrollExtent;
          if (_scrollController.offset > maxExt) {
            _scrollController.jumpTo(maxExt);
          }
        }
        _handleScrollChange();
      });
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScrollChange);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScrollChange() {
    if (!mounted) return;
    if (!_isScrollable) {
      if (_canScrollUp || _canScrollDown) {
        setState(() {
          _canScrollUp = false;
          _canScrollDown = false;
          _windowStart = widget.itemCount > 0 ? 1 : 0;
          _windowEnd = widget.itemCount;
        });
      }
      return;
    }

    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final bool up = pos.pixels > 4.0;
    final bool down = pos.pixels < (pos.maxScrollExtent - 4.0);
    final window = computeDiscoverVisibleWindow(
      scrollOffset: pos.pixels,
      maxScrollExtent: pos.maxScrollExtent,
      itemCount: widget.itemCount,
      maxVisibleItems: widget.maxVisibleItems,
    );

    if (up != _canScrollUp ||
        down != _canScrollDown ||
        window.start != _windowStart ||
        window.end != _windowEnd) {
      setState(() {
        _canScrollUp = up;
        _canScrollDown = down;
        _windowStart = window.start;
        _windowEnd = window.end;
      });
    }
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    HapticFeedback.selectionClick();
    final duration =
        ReducedMotion.duration(context, const Duration(milliseconds: 280));
    if (duration == Duration.zero) {
      _scrollController.jumpTo(0.0);
    } else {
      _scrollController.animateTo(
        0.0,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);

    // Short list (1..maxVisibleItems): shrink-wrap naturally with zero scroll trap.
    if (!_isScrollable) {
      return Column(
        key: ValueKey<String>('discover_static_list_${widget.sectionKey}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < widget.itemCount; i++) ...[
            if (i > 0) SizedBox(height: widget.itemSpacing),
            widget.itemBuilder(context, i),
          ],
          if (widget.footer != null) widget.footer!,
        ],
      );
    }

    final double viewportHeight = computeDiscoverBoundedViewportHeight(
      maxVisibleItems: widget.maxVisibleItems,
      estimatedItemHeight: widget.estimatedItemHeight,
      itemSpacing: widget.itemSpacing,
    );
    final int remainingCount =
        (widget.itemCount - _windowEnd).clamp(0, widget.itemCount);
    final bool showTopHint = _canScrollUp;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: viewportHeight,
          child: Stack(
            children: [
              RawScrollbar(
                controller: _scrollController,
                thumbVisibility: true,
                trackVisibility: true,
                interactive: true,
                thickness: 3.5,
                radius: const Radius.circular(99),
                thumbColor: widget.accentColor.withValues(alpha: 0.65),
                trackColor: tokens.cardBorder.withValues(alpha: 0.35),
                trackRadius: const Radius.circular(99),
                padding: const EdgeInsets.only(right: 1, top: 2, bottom: 2),
                child: ListView.separated(
                  key: ValueKey<String>(
                    'discover_bounded_list_${widget.sectionKey}',
                  ),
                  controller: _scrollController,
                  primary: false,
                  padding: const EdgeInsets.only(right: 10),
                  physics: const ClampingScrollPhysics(),
                  itemCount: widget.itemCount,
                  separatorBuilder: (_, __) =>
                      SizedBox(height: widget.itemSpacing),
                  itemBuilder: widget.itemBuilder,
                ),
              ),
              if (_canScrollUp)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 10,
                  height: 16,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            tokens.denseCardSurface,
                            tokens.denseCardSurface.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (_canScrollDown)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 10,
                  height: 20,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            tokens.denseCardSurface,
                            tokens.denseCardSurface.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.accentColor,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: TabularMetricText(
                      'SHOWING $_windowStart–$_windowEnd OF ${widget.itemCount}',
                      key: ValueKey<String>(
                        'discover_bounded_counter_${widget.sectionKey}',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontMono,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (showTopHint)
              InkWell(
                key: ValueKey<String>(
                  'discover_bounded_top_${widget.sectionKey}',
                ),
                onTap: _scrollToTop,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.recessedSurface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: widget.accentColor.withValues(alpha: 0.45),
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.keyboard_arrow_up_rounded,
                        size: 13,
                        color: widget.accentColor,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        'TOP',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: widget.accentColor,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (remainingCount > 0)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'SCROLL · +$remainingCount MORE',
                    style: TextStyle(
                      fontFamily: AppTheme.fontMono,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: widget.accentColor.withValues(alpha: 0.92),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 13,
                    color: widget.accentColor.withValues(alpha: 0.92),
                  ),
                ],
              ),
          ],
        ),
        if (widget.footer != null) widget.footer!,
      ],
    );
  }
}
