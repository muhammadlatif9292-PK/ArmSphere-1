import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Tabular numeral text primitive for ELO ratings, ranks, weights, countdowns,
/// and match scorelines.
///
/// Enforces `FontFeature.tabularFigures()` so numeric values align cleanly and
/// never cause horizontal layout jitter when updating.
class TabularMetricText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final String? semanticsLabel;

  const TabularMetricText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ??
        const TextStyle(
          fontFamily: AppTheme.fontDisplay,
          fontWeight: FontWeight.w700,
          fontSize: 16,
          color: AppTheme.textPure,
        );
    final existingFeatures = baseStyle.fontFeatures ?? const <FontFeature>[];
    final hasTabular = existingFeatures.contains(const FontFeature.tabularFigures());
    final mergedStyle = baseStyle.copyWith(
      fontFeatures: hasTabular
          ? existingFeatures
          : <FontFeature>[
              ...existingFeatures,
              const FontFeature.tabularFigures(),
            ],
    );

    return Text(
      text,
      style: mergedStyle,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      semanticsLabel: semanticsLabel,
    );
  }
}

/// Static, anti-marquee responsive name/title primitive.
///
/// Renders full two-line responsive athlete names, club titles, and event titles
/// without ever introducing scrolling marquees or animated tickers.
class StaticSafeNameText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int maxLines;
  final TextAlign textAlign;
  final double maxTextScaleFactor;
  final String? semanticsLabel;

  const StaticSafeNameText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 2,
    this.textAlign = TextAlign.start,
    this.maxTextScaleFactor = 1.35,
    this.semanticsLabel,
  }) : assert(maxLines >= 1);

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style ??
        const TextStyle(
          fontFamily: AppTheme.fontDisplay,
          fontWeight: FontWeight.w700,
          fontSize: 15,
          height: 1.25,
          color: AppTheme.textPure,
        );

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxTextScaleFactor,
      child: Text(
        text,
        style: effectiveStyle,
        maxLines: maxLines,
        softWrap: maxLines > 1,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlign,
        semanticsLabel: semanticsLabel,
      ),
    );
  }
}
