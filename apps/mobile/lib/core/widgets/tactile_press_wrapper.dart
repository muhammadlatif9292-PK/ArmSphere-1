import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../motion/armsphere_glass_reflection.dart';
import '../motion/armsphere_motion.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// Resistance-based tactile press wrapper used across ArmSphere.
///
/// Upgraded for MOTION-MASTER-PROD:
/// - Touch-down `0.97x` compression (`90ms`), taut zero-bounce release (`160ms`).
/// - Optional local touch-point light well ([enableLightWell]).
/// - Strictly pointer-only magnetic pull (`<= 3.5px` inside [MouseRegion],
///   ZERO position shifting on mobile touch devices!).
/// - Honors `MediaQuery.disableAnimationsOf(context)`.
class TactilePressWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// Whether to lift the child upward while pressed.
  final bool enableLift;

  /// Vertical offset applied while lifted when [enableLift] is true.
  final double liftDistance;

  /// Subtle local radial light bloom centered at the thumb touch-down point.
  final bool enableLightWell;

  /// Desktop/web pointer-only magnetic pull (`<= 3.5px`). Never shifts on touch.
  final bool enablePointerMagnetism;

  const TactilePressWrapper({
    super.key,
    required this.child,
    required this.onTap,
    this.semanticLabel,
    this.enableLift = false,
    this.liftDistance = -3.0,
    this.enableLightWell = false,
    this.enablePointerMagnetism = false,
  });

  @override
  State<TactilePressWrapper> createState() => _TactilePressWrapperState();
}

class _TactilePressWrapperState extends State<TactilePressWrapper>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _liftAnimation;
  Offset? _touchLocalPos;
  Offset? _hoverLocalPos;
  Offset _pointerOffset = Offset.zero;
  bool _isPressed = false;
  bool _isHovered = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: ArmSphereMotion.pressDown,
      reverseDuration: ArmSphereMotion.pressRelease,
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.97).animate(
      CurvedAnimation(
        parent: _controller,
        curve: ArmSphereMotion.knuckleAlignCurve,
        reverseCurve: ArmSphereMotion.torqueMassCurve,
      ),
    );
    _liftAnimation = Tween<double>(
      begin: 0.0,
      end: widget.enableLift ? widget.liftDistance : 0.0,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: ArmSphereMotion.knuckleAlignCurve,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails details) {
    if (widget.onTap == null) return;
    final reduced = ReducedMotion.isReduced(context);
    if (widget.enableLightWell) {
      setState(() {
        _isPressed = true;
        _touchLocalPos = details.localPosition;
      });
    } else {
      _isPressed = true;
    }
    if (!reduced) {
      _controller.forward();
    }
  }

  void _handleTapUp(TapUpDetails details) {
    if (widget.onTap == null) return;
    if (widget.enableLightWell) {
      setState(() => _isPressed = false);
    } else {
      _isPressed = false;
    }
    _controller.reverse();
    widget.onTap!();
  }

  void _handleTapCancel() {
    if (widget.onTap == null) return;
    if (widget.enableLightWell) {
      setState(() => _isPressed = false);
    } else {
      _isPressed = false;
    }
    _controller.reverse();
  }

  void _handleHover(PointerHoverEvent event, BoxConstraints constraints) {
    if (event.kind == PointerDeviceKind.touch ||
        ReducedMotion.isReduced(context)) {
      return;
    }
    final size = constraints.biggest;
    if (!size.width.isFinite || !size.height.isFinite) return;
    Offset clamped = Offset.zero;
    if (widget.enablePointerMagnetism) {
      final center = Offset(size.width / 2, size.height / 2);
      final raw = (event.localPosition - center) * 0.06;
      clamped = ArmSphereMotion.clampPointerMagnet(raw, maxShift: 3.5);
    }
    if (!_isHovered ||
        _hoverLocalPos != event.localPosition ||
        clamped != _pointerOffset) {
      setState(() {
        _isHovered = true;
        _hoverLocalPos = event.localPosition;
        _pointerOffset = clamped;
      });
    }
  }

  void _handleExit(PointerExitEvent event) {
    if (_isHovered || _pointerOffset != Offset.zero) {
      setState(() {
        _isHovered = false;
        _hoverLocalPos = null;
        _pointerOffset = Offset.zero;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = ReducedMotion.isReduced(context);
    final material = ArmSphereMotionMaterial.of(context);

    Widget interactiveChild = widget.child;
    if (_isHovered &&
        _hoverLocalPos != null &&
        !_isPressed &&
        !reduced &&
        widget.enableLightWell) {
      interactiveChild = Stack(
        fit: StackFit.passthrough,
        children: [
          interactiveChild,
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: GlassReflectionPainter(
                  focalPoint: _hoverLocalPos!,
                  isLight: ArmSphereThemeTokens.of(context).isLight,
                  intensity: 0.9,
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (widget.enableLightWell && _isPressed && _touchLocalPos != null && !reduced) {
      interactiveChild = Stack(
        fit: StackFit.passthrough,
        children: [
          interactiveChild,
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _PressLightWellPainter(
                  center: _touchLocalPos!,
                  color: material.touchLightWell,
                ),
              ),
            ),
          ),
        ],
      );
    }

    Widget detector = GestureDetector(
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          if (reduced) return child!;
          return Transform.translate(
            offset: Offset(0, _liftAnimation.value),
            child: Transform.scale(
              scale: _scaleAnimation.value,
              child: child,
            ),
          );
        },
        child: interactiveChild,
      ),
    );

    if ((widget.enablePointerMagnetism || widget.enableLightWell) &&
        widget.onTap != null) {
      // Capture an immutable reference so the LayoutBuilder closure never
      // recurses into its own reassigned `detector` variable.
      final Widget pressDetector = detector;
      detector = LayoutBuilder(
        builder: (context, constraints) => MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (e) => _handleHover(e, constraints),
          onExit: _handleExit,
          child: AnimatedContainer(
            duration: reduced ? Duration.zero : const Duration(milliseconds: 140),
            curve: ArmSphereMotion.knuckleAlignCurve,
            transform: Matrix4.translationValues(
              _pointerOffset.dx,
              _pointerOffset.dy,
              0,
            ),
            child: pressDetector,
          ),
        ),
      );
    }

    if (widget.semanticLabel != null) {
      return Semantics(
        button: true,
        label: widget.semanticLabel,
        enabled: widget.onTap != null,
        child: detector,
      );
    }

    return detector;
  }
}

class _PressLightWellPainter extends CustomPainter {
  final Offset center;
  final Color color;

  const _PressLightWellPainter({required this.center, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.max(size.width, size.height) * 0.55;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0.0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _PressLightWellPainter oldDelegate) =>
      oldDelegate.center != center || oldDelegate.color != color;
}
