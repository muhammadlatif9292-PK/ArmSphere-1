import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_theme.dart';

/// Compile-time flag allowing access to the private Motion Lab in a dedicated
/// Motion Lab test APK via `--dart-define=ARMSPHERE_MOTION_LAB=true`.
///
/// Normal public release workflows and release artifacts must never enable this.
const bool kMotionLabEnvFlag = bool.fromEnvironment('ARMSPHERE_MOTION_LAB');

/// Strict development-only access gate for `/dev/motion-lab` and the hidden
/// `"Motion Lab (Dev)"` row in Settings.
///
/// Never uses production roles (including `SystemAdmin`) as a substitute for a
/// development gate.
abstract final class MotionLabAccess {
  static bool canAccess({
    bool? debugModeOverride,
    bool? envFlagOverride,
  }) {
    final isDebug = debugModeOverride ?? kDebugMode;
    final hasEnvFlag = envFlagOverride ?? kMotionLabEnvFlag;
    return isDebug || hasEnvFlag;
  }
}

/// The 6 isolated Motion Lab experiment categories.
enum MotionLabCategory {
  nav('Nav'),
  cards('Cards'),
  controls('Controls'),
  overlays('Overlays'),
  stats('Stats'),
  signatures('Signatures');

  final String label;
  const MotionLabCategory(this.label);
}

/// Global intensity scalar applied to lab animations for quick tuning.
enum MotionLabIntensity {
  subtle('Subtle', 0.75),
  medium('Medium', 1.0),
  expressive('Expressive', 1.25);

  final String label;
  final double multiplier;
  const MotionLabIntensity(this.label, this.multiplier);
}

/// Metadata for a single `A` / `B` / `C` variant option in the studio strip.
class MotionLabVariantOption {
  final String code;
  final String label;
  final bool isRecommended;
  final MotionLabReadout readout;

  const MotionLabVariantOption({
    required this.code,
    required this.label,
    required this.readout,
    this.isRecommended = false,
  });
}

/// 1-line engineering readout describing the currently selected motion treatment.
class MotionLabReadout {
  final String curveName;
  final int baseDurationMs;
  final String hapticLabel;
  final String inputBadge;
  final String? note;

  const MotionLabReadout({
    required this.curveName,
    required this.baseDurationMs,
    required this.hapticLabel,
    this.inputBadge = 'Touch',
    this.note,
  });

  String formatSummary(MotionLabConfig config) {
    final effectiveMs = config.effectiveReducedMotion
        ? 0
        : (baseDurationMs * config.intensity.multiplier).round();
    final haptic = config.effectiveReducedMotion || !config.hapticsEnabled
        ? 'Off'
        : hapticLabel;
    final base = '$curveName • ${effectiveMs}ms • Haptic: $haptic • $inputBadge';
    if (note == null || note!.isEmpty) return base;
    return '$base • $note';
  }
}

/// Shared studio configuration passed down to each experiment stage.
class MotionLabConfig {
  final MotionLabIntensity intensity;
  final bool reducedMotion;
  final bool systemDisableAnimations;
  final bool hapticsEnabled;
  final int variantIndex;
  final int replayToken;

  const MotionLabConfig({
    required this.intensity,
    required this.reducedMotion,
    required this.systemDisableAnimations,
    required this.hapticsEnabled,
    required this.variantIndex,
    required this.replayToken,
  });

  bool get effectiveReducedMotion => reducedMotion || systemDisableAnimations;

  /// Scales [baseMs] by the chosen intensity multiplier, returning `Duration.zero`
  /// when reduced motion is active either locally or in OS accessibility settings.
  Duration scaleDuration(int baseMs) {
    if (effectiveReducedMotion || baseMs <= 0) {
      return Duration.zero;
    }
    final scaled = (baseMs * intensity.multiplier).round().clamp(16, 2000);
    return Duration(milliseconds: scaled);
  }

  /// Scales a physical displacement/amplitude value gently by intensity.
  double scaleAmp(double baseValue) {
    if (effectiveReducedMotion) return 0.0;
    return baseValue * intensity.multiplier;
  }

  Future<void> triggerSelectionHaptic() async {
    if (effectiveReducedMotion || !hapticsEnabled) return;
    await HapticFeedback.selectionClick();
  }

  Future<void> triggerLightHaptic() async {
    if (effectiveReducedMotion || !hapticsEnabled) return;
    await HapticFeedback.lightImpact();
  }

  Future<void> triggerMediumHaptic() async {
    if (effectiveReducedMotion || !hapticsEnabled) return;
    await HapticFeedback.mediumImpact();
  }

  Future<void> triggerHeavyHaptic() async {
    if (effectiveReducedMotion || !hapticsEnabled) return;
    await HapticFeedback.heavyImpact();
  }
}

/// Signature physics curves shared across the Motion Lab catalog.
abstract final class MotionLabCurves {
  /// Heavy iron deceleration with zero bounce.
  static const Curve ironSettle = Cubic(0.16, 1.0, 0.3, 1.0);

  /// Tight tactical snap suitable for straps and bezels.
  static const Curve strapCinch = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Smooth hydraulic ease for accordions and drawer glides.
  static const Curve hydraulic = Curves.easeInOutCubic;
}

/// Small reusable chip/pill used strictly inside Motion Lab controls.
class MotionLabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final bool showRecommendedDot;
  final VoidCallback onTap;
  final Key? buttonKey;

  const MotionLabPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.showRecommendedDot = false,
    this.buttonKey,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final accent = tokens.primaryAccent;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: buttonKey,
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.22)
                : tokens.denseReadableCard.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? accent
                  : tokens.cardBorder.withValues(alpha: 0.75),
              width: selected ? 1.2 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showRecommendedDot) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tokens.primaryAccentLight,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? tokens.textPure : tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
