import 'package:flutter/material.dart';

/// Shared accessibility reduced-motion helper for Forged Mythic Slate.
///
/// Honors platform `MediaQuery.disableAnimationsOf(context)` so every
/// motion primitive, press feedback animation, and shimmer controller degrades
/// cleanly to instant/static state when reduced motion is enabled.
class ReducedMotion {
  const ReducedMotion._();

  /// Returns `true` when the user or OS requests reduced/disabled animations.
  static bool isReduced(BuildContext context) {
    return MediaQuery.disableAnimationsOf(context);
  }

  /// Resolves [normal] duration to [Duration.zero] when reduced motion is active.
  static Duration duration(BuildContext context, Duration normal) {
    return isReduced(context) ? Duration.zero : normal;
  }

  /// Resolves [normal] curve to [Curves.linear] when reduced motion is active.
  static Curve curve(BuildContext context, Curve normal) {
    return isReduced(context) ? Curves.linear : normal;
  }
}
