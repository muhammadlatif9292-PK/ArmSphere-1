import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../motion_lab_models.dart';

/// Variants for the `Nav` experiment stage.
const List<MotionLabVariantOption> kNavLabVariants = <MotionLabVariantOption>[
  MotionLabVariantOption(
    code: 'A',
    label: 'Instant Fade',
    readout: MotionLabReadout(
      curveName: 'easeOut',
      baseDurationMs: 120,
      hapticLabel: 'selectionClick',
    ),
  ),
  MotionLabVariantOption(
    code: 'B',
    label: 'Strap-Cinch',
    isRecommended: true,
    readout: MotionLabReadout(
      curveName: 'Cubic(0.22,1,0.36,1)',
      baseDurationMs: 200,
      hapticLabel: 'selectionClick',
      note: 'Micro-slide + pill',
    ),
  ),
  MotionLabVariantOption(
    code: 'C',
    label: 'Full Slide',
    readout: MotionLabReadout(
      curveName: 'easeInOutCubic',
      baseDurationMs: 300,
      hapticLabel: 'selectionClick',
    ),
  ),
];

/// Interactive mini 5-tab Floating Bottom Dock + Mini Nested Push simulator.
class NavMotionExperiment extends StatefulWidget {
  final MotionLabConfig config;

  const NavMotionExperiment({super.key, required this.config});

  @override
  State<NavMotionExperiment> createState() => _NavMotionExperimentState();
}

class _NavMotionExperimentState extends State<NavMotionExperiment>
    with SingleTickerProviderStateMixin {
  static const List<({String label, IconData icon, String summary})> _tabs = [
    (label: 'Arena', icon: Icons.shield_outlined, summary: 'Top ranked matchups & readiness'),
    (label: 'Discover', icon: Icons.explore_outlined, summary: 'Regional hubs & rising athletes'),
    (label: 'Events', icon: Icons.emoji_events_outlined, summary: 'Upcoming sanctioned tables'),
    (label: 'Community', icon: Icons.forum_outlined, summary: 'Clips, pulls & gym updates'),
    (label: 'Passport', icon: Icons.badge_outlined, summary: 'Division & verified credential'),
  ];

  int _tabIndex = 0;
  int _prevTabIndex = 0;
  bool _showDetail = false;
  int _pushMode = 0; // 0 = Clean 20px Slide-Fade (default), 1 = Depth Recede
  late final AnimationController _pushController;

  @override
  void initState() {
    super.initState();
    _pushController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
  }

  @override
  void didUpdateWidget(covariant NavMotionExperiment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.replayToken != widget.config.replayToken) {
      _replaySequence();
    }
  }

  Future<void> _replaySequence() async {
    if (_showDetail) {
      _pushController.duration = widget.config.scaleDuration(_pushMode == 0 ? 220 : 240);
      _pushController.reset();
      if (widget.config.effectiveReducedMotion) {
        _pushController.value = 1.0;
      } else {
        await _pushController.forward();
      }
      return;
    }
    setState(() {
      _prevTabIndex = _tabIndex;
      _tabIndex = (_tabIndex + 1) % _tabs.length;
    });
    await widget.config.triggerSelectionHaptic();
  }

  void _selectTab(int next) {
    if (next == _tabIndex && !_showDetail) return;
    setState(() {
      _showDetail = false;
      _prevTabIndex = _tabIndex;
      _tabIndex = next;
    });
    _pushController.value = 0.0;
    widget.config.triggerSelectionHaptic();
  }

  void _togglePushDetail() {
    final nextShow = !_showDetail;
    setState(() => _showDetail = nextShow);
    _pushController.duration = widget.config.scaleDuration(_pushMode == 0 ? 220 : 240);
    widget.config.triggerSelectionHaptic();
    if (widget.config.effectiveReducedMotion) {
      _pushController.value = nextShow ? 1.0 : 0.0;
    } else if (nextShow) {
      _pushController.forward(from: 0.0);
    } else {
      _pushController.reverse(from: 1.0);
    }
  }

  @override
  void dispose() {
    _pushController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final variant = widget.config.variantIndex;
    final baseMs = variant == 0 ? 120 : (variant == 1 ? 200 : 300);
    final duration = widget.config.scaleDuration(baseMs);
    final direction = _tabIndex >= _prevTabIndex ? 1.0 : -1.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Nested push mode toggles
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              children: [
                MotionLabPill(
                  buttonKey: const ValueKey('nav_push_mode_slide'),
                  label: 'Push A: 20px',
                  selected: _pushMode == 0,
                  showRecommendedDot: true,
                  onTap: () => setState(() => _pushMode = 0),
                ),
                MotionLabPill(
                  buttonKey: const ValueKey('nav_push_mode_recede'),
                  label: 'Push B: Recede',
                  selected: _pushMode == 1,
                  onTap: () => setState(() => _pushMode = 1),
                ),
              ],
            ),
            MotionLabPill(
              buttonKey: const ValueKey('nav_toggle_detail_btn'),
              label: _showDetail ? 'Back to Arena' : 'Push Detail',
              selected: _showDetail,
              onTap: _togglePushDetail,
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Mini screen viewport frame
        Container(
          height: 184,
          decoration: BoxDecoration(
            color: tokens.canvas.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.cardBorder.withValues(alpha: 0.85)),
          ),
          clipBehavior: Clip.antiAlias,
          child: AnimatedBuilder(
            animation: _pushController,
            builder: (context, child) {
              final t = CurvedAnimation(
                parent: _pushController,
                curve: MotionLabCurves.ironSettle,
              ).value;
              final baseScale = _pushMode == 1 ? (1.0 - 0.03 * t) : 1.0;
              final baseDim = _pushMode == 1 ? (0.38 * t) : 0.0;
              final slideDx = _pushMode == 0 ? 20.0 * (1.0 - t) : 34.0 * (1.0 - t);

              return Stack(
                fit: StackFit.expand,
                children: [
                  Transform.scale(
                    scale: baseScale,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        child!,
                        if (baseDim > 0.001)
                          ColoredBox(
                            color: Colors.black.withValues(alpha: baseDim),
                          ),
                      ],
                    ),
                  ),
                  if (t > 0.001)
                    Transform.translate(
                      offset: Offset(slideDx, 0),
                      child: Opacity(
                        opacity: t.clamp(0.0, 1.0),
                        child: Container(
                          color: tokens.modalSurface,
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  GestureDetector(
                                    onTap: _togglePushDetail,
                                    child: Icon(
                                      Icons.arrow_back_ios_new_rounded,
                                      size: 16,
                                      color: tokens.primaryAccentLight,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Event Detail (Mock)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPure,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              ForgedSurfaceCard(
                                dense: true,
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Punjab Invitational Cup',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPure,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _pushMode == 0
                                          ? 'Variant A: Clean 20px slide-fade (220 ms)'
                                          : 'Variant B: Depth recede 1.0 -> 0.97× + dim (240 ms)',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontBody,
                                        fontSize: 11,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
              child: Column(
                children: [
                  Expanded(
                    child: ClipRect(
                      child: AnimatedSwitcher(
                        duration: duration,
                        switchInCurve: variant == 0
                            ? Curves.easeOut
                            : (variant == 1
                                ? MotionLabCurves.strapCinch
                                : Curves.easeInOutCubic),
                        switchOutCurve: Curves.easeOut,
                        transitionBuilder: (child, anim) {
                          if (variant == 0 || widget.config.effectiveReducedMotion) {
                            return FadeTransition(opacity: anim, child: child);
                          }
                          final slideOffset = variant == 1 ? 0.08 : 0.85;
                          final isEntering = child.key == ValueKey<int>(_tabIndex);
                          final begin = isEntering
                              ? Offset(direction * slideOffset, 0)
                              : Offset(-direction * slideOffset, 0);
                          return FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: begin,
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          );
                        },
                        child: SizedBox.expand(
                          key: ValueKey<int>(_tabIndex),
                          child: ForgedSurfaceCard(
                            dense: true,
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      _tabs[_tabIndex].icon,
                                      size: 18,
                                      color: tokens.primaryAccentLight,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '${_tabs[_tabIndex].label} View',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.textPure,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _tabs[_tabIndex].summary,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontBody,
                                    fontSize: 11.5,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Mini 5-tab floating capsule dock with strap-cinch pill
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final tabWidth = constraints.maxWidth / _tabs.length;
                      return Container(
                        height: 46,
                        decoration: BoxDecoration(
                          color: tokens.navCapsuleFill,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: tokens.navCapsuleBorder),
                        ),
                        child: Stack(
                          children: [
                            if (variant == 1 && !widget.config.effectiveReducedMotion)
                              AnimatedPositioned(
                                duration: duration,
                                curve: MotionLabCurves.strapCinch,
                                left: _tabIndex * tabWidth + 4,
                                top: 5,
                                bottom: 5,
                                width: (tabWidth - 8).clamp(24.0, 200.0),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: tokens.navActiveFill,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: tokens.navActiveBorder.withValues(alpha: 0.72),
                                    ),
                                  ),
                                ),
                              )
                            else
                              Positioned(
                                left: _tabIndex * tabWidth + 4,
                                top: 5,
                                bottom: 5,
                                width: (tabWidth - 8).clamp(24.0, 200.0),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: tokens.navActiveFill,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: tokens.navActiveBorder.withValues(alpha: 0.65),
                                    ),
                                  ),
                                ),
                              ),
                            Row(
                              children: List.generate(_tabs.length, (i) {
                                final active = i == _tabIndex;
                                return Expanded(
                                  child: InkWell(
                                    key: ValueKey<String>('nav_tab_$i'),
                                    borderRadius: BorderRadius.circular(18),
                                    onTap: () => _selectTab(i),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          _tabs[i].icon,
                                          size: 16,
                                          color: active
                                              ? tokens.navActiveIcon
                                              : tokens.navInactiveIcon,
                                        ),
                                        const SizedBox(height: 2),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            _tabs[i].label,
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 8.5,
                                              fontWeight: active
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: active
                                                  ? tokens.navActiveIcon
                                                  : tokens.navInactiveIcon,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
