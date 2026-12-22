import 'package:flutter/material.dart';
import '../motion/armsphere_motion.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// Restrained live breathing indicator (`1.8s` period).
/// Automatically pauses when off-screen (`TickerMode`) or under reduced motion.
class PulseIndicator extends StatefulWidget {
  final Color color;
  final double size;
  final String? semanticLabel;
  final Duration duration;

  const PulseIndicator({
    super.key,
    this.color = AppTheme.primaryAccent,
    this.size = 8.0,
    this.semanticLabel,
    this.duration = ArmSphereMotion.heartbeatPeriod,
  });

  @override
  State<PulseIndicator> createState() => _PulseIndicatorState();
}

class _PulseIndicatorState extends State<PulseIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _pulseAnimation = Tween<double>(begin: 0.35, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool shouldAnimate =
        TickerMode.of(context) && !ReducedMotion.isReduced(context);
    if (shouldAnimate && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!shouldAnimate && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String accessibilityLabel =
        widget.semanticLabel ?? 'Live indicator pulsing';
    final bool reduced = ReducedMotion.isReduced(context);

    return Semantics(
      label: accessibilityLabel,
      liveRegion: true,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (!reduced)
            AnimatedBuilder(
              animation: _pulseAnimation,
              builder: (context, child) {
                return Container(
                  width: widget.size * 2.2,
                  height: widget.size * 2.2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color
                        .withValues(alpha: (1.0 - _pulseAnimation.value) * 0.38),
                  ),
                );
              },
            ),
          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (context, child) {
              return Opacity(
                opacity: reduced ? 1.0 : _pulseAnimation.value,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
