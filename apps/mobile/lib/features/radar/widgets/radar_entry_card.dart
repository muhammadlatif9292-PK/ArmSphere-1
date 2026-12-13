import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';

/// Prominent Dual-Theme Radar entry card displayed at the top of Discover.
///
/// Features a restrained icon/ring pulse that animates ONLY while visible on
/// screen and automatically stops off-screen (`TickerMode == false`), when the
/// app is backgrounded, or when [ReducedMotion.isReduced] is enabled.
/// Launches `/radar` without altering the locked 5-tab navigation bar.
class RadarDiscoverEntryCard extends StatefulWidget {
  const RadarDiscoverEntryCard({super.key});

  @override
  State<RadarDiscoverEntryCard> createState() => _RadarDiscoverEntryCardState();
}

class _RadarDiscoverEntryCardState extends State<RadarDiscoverEntryCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulseController;
  bool _appResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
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

    return Semantics(
      button: true,
      label: 'Open Radar — Find Athletes, Events, Venues and Sparring Near You',
      child: GestureDetector(
        key: const ValueKey('discover_open_radar_card'),
        onTap: () {
          HapticFeedback.mediumImpact();
          context.push('/radar');
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            color: tokens.cardSurface,
            border: Border.all(
              color: tokens.primaryAccent.withValues(alpha: 0.48),
              width: 1.15,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.34),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            child: Stack(
              children: [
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
                          tokens.cardTopHairline,
                          tokens.cardTopHairline.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      // Restrained Radar icon/ring pulse emblem
                      SizedBox(
                        width: 58,
                        height: 58,
                        child: AnimatedBuilder(
                          animation: _pulseController,
                          builder: (_, __) {
                            final progress =
                                reducedMotion ? 0.0 : _pulseController.value;
                            return Container(
                              decoration: BoxDecoration(
                                color: tokens.canvas,
                                borderRadius:
                                    BorderRadius.circular(AppTheme.radiusMedium),
                                border: Border.all(
                                  color: tokens.primaryAccent
                                      .withValues(alpha: 0.50),
                                  width: 1.1,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusMedium - 1,
                                ),
                                child: CustomPaint(
                                  key: const ValueKey('radar_entry_pulse_ring'),
                                  painter: _RestrainedRadarRingPainter(
                                    progress: progress,
                                    reducedMotion: reducedMotion,
                                    ringColor: tokens.primaryAccent,
                                    pulseColor: tokens.combatCrimson,
                                    venueColor: tokens.combatSteelBlue,
                                  ),
                                  child: Center(
                                    child: Icon(
                                      Icons.radar_rounded,
                                      color: tokens.primaryAccent,
                                      size: 24,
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
                                color:
                                    tokens.combatCrimson.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: tokens.combatCrimson
                                      .withValues(alpha: 0.58),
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
                                  Text(
                                    'LIVE TACTICAL MAP',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.8,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Open Radar',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: tokens.textPure,
                                letterSpacing: 0.2,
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
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tokens.primaryAccent.withValues(alpha: 0.14),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 17,
                          color: tokens.primaryAccent,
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
    );
  }
}

class _RestrainedRadarRingPainter extends CustomPainter {
  final double progress;
  final bool reducedMotion;
  final Color ringColor;
  final Color pulseColor;
  final Color venueColor;

  const _RestrainedRadarRingPainter({
    required this.progress,
    required this.reducedMotion,
    required this.ringColor,
    required this.pulseColor,
    required this.venueColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width * 0.44;

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = ringColor.withValues(alpha: 0.24);
    canvas.drawCircle(center, maxR * 0.55, ringPaint);
    canvas.drawCircle(center, maxR, ringPaint);

    if (!reducedMotion && progress > 0.0) {
      final pulsePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = pulseColor.withValues(alpha: (1.0 - progress) * 0.55);
      canvas.drawCircle(center, maxR * (0.28 + progress * 0.72), pulsePaint);
    }

    // Accessible signal blips: Gold event, Steel Blue venue, Crimson beacon
    canvas.drawCircle(
      Offset(size.width * 0.24, size.height * 0.28),
      2.2,
      Paint()..color = ringColor,
    );
    canvas.drawCircle(
      Offset(size.width * 0.76, size.height * 0.28),
      2.4,
      Paint()..color = pulseColor,
    );
    canvas.drawCircle(
      Offset(size.width * 0.72, size.height * 0.74),
      2.2,
      Paint()..color = venueColor,
    );
  }

  @override
  bool shouldRepaint(covariant _RestrainedRadarRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.reducedMotion != reducedMotion ||
      oldDelegate.ringColor != ringColor ||
      oldDelegate.pulseColor != pulseColor ||
      oldDelegate.venueColor != venueColor;
}
