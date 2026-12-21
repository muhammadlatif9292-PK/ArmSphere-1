import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../motion_lab_models.dart';

/// Variants for the `Controls` experiment stage.
const List<MotionLabVariantOption> kControlsLabVariants = <MotionLabVariantOption>[
  MotionLabVariantOption(
    code: 'A',
    label: 'Compression',
    readout: MotionLabReadout(
      curveName: 'easeOutCubic',
      baseDurationMs: 160,
      hapticLabel: 'lightImpact',
      note: '0.97× press',
    ),
  ),
  MotionLabVariantOption(
    code: 'B',
    label: 'Morph Submit',
    isRecommended: true,
    readout: MotionLabReadout(
      curveName: 'Cubic(0.22,1,0.36,1)',
      baseDurationMs: 220,
      hapticLabel: 'selectionClick',
      note: 'Spinner -> Check',
    ),
  ),
  MotionLabVariantOption(
    code: 'C',
    label: 'Magnetic Hover',
    readout: MotionLabReadout(
      curveName: 'easeOut',
      baseDurationMs: 180,
      hapticLabel: 'lightImpact',
      inputBadge: 'Pointer-Only',
      note: 'Touch uses compression',
    ),
  ),
];

enum _SubmitPhase { idle, loading, success }

/// Interactive controls playground:
/// 1. RIGHT / LEFT Arm Toggle (`A` Snap vs `B` Strap-Cinch Glide)
/// 2. Primary CTA Pill (`A` Compression, `B` Morphing Spinner -> Check,
///    `C` Pointer-Only Magnetic Pull — strictly inactive on touch!)
/// 3. Press-and-Hold Tension Ring (`Hold to Copy ID`, 550 ms radial gold arc)
class ControlsMotionExperiment extends StatefulWidget {
  final MotionLabConfig config;

  const ControlsMotionExperiment({super.key, required this.config});

  @override
  State<ControlsMotionExperiment> createState() =>
      _ControlsMotionExperimentState();
}

class _ControlsMotionExperimentState extends State<ControlsMotionExperiment>
    with SingleTickerProviderStateMixin {
  String _selectedArm = 'RIGHT';
  int _armMode = 1; // 0 = Snap Instant, 1 = Strap-Cinch Bezel Glide (default)
  bool _ctaPressed = false;
  _SubmitPhase _submitPhase = _SubmitPhase.idle;
  Offset _magneticOffset = Offset.zero;
  Timer? _submitTimer;

  late final AnimationController _holdController;
  bool _copiedFlash = false;
  Timer? _copiedTimer;

  @override
  void initState() {
    super.initState();
    _holdController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          widget.config.triggerSelectionHaptic();
          setState(() => _copiedFlash = true);
          _copiedTimer?.cancel();
          _copiedTimer = Timer(const Duration(milliseconds: 1400), () {
            if (mounted) {
              setState(() => _copiedFlash = false);
              _holdController.value = 0.0;
            }
          });
        }
      });
  }

  @override
  void didUpdateWidget(covariant ControlsMotionExperiment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.replayToken != widget.config.replayToken) {
      _runSubmitAction();
    }
    if (oldWidget.config.variantIndex != widget.config.variantIndex) {
      _magneticOffset = Offset.zero;
      _submitPhase = _SubmitPhase.idle;
      _submitTimer?.cancel();
    }
  }

  void _toggleArm(String arm) {
    if (_selectedArm == arm) return;
    setState(() => _selectedArm = arm);
    widget.config.triggerSelectionHaptic();
  }

  void _runSubmitAction() {
    final variant = widget.config.variantIndex;
    widget.config.triggerLightHaptic();
    if (variant != 1) return;

    _submitTimer?.cancel();
    setState(() => _submitPhase = _SubmitPhase.loading);
    final loadMs = widget.config.effectiveReducedMotion ? 180 : 620;
    _submitTimer = Timer(Duration(milliseconds: loadMs), () {
      if (!mounted) return;
      widget.config.triggerSelectionHaptic();
      setState(() => _submitPhase = _SubmitPhase.success);
      _submitTimer = Timer(const Duration(milliseconds: 1300), () {
        if (mounted) setState(() => _submitPhase = _SubmitPhase.idle);
      });
    });
  }

  void _onPointerHover(PointerHoverEvent event, Size size) {
    // Strictly pointer-only: ignore touch/stylus-down events completely.
    if (event.kind != PointerDeviceKind.mouse &&
        event.kind != PointerDeviceKind.trackpad) {
      return;
    }
    if (widget.config.variantIndex != 2 || widget.config.effectiveReducedMotion) {
      return;
    }
    final maxPull = (3.5 * widget.config.intensity.multiplier).clamp(2.0, 4.0);
    final nx = ((event.localPosition.dx / size.width) - 0.5) * 2.0;
    final ny = ((event.localPosition.dy / size.height) - 0.5) * 2.0;
    setState(() {
      _magneticOffset = Offset(
        (nx * maxPull).clamp(-maxPull, maxPull),
        (ny * maxPull).clamp(-maxPull, maxPull),
      );
    });
  }

  void _startHold() {
    if (_copiedFlash) return;
    _holdController.duration = widget.config.scaleDuration(550);
    if (widget.config.effectiveReducedMotion) {
      _holdController.value = 1.0;
    } else {
      _holdController.forward(from: 0.0);
    }
  }

  void _cancelHold() {
    if (_holdController.status == AnimationStatus.completed || _copiedFlash) {
      return;
    }
    _holdController.reverse();
  }

  @override
  void dispose() {
    _submitTimer?.cancel();
    _copiedTimer?.cancel();
    _holdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final variant = widget.config.variantIndex;
    final armDuration = _armMode == 0
        ? Duration.zero
        : widget.config.scaleDuration(200);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. RIGHT / LEFT Arm Toggle
        ForgedSurfaceCard(
          dense: true,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'ARM TOGGLE',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w700,
                      color: tokens.textMuted,
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      MotionLabPill(
                        label: 'A: Snap',
                        selected: _armMode == 0,
                        onTap: () => setState(() => _armMode = 0),
                      ),
                      MotionLabPill(
                        label: 'B: Strap-Cinch',
                        selected: _armMode == 1,
                        showRecommendedDot: true,
                        onTap: () => setState(() => _armMode = 1),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final half = (constraints.maxWidth - 6) / 2;
                  return Container(
                    height: 38,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: tokens.canvas.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: tokens.cardBorder),
                    ),
                    child: Stack(
                      children: [
                        AnimatedPositioned(
                          duration: armDuration,
                          curve: MotionLabCurves.strapCinch,
                          left: _selectedArm == 'RIGHT' ? 0 : half,
                          top: 0,
                          bottom: 0,
                          width: half,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: tokens.primaryAccent.withValues(alpha: 0.24),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: tokens.primaryAccent),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                key: const ValueKey('controls_arm_right'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _toggleArm('RIGHT'),
                                child: Center(
                                  child: Text(
                                    'RIGHT ARM',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: _selectedArm == 'RIGHT'
                                          ? tokens.textPure
                                          : tokens.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: GestureDetector(
                                key: const ValueKey('controls_arm_left'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _toggleArm('LEFT'),
                                child: Center(
                                  child: Text(
                                    'LEFT ARM',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: _selectedArm == 'LEFT'
                                          ? tokens.textPure
                                          : tokens.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 2. Primary CTA Pill (`Update Division`)
        ForgedSurfaceCard(
          dense: true,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'PRIMARY CTA PILL',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w700,
                      color: tokens.textMuted,
                    ),
                  ),
                  if (variant == 2)
                    Flexible(
                      child: Text(
                        'Pointer-Only — Touch Uses Compression',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: tokens.primaryAccentLight,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Center(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const buttonSize = Size(216, 44);
                    return MouseRegion(
                      onHover: (e) => _onPointerHover(e, buttonSize),
                      onExit: (_) {
                        if (_magneticOffset != Offset.zero) {
                          setState(() => _magneticOffset = Offset.zero);
                        }
                      },
                      child: AnimatedContainer(
                        key: const ValueKey('controls_cta_magnetic_wrap'),
                        duration: widget.config.scaleDuration(140),
                        curve: Curves.easeOut,
                        transform: Matrix4.translationValues(
                          variant == 2 ? _magneticOffset.dx : 0.0,
                          variant == 2 ? _magneticOffset.dy : 0.0,
                          0.0,
                        ),
                        child: GestureDetector(
                          key: const ValueKey('controls_update_division_btn'),
                          onTapDown: (_) => setState(() => _ctaPressed = true),
                          onTapUp: (_) {
                            setState(() => _ctaPressed = false);
                            _runSubmitAction();
                          },
                          onTapCancel: () => setState(() => _ctaPressed = false),
                          child: AnimatedScale(
                            scale: (!widget.config.effectiveReducedMotion &&
                                    _ctaPressed)
                                ? 0.97
                                : 1.0,
                            duration: widget.config.scaleDuration(120),
                            curve: Curves.easeOutCubic,
                            child: AnimatedContainer(
                              duration: widget.config.scaleDuration(220),
                              curve: MotionLabCurves.strapCinch,
                              width: _submitPhase == _SubmitPhase.loading
                                  ? 52
                                  : math.min(
                                      buttonSize.width,
                                      constraints.maxWidth,
                                    ),
                              height: buttonSize.height,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                gradient: tokens.primaryMetallicGradient,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: tokens.primaryAccentLight.withValues(alpha: 0.72),
                                ),
                              ),
                              child: switch (_submitPhase) {
                                _SubmitPhase.loading => SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        tokens.isLight
                                            ? Colors.white
                                            : const Color(0xFF140D06),
                                      ),
                                    ),
                                  ),
                                _SubmitPhase.success => Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                        color: tokens.isLight
                                            ? Colors.white
                                            : const Color(0xFF140D06),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Updated',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: tokens.isLight
                                              ? Colors.white
                                              : const Color(0xFF140D06),
                                        ),
                                      ),
                                    ],
                                  ),
                                _SubmitPhase.idle => Text(
                                    'Update Division',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.isLight
                                          ? Colors.white
                                          : const Color(0xFF140D06),
                                    ),
                                  ),
                              },
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 3. Press-and-Hold Tension Ring (`Hold to Copy ID`)
        ForgedSurfaceCard(
          dense: true,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              GestureDetector(
                key: const ValueKey('controls_hold_copy_ring'),
                onTapDown: (_) => _startHold(),
                onTapUp: (_) => _cancelHold(),
                onTapCancel: _cancelHold,
                child: AnimatedBuilder(
                  animation: _holdController,
                  builder: (context, child) {
                    return CustomPaint(
                      painter: _TensionRingPainter(
                        progress: _holdController.value,
                        trackColor: tokens.cardBorder,
                        fillColor: _copiedFlash
                            ? tokens.semanticEmerald
                            : tokens.primaryAccentLight,
                      ),
                      child: child,
                    );
                  },
                  child: SizedBox(
                    width: 46,
                    height: 46,
                    child: Center(
                      child: Icon(
                        _copiedFlash ? Icons.check_rounded : Icons.copy_rounded,
                        size: 18,
                        color: _copiedFlash
                            ? tokens.semanticEmerald
                            : tokens.primaryAccentLight,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _copiedFlash ? 'Copied' : 'Hold to Copy ID',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _copiedFlash
                            ? tokens.semanticEmerald
                            : tokens.textPure,
                      ),
                    ),
                    Text(
                      '550ms radial champagne-gold ring • cancels on lift',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontBody,
                        fontSize: 10.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TensionRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color fillColor;

  const _TensionRingPainter({
    required this.progress,
    required this.trackColor,
    required this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 3.0;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..color = trackColor;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0.001) {
      final fillPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..color = fillColor;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        fillPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TensionRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.fillColor != fillColor;
}
