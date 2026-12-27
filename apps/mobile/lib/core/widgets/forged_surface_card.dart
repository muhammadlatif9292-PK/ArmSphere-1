import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../motion/armsphere_glass_reflection.dart';
import '../motion/armsphere_motion.dart';
import '../services/sensory_feedback_service.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// Physical interaction personality for [ForgedSurfaceCard].
///
/// Different cards respond with calibrated depth and lighting rather than one
/// flat generic scale pulse:
/// - [standard]: crisp everyday glass plate with subtle light well.
/// - [hero]: flagship spotlight card (deeper press weight, subtle hover tilt,
///   directional rim reflection & hover lift on pointer devices).
/// - [arenaTile]: compact action/hub tile with snappy tactile detent & lift.
/// - [row]: dense list row (ultra-light compression, zero tilt, zero lift).
/// - [credential]: identity/passport/achievement plaque (metallic sheen & hover tilt).
/// - [media]: poster/event card with clean edge catchlight and punchy detent.
enum CardPersonality {
  standard,
  hero,
  arenaTile,
  row,
  credential,
  media,
}

/// Dual-Theme Crystal Smoked-Glass Surface Card (Zero BackdropFilter).
///
/// Features:
/// - Classic Arena: pure neutral jet-obsidian crystal glass (`#060608` @ 50%)
///   with subtle vertical sheen and crisp 1px silver-white crystal rim.
/// - Forged Mythic: warm volcanic ember-obsidian crystal glass (`#0C0805` @ 46%)
///   with warm-gold sheen and molten champagne-gold gradient hairline.
/// - **Pointer / Hover (Desktop & Web, strictly non-touch):** real-time
///   cursor-following radial spotlight, dynamic metallic rim highlight,
///   controlled elevation lift, and subtle 3D perspective tilt (`<= 4.0°` on
///   [CardPersonality.hero] & [CardPersonality.credential]).
/// - **Touch (Mobile):** contact-point illumination tracking finger down/move
///   without interfering with scroll gestures, tuned press compression per
///   [CardPersonality], clean dead-stop release, and zero positional shift.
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
  final CardPersonality personality;
  final bool enableHoverSpotlight;
  final bool? enableTilt;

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
    this.personality = CardPersonality.standard,
    this.enableHoverSpotlight = true,
    this.enableTilt,
  });

  @override
  State<ForgedSurfaceCard> createState() => _ForgedSurfaceCardState();
}

class _ForgedSurfaceCardState extends State<ForgedSurfaceCard> {
  bool _isPressed = false;
  bool _isHovered = false;
  Offset? _touchLocalPos;
  Offset? _hoverLocalPos;
  Size _cardSize = Size.zero;

  double get _pressScale => switch (widget.personality) {
        CardPersonality.hero => 0.978,
        CardPersonality.credential => 0.980,
        CardPersonality.arenaTile => 0.980,
        CardPersonality.media => 0.982,
        CardPersonality.standard => 0.986,
        CardPersonality.row => 0.992,
      };

  double get _hoverLiftY => switch (widget.personality) {
        CardPersonality.hero => -2.5,
        CardPersonality.credential => -2.0,
        CardPersonality.arenaTile => -1.5,
        CardPersonality.media => -2.0,
        CardPersonality.standard => -1.0,
        CardPersonality.row => 0.0,
      };

  bool get _tiltEnabled {
    if (widget.enableTilt != null) return widget.enableTilt!;
    return widget.personality == CardPersonality.hero ||
        widget.personality == CardPersonality.credential;
  }

  void _setPressed(bool value, [Offset? localPos]) {
    if (widget.onTap == null) return;
    if (_isPressed == value && _touchLocalPos == localPos) return;
    setState(() {
      _isPressed = value;
      if (localPos != null) _touchLocalPos = localPos;
      if (!value) _touchLocalPos = null;
    });
  }

  void _onHover(PointerHoverEvent event) {
    if (!widget.enableHoverSpotlight ||
        event.kind == PointerDeviceKind.touch ||
        ReducedMotion.isReduced(context)) {
      return;
    }
    setState(() {
      _isHovered = true;
      _hoverLocalPos = event.localPosition;
    });
  }

  void _onExit(PointerExitEvent event) {
    if (!_isHovered && _hoverLocalPos == null) return;
    setState(() {
      _isHovered = false;
      _hoverLocalPos = null;
    });
  }

  Matrix4 _buildHoverTransform(bool reduced) {
    if (reduced || !_isHovered || _isPressed) {
      return Matrix4.identity();
    }
    final lift = _hoverLiftY;
    final matrix = lift != 0.0
        ? Matrix4.translationValues(0.0, lift, 0.0)
        : Matrix4.identity();
    if (_tiltEnabled &&
        _hoverLocalPos != null &&
        _cardSize.width > 16 &&
        _cardSize.height > 16) {
      final nx = ((_hoverLocalPos!.dx / _cardSize.width) - 0.5).clamp(-0.5, 0.5);
      final ny = ((_hoverLocalPos!.dy / _cardSize.height) - 0.5).clamp(-0.5, 0.5);
      // Max ~4.0 degrees (0.065 rad) strictly on non-touch pointer hover.
      matrix.setEntry(3, 2, 0.0011);
      matrix.rotateX(-ny * 0.13);
      matrix.rotateY(nx * 0.13);
    }
    return matrix;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final material = ArmSphereMotionMaterial.fromTokens(tokens);
    final reduced = ReducedMotion.isReduced(context);
    final radius = BorderRadius.circular(widget.borderRadius);
    final effectiveBg = widget.backgroundColor ??
        (widget.dense ? tokens.denseReadableCard : tokens.cardSurface);
    final bool useMoltenGradientRim =
        tokens.isForgedMythic && widget.borderColor == null;
    final bool highlightRim = !reduced && (_isHovered || _isPressed);
    final Color rimGlintColor =
        tokens.isLight ? Colors.white : const Color(0xFFE8EEF8);
    final Color effectiveBorder = highlightRim
        ? Color.lerp(
            widget.borderColor ?? tokens.cardBorder,
            rimGlintColor,
            _isPressed ? 0.34 : 0.24,
          )!
        : (widget.borderColor ?? tokens.cardBorder);

    final List<BoxShadow> effectiveShadows = (!reduced &&
            _isHovered &&
            !_isPressed &&
            widget.personality != CardPersonality.row)
        ? [
            ...tokens.cardElevationShadows,
            BoxShadow(
              color: Colors.black.withValues(alpha: tokens.isLight ? 0.14 : 0.38),
              blurRadius: 22,
              spreadRadius: -4,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: Colors.white.withValues(alpha: tokens.isLight ? 0.12 : 0.06),
              blurRadius: 12,
              spreadRadius: -6,
              offset: const Offset(0, -2),
            ),
          ]
        : tokens.cardElevationShadows;

    Widget innerSurface = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerMove: (event) {
        if (_isPressed && !reduced) {
          setState(() => _touchLocalPos = event.localPosition);
        }
      },
      child: Builder(
        builder: (ctx) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final box = ctx.findRenderObject() as RenderBox?;
            if (box != null && box.hasSize && box.size != _cardSize) {
              _cardSize = box.size;
            }
          });
          return Container(
            margin: widget.margin,
            decoration: BoxDecoration(
              color: effectiveBg,
              gradient: tokens.cardGlassGradient,
              borderRadius: radius,
              boxShadow: effectiveShadows,
              border: useMoltenGradientRim
                  ? null
                  : Border.all(
                      color: effectiveBorder,
                      width: highlightRim ? 1.15 : 1.0,
                    ),
            ),
            child: CustomPaint(
              foregroundPainter: useMoltenGradientRim
                  ? _GradientBorderPainter(
                      radius: widget.borderRadius,
                      topColor: highlightRim
                          ? Color.lerp(
                              tokens.cardBorder,
                              rimGlintColor,
                              _isPressed ? 0.38 : 0.28,
                            )!
                          : tokens.cardBorder,
                      bottomColor: tokens.cardBorderBottom,
                      strokeWidth: highlightRim ? 1.2 : 1.0,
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
                        height: highlightRim ? 1.4 : 1.0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                tokens.cardTopHairline.withValues(alpha: 0.0),
                                highlightRim
                                    ? rimGlintColor
                                        .withValues(alpha: _isPressed ? 0.45 : 0.56)
                                    : tokens.cardTopHairline,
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
                        width: highlightRim ? 3.5 : 3.0,
                        child: ColoredBox(color: widget.edgeAccentColor!),
                      ),
                    if (_isHovered &&
                        _hoverLocalPos != null &&
                        !_isPressed &&
                        !reduced &&
                        widget.enableHoverSpotlight)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: GlassReflectionPainter(
                              focalPoint: _hoverLocalPos!,
                              isLight: tokens.isLight,
                            ),
                          ),
                        ),
                      ),
                    if (_isPressed && _touchLocalPos != null && !reduced)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _CardLightWellPainter(
                              center: _touchLocalPos!,
                              color: material.touchLightWell.withValues(
                                alpha: (material.touchLightWell.a * 1.45)
                                    .clamp(0.0, 0.34),
                              ),
                              radiusFactor: 0.58,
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
          );
        },
      ),
    );

    Widget card = AnimatedContainer(
      duration: reduced
          ? Duration.zero
          : Duration(milliseconds: _isHovered ? 120 : 180),
      curve: ArmSphereMotion.knuckleAlignCurve,
      transformAlignment: Alignment.center,
      transform: _buildHoverTransform(reduced),
      child: AnimatedScale(
        scale: (!reduced && _isPressed) ? _pressScale : 1.0,
        duration: ReducedMotion.duration(
          context,
          Duration(milliseconds: _isPressed ? 85 : 150),
        ),
        curve: ArmSphereMotion.knuckleAlignCurve,
        child: innerSurface,
      ),
    );

    if (widget.enableHoverSpotlight && !reduced) {
      card = MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onHover: _onHover,
        onExit: _onExit,
        child: card,
      );
    }

    if (widget.onTap != null) {
      card = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) => _setPressed(true, details.localPosition),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: () {
          SensoryFeedbackService.instance
              .triggerHaptic(HapticFeedbackType.selection);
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
  final double radiusFactor;

  const _CardLightWellPainter({
    required this.center,
    required this.color,
    this.radiusFactor = 0.56,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final radius =
        (size.width > size.height ? size.width : size.height) * radiusFactor;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0.0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _CardLightWellPainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.color != color ||
      oldDelegate.radiusFactor != radiusFactor;
}
