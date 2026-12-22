import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../motion/armsphere_motion.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// Dual-Theme Crystal Smoked-Glass Surface Card (Zero BackdropFilter).
///
/// Features:
/// - Classic Arena: pure neutral jet-obsidian crystal glass (`#060608` @ 50%)
///   with subtle vertical sheen (`white @ 0.05` -> `black @ 0.18`) and crisp
///   1px silver-white crystal rim (`white @ 0.13`).
/// - Forged Mythic: warm volcanic ember-obsidian crystal glass (`#0C0805` @ 46%)
///   with delicate warm-gold sheen (`#F2C96B @ 0.06` -> `#090604 @ 0.22`) and
///   molten champagne-gold gradient hairline (`#F5D27F @ 0.36` -> `#9C6D22 @ 0.14`).
/// - Optional [dense] mode (`0.78` Classic / `0.76` Forged Mythic) for dense
///   forms or metrics directly over bright artwork zones.
/// - Zero [BackdropFilter] so scrolling lists stay locked at 60fps.
class ForgedSurfaceCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? borderColor;
  final Color? edgeAccentColor;
  final bool showTopHairline;
  final bool dense;
  final VoidCallback? onTap;
  final String? semanticLabel;

  const ForgedSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16.0),
    this.margin,
    this.borderRadius = AppTheme.radiusLarge,
    this.backgroundColor,
    this.borderColor,
    this.edgeAccentColor,
    this.showTopHairline = true,
    this.dense = false,
    this.onTap,
    this.semanticLabel,
  });

  @override
  State<ForgedSurfaceCard> createState() => _ForgedSurfaceCardState();
}

class _ForgedSurfaceCardState extends State<ForgedSurfaceCard> {
  bool _isPressed = false;
  Offset? _touchLocalPos;

  void _setPressed(bool value, [Offset? localPos]) {
    if (widget.onTap == null) return;
    if (_isPressed == value && _touchLocalPos == localPos) return;
    setState(() {
      _isPressed = value;
      if (localPos != null) _touchLocalPos = localPos;
      if (!value) _touchLocalPos = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final reduced = ReducedMotion.isReduced(context);
    final radius = BorderRadius.circular(widget.borderRadius);
    final effectiveBg = widget.backgroundColor ??
        (widget.dense ? tokens.denseReadableCard : tokens.cardSurface);
    final bool useMoltenGradientRim =
        tokens.isForgedMythic && widget.borderColor == null;
    final Color effectiveBorder = widget.borderColor ?? tokens.cardBorder;

    Widget card = AnimatedScale(
      scale: (!reduced && _isPressed) ? 0.988 : 1.0,
      duration: ReducedMotion.duration(
        context,
        const Duration(milliseconds: 110),
      ),
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: _isPressed ? 0.90 : 1.0,
        duration: ReducedMotion.duration(
          context,
          const Duration(milliseconds: 110),
        ),
        child: Container(
          margin: widget.margin,
          decoration: BoxDecoration(
            color: effectiveBg,
            gradient: tokens.cardGlassGradient,
            borderRadius: radius,
            boxShadow: tokens.cardElevationShadows,
            border: useMoltenGradientRim
                ? null
                : Border.all(
                    color: effectiveBorder,
                    width: 1.0,
                  ),
          ),
          child: CustomPaint(
            foregroundPainter: useMoltenGradientRim
                ? _GradientBorderPainter(
                    radius: widget.borderRadius,
                    topColor: tokens.cardBorder,
                    bottomColor: tokens.cardBorderBottom,
                    strokeWidth: 1.0,
                  )
                : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                (widget.borderRadius - 1.0).clamp(0.0, 48.0),
              ),
              child: Stack(
                children: [
                  if (widget.showTopHairline)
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
                  if (widget.edgeAccentColor != null)
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: 0,
                      width: 3.0,
                      child: ColoredBox(color: widget.edgeAccentColor!),
                    ),
                  if (_isPressed && _touchLocalPos != null && !reduced)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _CardLightWellPainter(
                            center: _touchLocalPos!,
                            color: ArmSphereMotionMaterial.fromTokens(tokens)
                                .touchLightWell,
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: widget.edgeAccentColor != null
                        ? widget.padding.add(const EdgeInsets.only(left: 3.0))
                        : widget.padding,
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        shadows: tokens.adaptiveTextShadows,
                      ),
                      child: widget.child,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.onTap != null) {
      card = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) => _setPressed(true, details.localPosition),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap!();
        },
        child: card,
      );
    }

    if (widget.semanticLabel != null && widget.semanticLabel!.trim().isNotEmpty) {
      return Semantics(
        label: widget.semanticLabel,
        button: widget.onTap != null,
        container: true,
        child: card,
      );
    }

    return card;
  }
}

/// Lightweight 1px vertical gradient border painter for molten champagne-gold
/// hairlines (`#F5D27F @ 0.36` top -> `#9C6D22 @ 0.14` bottom) with zero blur.
class _GradientBorderPainter extends CustomPainter {
  final double radius;
  final Color topColor;
  final Color bottomColor;
  final double strokeWidth;

  const _GradientBorderPainter({
    required this.radius,
    required this.topColor,
    required this.bottomColor,
    this.strokeWidth = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[topColor, bottomColor],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _GradientBorderPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.topColor != topColor ||
      oldDelegate.bottomColor != bottomColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

class _CardLightWellPainter extends CustomPainter {
  final Offset center;
  final Color color;

  const _CardLightWellPainter({required this.center, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final radius = (size.width > size.height ? size.width : size.height) * 0.52;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0.0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _CardLightWellPainter oldDelegate) =>
      oldDelegate.center != center || oldDelegate.color != color;
}
