import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../motion_lab_models.dart';

/// Variants for the `Overlays` experiment stage.
const List<MotionLabVariantOption> kOverlaysLabVariants = <MotionLabVariantOption>[
  MotionLabVariantOption(
    code: 'A',
    label: 'Basic',
    readout: MotionLabReadout(
      curveName: 'linear / instant',
      baseDurationMs: 180,
      hapticLabel: 'selectionClick',
    ),
  ),
  MotionLabVariantOption(
    code: 'B',
    label: 'Weighted Rise',
    isRecommended: true,
    readout: MotionLabReadout(
      curveName: 'Cubic(0.16,1,0.3,1)',
      baseDurationMs: 220,
      hapticLabel: 'selectionClick',
      note: '0.985× recede + drag',
    ),
  ),
];

/// Mini interactive simulator for:
/// - `Log PR` Bottom Sheet (linear vs weighted rise + background recede + 1:1 drag dismiss)
/// - `Log Out` Dialog (fade only vs controlled settle 0.96 -> 1.0, 190 ms)
/// - `Rulebook` Accordion (instant toggle vs hydraulic height ease + 180° chevron, 220 ms)
class OverlaysMotionExperiment extends StatefulWidget {
  final MotionLabConfig config;

  const OverlaysMotionExperiment({super.key, required this.config});

  @override
  State<OverlaysMotionExperiment> createState() =>
      _OverlaysMotionExperimentState();
}

class _OverlaysMotionExperimentState extends State<OverlaysMotionExperiment>
    with TickerProviderStateMixin {
  late final AnimationController _sheetController;
  late final AnimationController _dialogController;
  bool _sheetOpen = false;
  bool _dialogOpen = false;
  bool _accordionOpen = false;
  double _dragOffset = 0.0;

  @override
  void initState() {
    super.initState();
    _sheetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _dialogController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
    );
  }

  @override
  void didUpdateWidget(covariant OverlaysMotionExperiment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.replayToken != widget.config.replayToken) {
      _toggleSheet();
    }
  }

  void _toggleSheet() {
    final next = !_sheetOpen;
    setState(() {
      _dialogOpen = false;
      _sheetOpen = next;
      _dragOffset = 0.0;
    });
    _dialogController.value = 0.0;
    _sheetController.duration =
        widget.config.scaleDuration(widget.config.variantIndex == 0 ? 180 : 240);
    widget.config.triggerSelectionHaptic();
    if (widget.config.effectiveReducedMotion) {
      _sheetController.value = next ? 1.0 : 0.0;
    } else if (next) {
      _sheetController.forward(from: 0.0);
    } else {
      _sheetController.reverse(from: 1.0);
    }
  }

  void _toggleDialog() {
    final next = !_dialogOpen;
    setState(() {
      _sheetOpen = false;
      _dialogOpen = next;
      _dragOffset = 0.0;
    });
    _sheetController.value = 0.0;
    _dialogController.duration =
        widget.config.scaleDuration(widget.config.variantIndex == 0 ? 140 : 190);
    widget.config.triggerSelectionHaptic();
    if (widget.config.effectiveReducedMotion) {
      _dialogController.value = next ? 1.0 : 0.0;
    } else if (next) {
      _dialogController.forward(from: 0.0);
    } else {
      _dialogController.reverse(from: 1.0);
    }
  }

  void _toggleAccordion() {
    setState(() => _accordionOpen = !_accordionOpen);
    widget.config.triggerSelectionHaptic();
  }

  @override
  void dispose() {
    _sheetController.dispose();
    _dialogController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final weighted = widget.config.variantIndex == 1;
    final accDuration = weighted
        ? widget.config.scaleDuration(220)
        : Duration.zero;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Trigger pills
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            MotionLabPill(
              buttonKey: const ValueKey('overlays_toggle_sheet_btn'),
              label: _sheetOpen ? 'Close Sheet' : 'Log PR Sheet',
              selected: _sheetOpen,
              onTap: _toggleSheet,
            ),
            MotionLabPill(
              buttonKey: const ValueKey('overlays_toggle_dialog_btn'),
              label: _dialogOpen ? 'Close Dialog' : 'Log Out Dialog',
              selected: _dialogOpen,
              onTap: _toggleDialog,
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Mini Overlay Viewport Stage
        Container(
          height: 162,
          decoration: BoxDecoration(
            color: tokens.canvas.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.cardBorder.withValues(alpha: 0.85)),
          ),
          clipBehavior: Clip.antiAlias,
          child: AnimatedBuilder(
            animation: Listenable.merge([_sheetController, _dialogController]),
            builder: (context, child) {
              final sheetT = (weighted && !widget.config.effectiveReducedMotion)
                  ? MotionLabCurves.ironSettle.transform(_sheetController.value)
                  : _sheetController.value;
              final dialogT = (weighted && !widget.config.effectiveReducedMotion)
                  ? MotionLabCurves.ironSettle.transform(_dialogController.value)
                  : _dialogController.value;
              final anyOverlay = (sheetT > 0.001) || (dialogT > 0.001);
              final bgScale = weighted ? (1.0 - 0.015 * sheetT) : 1.0;

              return Stack(
                fit: StackFit.expand,
                children: [
                  Transform.scale(
                    scale: bgScale,
                    child: child,
                  ),
                  if (anyOverlay)
                    GestureDetector(
                      onTap: () {
                        if (_sheetOpen) _toggleSheet();
                        if (_dialogOpen) _toggleDialog();
                      },
                      child: ColoredBox(
                        color: Colors.black.withValues(
                          alpha: 0.56 *
                              (sheetT > dialogT ? sheetT : dialogT).clamp(0.0, 1.0),
                        ),
                      ),
                    ),
                  // Mini Log PR Bottom Sheet with 1:1 vertical drag dismiss
                  if (sheetT > 0.001)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Transform.translate(
                        offset: Offset(
                          0,
                          (1.0 - sheetT) * 130.0 + _dragOffset.clamp(0.0, 130.0),
                        ),
                        child: GestureDetector(
                          onVerticalDragUpdate: weighted
                              ? (d) {
                                  setState(() {
                                    _dragOffset = (_dragOffset + d.delta.dy)
                                        .clamp(0.0, 120.0);
                                  });
                                }
                              : null,
                          onVerticalDragEnd: weighted
                              ? (d) {
                                  if (_dragOffset > 42 ||
                                      (d.primaryVelocity ?? 0) > 260) {
                                    _toggleSheet();
                                  } else {
                                    setState(() => _dragOffset = 0.0);
                                  }
                                }
                              : null,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                            decoration: BoxDecoration(
                              color: tokens.modalSurface,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(18),
                              ),
                              border: Border.all(
                                color: tokens.primaryAccent.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Center(
                                  child: Container(
                                    width: 34,
                                    height: 4,
                                    margin: const EdgeInsets.only(bottom: 10),
                                    decoration: BoxDecoration(
                                      color: tokens.textMuted.withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                ),
                                Text(
                                  'Log Personal Record',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPure,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  weighted
                                      ? 'Weighted rise • 0.985× recede • Drag down to dismiss'
                                      : 'Linear slide • No background recede',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontBody,
                                    fontSize: 10.5,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: MotionLabPill(
                                    label: 'Done',
                                    selected: true,
                                    onTap: _toggleSheet,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Mini Log Out Dialog
                  if (dialogT > 0.001)
                    Center(
                      child: Opacity(
                        opacity: dialogT.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: weighted ? (0.96 + 0.04 * dialogT) : 1.0,
                          child: Container(
                            width: 224,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: tokens.modalSurface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: tokens.cardBorder.withValues(alpha: 0.95),
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Log Out?',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPure,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  weighted
                                      ? 'Controlled settle 0.96 -> 1.0 (190ms)'
                                      : 'Fade only (no scale settle)',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontBody,
                                    fontSize: 10.5,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    MotionLabPill(
                                      label: 'Cancel',
                                      selected: false,
                                      onTap: _toggleDialog,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: ForgedSurfaceCard(
                dense: true,
                padding: const EdgeInsets.all(12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Underlying Screen Surface',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPure,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Watch background scale recede subtly to 0.985× when Variant B sheet rises.',
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 11,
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

        // Mini Rulebook Accordion
        ForgedSurfaceCard(
          dense: true,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              InkWell(
                key: const ValueKey('overlays_rulebook_toggle'),
                borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                onTap: _toggleAccordion,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.gavel_rounded,
                        size: 16,
                        color: tokens.primaryAccentLight,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Rulebook: Elbow Foul Standard',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPure,
                          ),
                        ),
                      ),
                      AnimatedRotation(
                        turns: _accordionOpen ? 0.5 : 0.0,
                        duration: accDuration,
                        curve: MotionLabCurves.hydraulic,
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 20,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedSize(
                duration: accDuration,
                curve: MotionLabCurves.hydraulic,
                alignment: Alignment.topCenter,
                child: _accordionOpen
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                        child: Text(
                          'Lifting the elbow off the pad during an active match constitutes one foul. Two fouls award the round win to the opponent under WAF standard table rules.',
                          style: TextStyle(
                            fontFamily: AppTheme.fontBody,
                            fontSize: 11,
                            color: tokens.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity, height: 0),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
