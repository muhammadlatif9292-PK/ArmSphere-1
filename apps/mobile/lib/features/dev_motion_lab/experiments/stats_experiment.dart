import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../motion_lab_models.dart';

/// Variants for the `Stats` experiment stage.
const List<MotionLabVariantOption> kStatsLabVariants = <MotionLabVariantOption>[
  MotionLabVariantOption(
    code: 'A',
    label: 'Instant',
    readout: MotionLabReadout(
      curveName: 'step / linear',
      baseDurationMs: 0,
      hapticLabel: 'Off',
    ),
  ),
  MotionLabVariantOption(
    code: 'B',
    label: 'Tabular Roll',
    isRecommended: true,
    readout: MotionLabReadout(
      curveName: 'Cubic(0.16,1,0.3,1)',
      baseDurationMs: 240,
      hapticLabel: 'selectionClick',
      note: 'Vertical roll + fulcrum',
    ),
  ),
  MotionLabVariantOption(
    code: 'C',
    label: 'Roll + Glow',
    readout: MotionLabReadout(
      curveName: 'Cubic(0.16,1,0.3,1)',
      baseDurationMs: 280,
      hapticLabel: 'selectionClick',
      note: 'Value highlight pulse',
    ),
  ),
];

/// Interactive Stats playground:
/// 1. Dynamic ELO Switch (`1047 ↔ 1000`)
/// 2. Tale of the Tape Bar (`L->R fill` vs `Center-Fulcrum Lever Tug` + Tie mode)
/// 3. Training PR Mini Sparkline (left-to-right stroke draw `380 ms`)
class StatsMotionExperiment extends StatefulWidget {
  final MotionLabConfig config;

  const StatsMotionExperiment({super.key, required this.config});

  @override
  State<StatsMotionExperiment> createState() => _StatsMotionExperimentState();
}

class _StatsMotionExperimentState extends State<StatsMotionExperiment>
    with TickerProviderStateMixin {
  int _eloValue = 1047;
  bool _isTie = false;
  late final AnimationController _barController;
  late final AnimationController _sparkController;
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _barController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _sparkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _playCharts();
  }

  @override
  void didUpdateWidget(covariant StatsMotionExperiment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.replayToken != widget.config.replayToken ||
        oldWidget.config.variantIndex != widget.config.variantIndex) {
      _playCharts();
    }
  }

  void _playCharts() {
    final reduced = widget.config.effectiveReducedMotion ||
        widget.config.variantIndex == 0;
    _barController.duration = widget.config.scaleDuration(320);
    _sparkController.duration = widget.config.scaleDuration(380);
    if (reduced) {
      _barController.value = 1.0;
      _sparkController.value = 1.0;
    } else {
      _barController.forward(from: 0.0);
      _sparkController.forward(from: 0.0);
    }
  }

  void _toggleElo() {
    setState(() {
      _eloValue = _eloValue == 1047 ? 1000 : 1047;
    });
    widget.config.triggerSelectionHaptic();
    if (widget.config.variantIndex == 2 &&
        !widget.config.effectiveReducedMotion) {
      _pulseController.duration = widget.config.scaleDuration(360);
      _pulseController.forward(from: 0.0);
    }
  }

  void _toggleTie() {
    setState(() => _isTie = !_isTie);
    _playCharts();
    widget.config.triggerSelectionHaptic();
  }

  @override
  void dispose() {
    _barController.dispose();
    _sparkController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final variant = widget.config.variantIndex;
    final reduced = widget.config.effectiveReducedMotion || variant == 0;
    final eloDuration = reduced
        ? Duration.zero
        : widget.config.scaleDuration(variant == 2 ? 280 : 240);
    final ratio = _isTie ? 0.5 : 0.64;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Dynamic ELO Switch
        ForgedSurfaceCard(
          dense: true,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DYNAMIC ELO',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w700,
                        color: tokens.textMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    AnimatedBuilder(
                      animation: _pulseController,
                      builder: (context, child) {
                        final glow = math.sin(_pulseController.value * math.pi);
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            color: variant == 2
                                ? tokens.primaryAccentLight
                                    .withValues(alpha: 0.18 * glow)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: child,
                          ),
                        );
                      },
                      child: AnimatedSwitcher(
                        duration: eloDuration,
                        transitionBuilder: (child, anim) {
                          if (reduced) return child;
                          return ClipRect(
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, 0.55),
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: anim,
                                  curve: MotionLabCurves.ironSettle,
                                ),
                              ),
                              child: FadeTransition(opacity: anim, child: child),
                            ),
                          );
                        },
                        child: TabularMetricText(
                          '$_eloValue',
                          key: ValueKey<int>(_eloValue),
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: tokens.primaryAccentLight,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              MotionLabPill(
                buttonKey: const ValueKey('stats_toggle_elo_btn'),
                label: _eloValue == 1047 ? 'Switch -> 1000' : 'Switch -> 1047',
                selected: true,
                onTap: _toggleElo,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 2. Tale of the Tape Comparison Bar
        ForgedSurfaceCard(
          dense: true,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      _isTie ? 'TALE OF THE TAPE • EQUAL / TIE' : 'TALE OF THE TAPE',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        letterSpacing: 1.0,
                        fontWeight: FontWeight.w700,
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                  MotionLabPill(
                    buttonKey: const ValueKey('stats_toggle_tie_btn'),
                    label: _isTie ? 'Show Lead' : 'Equal / Tie',
                    selected: _isTie,
                    onTap: _toggleTie,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              AnimatedBuilder(
                animation: _barController,
                builder: (context, _) {
                  final t = reduced
                      ? 1.0
                      : MotionLabCurves.ironSettle.transform(_barController.value);
                  final leftRatio = variant == 0
                      ? ratio
                      : (variant == 1
                          ? (0.5 + (ratio - 0.5) * t)
                          : (ratio * t));
                  final leftFlex = (leftRatio * 1000).round().clamp(10, 990);
                  final rightFlex = (1000 - leftFlex).clamp(10, 990);

                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 12,
                          child: Row(
                            children: [
                              Expanded(
                                flex: leftFlex,
                                child: ColoredBox(
                                  color: tokens.primaryAccentLight,
                                ),
                              ),
                              Expanded(
                                flex: rightFlex,
                                child: ColoredBox(
                                  color: tokens.combatSteelBlue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Center fulcrum tick
                      Container(
                        width: 2,
                        height: 18,
                        color: tokens.textPure,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: TabularMetricText(
                      _isTie ? '50%' : '64% • 84kg Curl',
                      style: TextStyle(
                        fontFamily: AppTheme.fontBody,
                        fontSize: 10.5,
                        color: tokens.primaryAccentLight,
                      ),
                    ),
                  ),
                  Expanded(
                    child: TabularMetricText(
                      _isTie ? '50%' : '36% • 74kg Curl',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontFamily: AppTheme.fontBody,
                        fontSize: 10.5,
                        color: tokens.combatSteelBlue,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 3. Training PR Mini Sparkline (L->R stroke draw 380ms)
        ForgedSurfaceCard(
          dense: true,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'TRAINING PR SPARKLINE (380ms)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        letterSpacing: 1.0,
                        fontWeight: FontWeight.w700,
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                  TabularMetricText(
                    '58.5 kg',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tokens.semanticEmerald,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 44,
                width: double.infinity,
                child: AnimatedBuilder(
                  animation: _sparkController,
                  builder: (context, _) {
                    final progress = reduced
                        ? 1.0
                        : MotionLabCurves.ironSettle
                            .transform(_sparkController.value);
                    return CustomPaint(
                      painter: _SparklinePainter(
                        progress: progress,
                        strokeColor: tokens.primaryAccentLight,
                        gridColor: tokens.cardBorder.withValues(alpha: 0.45),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final double progress;
  final Color strokeColor;
  final Color gridColor;

  static const List<double> _points = [0.22, 0.35, 0.31, 0.54, 0.62, 0.58, 0.88];

  const _SparklinePainter({
    required this.progress,
    required this.strokeColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      gridPaint,
    );

    final path = Path();
    for (int i = 0; i < _points.length; i++) {
      final x = size.width * (i / (_points.length - 1));
      final y = size.height * (1.0 - _points[i]);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = strokeColor;

    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final drawn = metric.extractPath(0.0, metric.length * progress.clamp(0.0, 1.0));
    canvas.drawPath(drawn, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.gridColor != gridColor;
}
