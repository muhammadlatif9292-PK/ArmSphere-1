import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// Forged Mythic Slate Matte Obsidian Surface Card.
///
/// Features:
/// - Matte obsidian fill (`#13161D`) calibrated for WCAG-AA text contrast.
/// - Subtle 1px top metallic hairline highlight.
/// - Optional semantic left edge accent (e.g. emerald verified, amber provisional,
///   gold prestige, or combat corner accent).
/// - Low-cost press feedback that honors [ReducedMotion.isReduced] and uses
///   zero [BackdropFilter] passes so scrolling stays smooth.
class ForgedSurfaceCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? borderColor;
  final Color? edgeAccentColor;
  final bool showTopHairline;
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
    this.onTap,
    this.semanticLabel,
  });

  @override
  State<ForgedSurfaceCard> createState() => _ForgedSurfaceCardState();
}

class _ForgedSurfaceCardState extends State<ForgedSurfaceCard> {
  bool _isPressed = false;

  void _setPressed(bool value) {
    if (widget.onTap == null || _isPressed == value) return;
    setState(() => _isPressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final reduced = ReducedMotion.isReduced(context);
    final radius = BorderRadius.circular(widget.borderRadius);
    final effectiveBg = widget.backgroundColor ?? tokens.cardSurface;
    final effectiveBorder = widget.borderColor ?? tokens.cardBorder;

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
            borderRadius: radius,
            border: Border.all(
              color: effectiveBorder,
              width: 1.0,
            ),
          ),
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
                Padding(
                  padding: widget.edgeAccentColor != null
                      ? widget.padding.add(const EdgeInsets.only(left: 3.0))
                      : widget.padding,
                  child: widget.child,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.onTap != null) {
      card = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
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
