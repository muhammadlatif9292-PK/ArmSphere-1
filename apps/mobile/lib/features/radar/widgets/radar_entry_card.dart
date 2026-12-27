import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';

/// Prominent Dual-Theme ArmSphere Radar entry card displayed at the top of Discover.
///
/// Uses the dark photographic arena backdrop (`card_armsphere_radar_bg.webp`) with
/// a crisp scrim, subtle radar sweep arc, gently pulsing blip nodes, tactile
/// scale press response, and arrow nudge. Automatically halts animations off-screen,
/// when backgrounded, in widget tests, or under [ReducedMotion.isReduced].
class RadarDiscoverEntryCard extends StatefulWidget {
  const RadarDiscoverEntryCard({super.key});

  @override
  State<RadarDiscoverEntryCard> createState() => _RadarDiscoverEntryCardState();
}

class _RadarDiscoverEntryCardState extends State<RadarDiscoverEntryCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulseController;
  bool _appResumed = true;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulseState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _syncPulseState();
  }

  void _syncPulseState() {
    if (!mounted) return;
    final isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    final tickerEnabled = TickerMode.of(context);
    final reducedMotion = ReducedMotion.isReduced(context);
    final shouldAnimate =
        !isTest && _appResumed && tickerEnabled && !reducedMotion;

    if (shouldAnimate) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat();
      }
    } else {
      if (_pulseController.isAnimating) {
        _pulseController.stop();
      }
      if (_pulseController.value != 0.0) {
        _pulseController.value = 0.0;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final reducedMotion = ReducedMotion.isReduced(context);
    final radius = BorderRadius.circular(AppTheme.radiusLarge);

    return Semantics(
      button: true,
      label: 'Open Radar — Find Athletes, Events, Venues and Sparring Near You',
      child: GestureDetector(
        key: const ValueKey('discover_open_radar_card'),
        onTapDown: (_) {
          if (!reducedMotion) setState(() => _pressed = true);
        },
        onTapCancel: () {
          if (_pressed) setState(() => _pressed = false);
        },
        onTapUp: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        onTap: () {
          HapticFeedback.mediumImpact();
          context.push('/radar');
        },
        child: AnimatedScale(
          scale: _pressed ? 0.968 : 1.0,
          duration: ReducedMotion.duration(
            context,
            const Duration(milliseconds: 120),
          ),
          curve: Curves.easeOutCubic,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: radius,
              color: const Color(0xFF0A0908),
              border: Border.all(
                color: tokens.primaryAccent.withValues(alpha: 0.52),
                width: 1.15,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.38),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                children: [
                  // Photographic dark arena + topographic radar backdrop
                  Positioned.fill(
                    child: Image.asset(
                      ArmSphereAssets.cardArmSphereRadarBg,
                      fit: BoxFit.cover,
                      alignment: Alignment.centerRight,
                      excludeFromSemantics: true,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                  // Clean horizontal text-protection scrim leaving the real table art visible
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            const Color(0xFF09080A).withValues(alpha: 0.78),
                            const Color(0xFF09080A).withValues(alpha: 0.28),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.48, 1.0],
                        ),
                      ),
                    ),
                  ),
                  // Subtle top metallic hairline
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 1.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            tokens.cardTopHairline.withValues(alpha: 0.0),
                            tokens.primaryAccentLight.withValues(alpha: 0.55),
                            tokens.cardTopHairline.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 15,
                    ),
                    child: Row(
                      children: [
                        // Refined Radar Sweep Emblem
                        SizedBox(
                          width: 60,
                          height: 60,
                          child: AnimatedBuilder(
                            animation: _pulseController,
                            builder: (_, __) {
                              final progress =
                                  reducedMotion ? 0.0 : _pulseController.value;
                              return Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withValues(alpha: 0.58),
                                  border: Border.all(
                                    color: tokens.primaryAccent
                                        .withValues(alpha: 0.62),
                                    width: 1.15,
                                  ),
                                ),
                                child: ClipOval(
                                  child: CustomPaint(
                                    key:
                                        const ValueKey('radar_entry_pulse_ring'),
                                    painter: _RefinedRadarSweepPainter(
                                      progress: progress,
                                      reducedMotion: reducedMotion,
                                      goldColor: tokens.primaryAccentLight,
                                      crimsonColor: tokens.combatCrimson,
                                      blueColor: tokens.combatSteelBlue,
                                    ),
                                    child: Center(
                                      child: Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: tokens.primaryAccentLight,
                                          boxShadow: [
                                            BoxShadow(
                                              color: tokens.primaryAccent
                                                  .withValues(alpha: 0.65),
                                              blurRadius: 6,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 14),
                        // Headline + Subtitle + Live Tag
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.combatCrimson
                                      .withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: tokens.combatCrimson
                                        .withValues(alpha: 0.68),
                                    width: 0.9,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.sensors_rounded,
                                      size: 11,
                                      color: tokens.combatCrimson,
                                    ),
                                    const SizedBox(width: 4),
                                    const Text(
                                      'OPEN RADAR',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.8,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'ARMSPHERE RADAR',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Find Athletes, Events, Venues & Sparring Near You',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontBody,
                                  fontSize: 12,
                                  height: 1.3,
                                  color: Colors.white.withValues(alpha: 0.78),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        AnimatedSlide(
                          offset: _pressed ? const Offset(0.14, 0) : Offset.zero,
                          duration: ReducedMotion.duration(
                            context,
                            const Duration(milliseconds: 120),
                          ),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(alpha: 0.45),
                              border: Border.all(
                                color: tokens.primaryAccent
                                    .withValues(alpha: 0.65),
                              ),
                            ),
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              size: 17,
                              color: tokens.primaryAccentLight,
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
        ),
      ),
    );
  }
}

class _RefinedRadarSweepPainter extends CustomPainter {
  final double progress;
  final bool reducedMotion;
  final Color goldColor;
  final Color crimsonColor;
  final Color blueColor;

  const _RefinedRadarSweepPainter({
    required this.progress,
    required this.reducedMotion,
    required this.goldColor,
    required this.crimsonColor,
    required this.blueColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width * 0.46;

    // Crosshair lines
    final crossPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65
      ..color = goldColor.withValues(alpha: 0.16);
    canvas.drawLine(
      Offset(center.dx - maxR, center.dy),
      Offset(center.dx + maxR, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - maxR),
      Offset(center.dx, center.dy + maxR),
      crossPaint,
    );

    // Concentric range rings
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = goldColor.withValues(alpha: 0.28);
    canvas.drawCircle(center, maxR * 0.48, ringPaint);
    canvas.drawCircle(center, maxR * 0.86, ringPaint);

    // Rotating subtle sweep sector
    final sweepAngle = reducedMotion ? -math.pi / 4 : progress * math.pi * 2;
    final sweepRect = Rect.fromCircle(center: center, radius: maxR * 0.96);
    final sweepPaint = Paint()
      ..shader = SweepGradient(
        startAngle: 0.0,
        endAngle: math.pi * 2,
        colors: <Color>[
          goldColor.withValues(alpha: 0.0),
          goldColor.withValues(alpha: 0.0),
          goldColor.withValues(alpha: reducedMotion ? 0.14 : 0.28),
        ],
        stops: const <double>[0.0, 0.72, 1.0],
        transform: GradientRotation(sweepAngle),
      ).createShader(sweepRect);
    canvas.drawCircle(center, maxR * 0.96, sweepPaint);

    // Leading sweep hairline
    final lineEnd = Offset(
      center.dx + math.cos(sweepAngle) * maxR * 0.94,
      center.dy + math.sin(sweepAngle) * maxR * 0.94,
    );
    canvas.drawLine(
      center,
      lineEnd,
      Paint()
        ..strokeWidth = 1.15
        ..color = goldColor.withValues(alpha: reducedMotion ? 0.42 : 0.78),
    );

    // Softly pulsing radar blips
    final pulseA =
        reducedMotion ? 1.0 : (0.55 + 0.45 * math.sin(progress * math.pi * 2));
    final pulseB = reducedMotion
        ? 1.0
        : (0.55 + 0.45 * math.sin(progress * math.pi * 2 + 2.1));
    final pulseC = reducedMotion
        ? 1.0
        : (0.55 + 0.45 * math.sin(progress * math.pi * 2 + 4.2));

    _drawBlip(canvas, Offset(size.width * 0.28, size.height * 0.30), goldColor, pulseA);
    _drawBlip(canvas, Offset(size.width * 0.74, size.height * 0.34), crimsonColor, pulseB);
    _drawBlip(canvas, Offset(size.width * 0.66, size.height * 0.74), blueColor, pulseC);
  }

  void _drawBlip(Canvas canvas, Offset pos, Color color, double intensity) {
    canvas.drawCircle(
      pos,
      4.2,
      Paint()..color = color.withValues(alpha: 0.22 * intensity),
    );
    canvas.drawCircle(
      pos,
      2.1,
      Paint()..color = color.withValues(alpha: 0.75 + 0.25 * intensity),
    );
  }

  @override
  bool shouldRepaint(covariant _RefinedRadarSweepPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.reducedMotion != reducedMotion ||
      oldDelegate.goldColor != goldColor ||
      oldDelegate.crimsonColor != crimsonColor ||
      oldDelegate.blueColor != blueColor;
}
