// lib/core/widgets/crystal_gloss_card.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Reusable "Crystal Glassmorphism / Glossmorphism" Container Widget.
///
/// Refined for Cinematic Clarity:
/// 1. NO BLUR: Zero [BackdropFilter] or [ImageFilter.blur] for locked 60fps scrolling.
/// 2. GROUNDED SURFACE: Uses `tokens.cardSurface` so text and metrics never mix
///    into bright background artwork while preserving subtle glass sheen.
/// 3. SPECULAR BORDER: Crisp `1.0px` theme-aware rim border (`tokens.cardBorder`).
/// 4. ELEVATION: Restrained drop shadow (`tokens.cardElevationShadows`) for clear separation.
/// 5. FOREGROUND CONTRAST: Theme-aware foreground ink & adaptive shadows.
class CrystalGlossCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? borderColor;
  final double borderWidth;
  final double surfaceOpacity;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final Widget? backgroundArt;
  final List<BoxShadow>? customShadows;

  const CrystalGlossCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16.0),
    this.margin,
    this.borderRadius = 18.0,
    this.borderColor,
    this.borderWidth = 1.0,
    this.surfaceOpacity = 0.04,
    this.onTap,
    this.semanticLabel,
    this.backgroundArt,
    this.customShadows,
  }) : assert(surfaceOpacity >= 0.0 && surfaceOpacity <= 0.25);

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final effectiveRadius = BorderRadius.circular(borderRadius);
    final effectiveBorderColor = (borderColor != null &&
            borderColor != Colors.transparent)
        ? borderColor!
        : tokens.cardBorder;

    Widget cardBody = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        gradient: tokens.cardGlassGradient,
        borderRadius: effectiveRadius,
        border: Border.all(
          color: effectiveBorderColor,
          width: borderWidth,
        ),
        boxShadow: customShadows ?? tokens.cardElevationShadows,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
            (borderRadius - borderWidth).clamp(0.0, 48.0)),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            // Optional sharp internal card art (never blurred)
            if (backgroundArt != null)
              Positioned.fill(
                child: IgnorePointer(child: backgroundArt!),
              ),

            // High-Contrast Foreground Envelope
            Padding(
              padding: padding,
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  color: tokens.textPure,
                  shadows: tokens.adaptiveTextShadows,
                ),
                child: IconTheme.merge(
                  data: IconThemeData(
                    color: tokens.textPure,
                  ),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (onTap != null) {
      cardBody = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          onTap!();
        },
        child: cardBody,
      );
    }

    if (semanticLabel != null && semanticLabel!.isNotEmpty) {
      return Semantics(
        label: semanticLabel,
        button: onTap != null,
        container: true,
        child: cardBody,
      );
    }

    return cardBody;
  }
}
