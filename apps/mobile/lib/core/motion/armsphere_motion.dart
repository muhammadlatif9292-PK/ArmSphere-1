import 'package:flutter/material.dart';
import '../theme/armsphere_theme_tokens.dart';
import '../utils/reduced_motion.dart';

/// Three-tier timing & curve architecture for the ArmSphere Biomechanical
/// Motion Engine.
///
/// Grounded in the 6-stage biomechanics of a sanctioned armwrestling bout:
/// Approach -> Knuckle-Align -> Strap-Tension -> Torque & Leverage ->
/// Isometric Hold -> Decisive Pin & Release.
class ArmSphereMotion {
  const ArmSphereMotion._();

  // ── Tier 1: Everyday (Knuckle-Align, 90–220ms, zero bounce) ─────────────
  static const Duration pressDown = Duration(milliseconds: 90);
  static const Duration pressRelease = Duration(milliseconds: 160);
  static const Duration micro = Duration(milliseconds: 120);
  static const Duration everyday = Duration(milliseconds: 200);
  static const Duration accordion = Duration(milliseconds: 220);
  static const Duration tabReturnTop = Duration(milliseconds: 260);
  static const Duration dialogSettle = Duration(milliseconds: 190);
  static const Duration menuUnfurl = Duration(milliseconds: 160);
  static const Duration pushTransition = Duration(milliseconds: 230);
  static const Duration popTransition = Duration(milliseconds: 200);
  static const Duration breadcrumbRecall = Duration(milliseconds: 160);
  static const Duration receiptSeal = Duration(milliseconds: 260);

  // ── Tier 2: Expressive (Torque & Mass, 240–420ms) ──────────────────────
  static const Duration tensionPreload = Duration(milliseconds: 60);
  static const Duration pronationSwitch = Duration(milliseconds: 240);
  static const Duration themeMorph = Duration(milliseconds: 280);
  static const Duration sheetSettle = Duration(milliseconds: 280);
  static const Duration chalkTrace = Duration(milliseconds: 260);
  static const Duration heroFlight = Duration(milliseconds: 340);
  static const Duration sparklineDraw = Duration(milliseconds: 380);
  static const Duration chalkMistRelease = Duration(milliseconds: 380);
  static const Duration gripLockCrest = Duration(milliseconds: 420);

  // ── Tier 3: Signature (Decisive Pin, 450–720ms, rare / non-blocking) ───
  static const Duration waxSeal = Duration(milliseconds: 400);
  static const Duration ironPlateSeat = Duration(milliseconds: 450);
  static const Duration noirAuraReveal = Duration(milliseconds: 480);
  static const Duration faceOffSignature = Duration(milliseconds: 550);
  static const Duration pinPadSlam = Duration(milliseconds: 580);
  static const Duration tensionHold = Duration(milliseconds: 560);
  static const Duration crestForge = Duration(milliseconds: 700);

  // ── Calibrated Living Cue ──────────────────────────────────────────────
  static const Duration heartbeatPeriod = Duration(milliseconds: 1800);

  // ── Reduced Motion Ceiling ─────────────────────────────────────────────
  static const Duration reducedFade = Duration(milliseconds: 110);

  // ── Canonical Zero-Bounce Curves ───────────────────────────────────────
  static const Curve knuckleAlignCurve = Curves.easeOutCubic;
  static const Curve torqueMassCurve = Cubic(0.16, 1.0, 0.3, 1.0);
  static const Curve deadStopCurve = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve popReverseCurve = Curves.easeInCubic;

  /// Resolves [normal] duration to [Duration.zero] under reduced motion.
  static Duration resolve(BuildContext context, Duration normal) {
    return ReducedMotion.duration(context, normal);
  }

  /// Resolves [normal] to a crisp `<=120ms` opacity fade duration when
  /// reduced motion is requested, preserving clean state legibility.
  static Duration resolveFade(BuildContext context, Duration normal) {
    return ReducedMotion.isReduced(context) ? reducedFade : normal;
  }

  /// Resolves [normal] curve to [Curves.linear] under reduced motion.
  static Curve resolveCurve(BuildContext context, Curve normal) {
    return ReducedMotion.curve(context, normal);
  }

  /// Clamps desktop/web pointer-only magnetic attraction offset strictly
  /// within `<= 3.5px` on each axis.
  static Offset clampPointerMagnet(Offset rawDelta, {double maxShift = 3.5}) {
    final limit = maxShift.clamp(0.0, 4.0);
    return Offset(
      rawDelta.dx.clamp(-limit, limit),
      rawDelta.dy.clamp(-limit, limit),
    );
  }
}

/// Theme-specific material & lighting physics derived from the active
/// [ArmSphereThemeTokens]. Both `Classic Arena` and `Forged Mythic` share
/// identical biomechanics expressed through distinct material worlds.
@immutable
class ArmSphereMotionMaterial {
  final Color specularHighlight;
  final Color specularDeep;
  final Color glassSurface;
  final Color touchLightWell;
  final Color chalkMistColor;
  final Color activeHighlight;
  final Color rivalryRedCorner;
  final Color rivalryBlueCorner;
  final Color sealAccent;
  final Color jadeVerified;

  const ArmSphereMotionMaterial({
    required this.specularHighlight,
    required this.specularDeep,
    required this.glassSurface,
    required this.touchLightWell,
    required this.chalkMistColor,
    required this.activeHighlight,
    required this.rivalryRedCorner,
    required this.rivalryBlueCorner,
    required this.sealAccent,
    required this.jadeVerified,
  });

  factory ArmSphereMotionMaterial.fromTokens(ArmSphereThemeTokens tokens) {
    if (tokens.isLight) {
      return ArmSphereMotionMaterial(
        specularHighlight: const Color(0xFFFFFFFF),
        specularDeep: const Color(0xFFA06E1B),
        glassSurface: tokens.cardSurface,
        touchLightWell: const Color(0x1F7D540D),
        chalkMistColor: const Color(0x388C7A60),
        activeHighlight: tokens.primaryAccent,
        rivalryRedCorner: tokens.combatCrimson,
        rivalryBlueCorner: tokens.combatSteelBlue,
        sealAccent: tokens.primaryAccent,
        jadeVerified: tokens.semanticEmerald,
      );
    }

    if (tokens.isClassicArena) {
      // Classic Arena: ice-silver specular, jet-black crystal, crimson active,
      // cool magnesium chalk mist, broadcast crimson vs stadium blue.
      return const ArmSphereMotionMaterial(
        specularHighlight: Color(0xFFE5E7EB),
        specularDeep: Color(0xFF94A3B8),
        glassSurface: Color(0xC7060608),
        touchLightWell: Color(0x1CE5E7EB),
        chalkMistColor: Color(0x47E8EDF5),
        activeHighlight: Color(0xFFE23B3B),
        rivalryRedCorner: Color(0xFFE23B3B),
        rivalryBlueCorner: Color(0xFF38BDF8),
        sealAccent: Color(0xFFD4AF5A),
        jadeVerified: Color(0xFF7CD4AE),
      );
    }

    // Forged Mythic: molten champagne-gold specular, warm ember-obsidian crystal,
    // furnace-amber light well, warm golden-ash mist, ember-crimson vs glacial blue.
    return const ArmSphereMotionMaterial(
      specularHighlight: Color(0xFFF5D27F),
      specularDeep: Color(0xFFB5842A),
      glassSurface: Color(0xC70C0805),
      touchLightWell: Color(0x26E8A849),
      chalkMistColor: Color(0x4CF2D399),
      activeHighlight: Color(0xFFD4AF5A),
      rivalryRedCorner: Color(0xFFDC2626),
      rivalryBlueCorner: Color(0xFF38BDF8),
      sealAccent: Color(0xFFF2CE7E),
      jadeVerified: Color(0xFF7CD4AE),
    );
  }

  static ArmSphereMotionMaterial of(BuildContext context) {
    return ArmSphereMotionMaterial.fromTokens(ArmSphereThemeTokens.of(context));
  }
}
