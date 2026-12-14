import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';

/// Selectable ArmSphere visual theme families (MYTH-02B Dual Visual Theme Engine).
///
/// Both families share one unified widget tree, identical routes, and identical
/// WCAG-AA legibility, opaque modal, zero-marquee, and reduced-motion guardrails.
enum ArmSphereVisualTheme {
  /// Original Titanium Luxe / Premium Combat Slate visual family with original
  /// championship photography, cool slate borders, and crisp crimson/gold balance.
  classicArena,

  /// Forged Mythic visual family with warm volcanic obsidian (`#090A0E`),
  /// furnace-amber undertone (`#2A180D`), molten champagne-gold metallic gradient,
  /// and dedicated `assets/mythic/*.webp` artwork pack.
  forgedMythic;

  /// Human-readable display title used in Settings and accessibility labels.
  String get displayName => switch (this) {
        ArmSphereVisualTheme.classicArena => 'Classic Arena',
        ArmSphereVisualTheme.forgedMythic => 'Forged Mythic',
      };

  /// Concise subtitle describing the visual family.
  String get subtitle => switch (this) {
        ArmSphereVisualTheme.classicArena => 'Original Titanium Luxe',
        ArmSphereVisualTheme.forgedMythic => 'Warm Mythic Edition',
      };

  /// Stable string value persisted in local UI preferences.
  String get storageValue => name;

  /// Parses a persisted preference value safely, falling back to
  /// [kDefaultArmSphereVisualTheme] when unknown or absent.
  static ArmSphereVisualTheme fromStorageValue(String? raw) {
    final normalized = raw?.trim();
    for (final value in ArmSphereVisualTheme.values) {
      if (value.name == normalized) {
        return value;
      }
    }
    return kDefaultArmSphereVisualTheme;
  }
}

/// Single-line initial default visual theme on fresh installs.
///
/// Change this one constant to switch the out-of-the-box default between
/// [ArmSphereVisualTheme.forgedMythic] and [ArmSphereVisualTheme.classicArena].
const ArmSphereVisualTheme kDefaultArmSphereVisualTheme =
    ArmSphereVisualTheme.forgedMythic;

/// Canonical Dynamic Design Tokens for the ArmSphere Dual Visual Theme Engine.
///
/// Attached to `ThemeData.extensions` so every screen and shared widget reads
/// from ONE single source of truth via `ArmSphereThemeTokens.of(context)`
/// without duplicating screens or hardcoding a single theme family.
@immutable
class ArmSphereThemeTokens extends ThemeExtension<ArmSphereThemeTokens> {
  final ArmSphereVisualTheme visualTheme;

  // Canvas & Surfaces (Zero cold navy-blue tint)
  final Color canvas;
  final Color cardSurface;
  final Color denseCardSurface;
  final Color cardBorder;
  final Color cardBorderBottom;
  final Color cardTopHairline;
  final Color cardSheenTop;
  final Color cardSheenBottom;
  final Color modalSurface;
  final Color appBarSurface;

  // Atmospheric Accents & Scrims
  final Color warmEmberAccent;
  final double emberVignetteOpacity;
  final Color scrimBase;

  // Metallic & Combat Accents
  final Color primaryAccent;
  final Color primaryAccentLight;
  final Color primaryAccentDeep;
  final Color combatCrimson;
  final Color combatSteelBlue;
  final Color semanticEmerald;
  final Color semanticAmber;

  // Persistent Floating 5-Tab Navigation Capsule
  final Color navCapsuleFill;
  final Color navCapsuleBorder;
  final Color navTopHairline;
  final Color navActiveFill;
  final Color navActiveBorder;
  final Color navActiveIcon;
  final Color navInactiveIcon;

  // Shimmer Skeletons
  final Color shimmerBase;
  final Color shimmerHighlight;

  // High-Contrast Typography (>= 4.5:1 WCAG-AA over canvas/cardSurface)
  final Color textPure;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  const ArmSphereThemeTokens({
    required this.visualTheme,
    required this.canvas,
    required this.cardSurface,
    required this.denseCardSurface,
    required this.cardBorder,
    required this.cardBorderBottom,
    required this.cardTopHairline,
    required this.cardSheenTop,
    required this.cardSheenBottom,
    required this.modalSurface,
    required this.appBarSurface,
    required this.warmEmberAccent,
    required this.emberVignetteOpacity,
    required this.scrimBase,
    required this.primaryAccent,
    required this.primaryAccentLight,
    required this.primaryAccentDeep,
    required this.combatCrimson,
    required this.combatSteelBlue,
    required this.semanticEmerald,
    required this.semanticAmber,
    required this.navCapsuleFill,
    required this.navCapsuleBorder,
    required this.navTopHairline,
    required this.navActiveFill,
    required this.navActiveBorder,
    required this.navActiveIcon,
    required this.navInactiveIcon,
    required this.shimmerBase,
    required this.shimmerHighlight,
    required this.textPure,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
  });

  /// Classic Arena preset — Pure Neutral Jet-Obsidian Crystal Smoked Glass.
  ///
  /// Zero blue channel tint: neutral jet-obsidian (`#060608` @ 50%) with
  /// subtle top-to-bottom crystal sheen (`white @ 0.05` -> `black @ 0.18`),
  /// crisp 1px silver-white rims (`white @ 0.13`), and refined crimson active
  /// floating dock pill.
  factory ArmSphereThemeTokens.classicArena() => const ArmSphereThemeTokens(
        visualTheme: ArmSphereVisualTheme.classicArena,
        canvas: Color(0xFF050507),
        cardSurface: Color(0x80060608),
        denseCardSurface: Color(0xC7060608),
        cardBorder: Color(0x21FFFFFF),
        cardBorderBottom: Color(0x21FFFFFF),
        cardTopHairline: Color(0x3DFFFFFF),
        cardSheenTop: Color(0x0DFFFFFF),
        cardSheenBottom: Color(0x2E000000),
        modalSurface: Color(0xF00A0A0D),
        appBarSurface: Color(0xB8050507),
        warmEmberAccent: Color(0xFF18181D),
        emberVignetteOpacity: 0.10,
        scrimBase: Color(0xFF050507),
        primaryAccent: Color(0xFFD4AF5A),
        primaryAccentLight: Color(0xFFF5E096),
        primaryAccentDeep: Color(0xFF997A15),
        combatCrimson: Color(0xFFE23B3B),
        combatSteelBlue: Color(0xFF38BDF8),
        semanticEmerald: Color(0xFF10B981),
        semanticAmber: Color(0xFFF59E0B),
        navCapsuleFill: Color(0xCC070709),
        navCapsuleBorder: Color(0x24FFFFFF),
        navTopHairline: Color(0x38FFFFFF),
        navActiveFill: Color(0x38E23B3B),
        navActiveBorder: Color(0xFFE23B3B),
        navActiveIcon: Color(0xFFFFFFFF),
        navInactiveIcon: Color(0xFFD4D4D8),
        shimmerBase: Color(0x990A0A0D),
        shimmerHighlight: Color(0xCC1E1E24),
        textPure: Color(0xFFFFFFFF),
        textPrimary: Color(0xFFF6F6F8),
        textSecondary: Color(0xFFB4B4BC),
        textMuted: Color(0xFF90909A),
      );

  /// Forged Mythic preset — Warm Supernatural Molten-Obsidian Crystal Glass.
  ///
  /// Deep warm volcanic ember-obsidian (`#0C0805` @ 46%, zero cold blue) with
  /// delicate warm-gold sheen (`#F2C96B @ 0.06` -> `#090604 @ 0.22`), molten
  /// champagne-gold gradient hairlines (`#F5D27F @ 0.36` -> `#9C6D22 @ 0.14`),
  /// and radiant champagne-gold floating dock capsule.
  factory ArmSphereThemeTokens.forgedMythic() => const ArmSphereThemeTokens(
        visualTheme: ArmSphereVisualTheme.forgedMythic,
        canvas: Color(0xFF090705),
        cardSurface: Color(0x750C0805),
        denseCardSurface: Color(0xC20E0A07),
        cardBorder: Color(0x5CF5D27F),
        cardBorderBottom: Color(0x249C6D22),
        cardTopHairline: Color(0x80F5D27F),
        cardSheenTop: Color(0x0FF2C96B),
        cardSheenBottom: Color(0x38090604),
        modalSurface: Color(0xF00E0A07),
        appBarSurface: Color(0xB8090705),
        warmEmberAccent: Color(0xFF2A180D),
        emberVignetteOpacity: 0.22,
        scrimBase: Color(0xFF070504),
        primaryAccent: Color(0xFFD4AF5A),
        primaryAccentLight: Color(0xFFF2CE7E),
        primaryAccentDeep: Color(0xFF9E7424),
        combatCrimson: Color(0xFFDC2626),
        combatSteelBlue: Color(0xFF38BDF8),
        semanticEmerald: Color(0xFF10B981),
        semanticAmber: Color(0xFFF59E0B),
        navCapsuleFill: Color(0xCC0C0806),
        navCapsuleBorder: Color(0x47D4AF5A),
        navTopHairline: Color(0x5CF5D27F),
        navActiveFill: Color(0x47D4AF5A),
        navActiveBorder: Color(0xFFF2CE7E),
        navActiveIcon: Color(0xFFFFE4A0),
        navInactiveIcon: Color(0xFFE7DFD3),
        shimmerBase: Color(0x99120C08),
        shimmerHighlight: Color(0xCC2A1C12),
        textPure: Color(0xFFFFFFFF),
        textPrimary: Color(0xFFF8F4EE),
        textSecondary: Color(0xFFC2B7A8),
        textMuted: Color(0xFF9C9080),
      );

  /// Returns the canonical token preset matching [visualTheme].
  factory ArmSphereThemeTokens.forTheme(ArmSphereVisualTheme visualTheme) {
    return switch (visualTheme) {
      ArmSphereVisualTheme.classicArena => ArmSphereThemeTokens.classicArena(),
      ArmSphereVisualTheme.forgedMythic => ArmSphereThemeTokens.forgedMythic(),
    };
  }

  /// Safe context accessor — returns the active [ArmSphereThemeTokens] extension
  /// or falls back to [kDefaultArmSphereVisualTheme] when mounted inside a
  /// minimal test `MaterialApp` without explicit theme extensions.
  static ArmSphereThemeTokens of(BuildContext context) {
    return Theme.of(context).extension<ArmSphereThemeTokens>() ??
        ArmSphereThemeTokens.forTheme(kDefaultArmSphereVisualTheme);
  }

  /// Metallic primary gradient matching the active theme family.
  LinearGradient get primaryMetallicGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          primaryAccentLight,
          primaryAccent,
          primaryAccentDeep,
        ],
      );

  /// Subtle vertical crystal glass sheen layered over smoked-glass cards.
  LinearGradient get cardGlassGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const <double>[0.0, 0.45, 1.0],
        colors: <Color>[
          cardSheenTop,
          Colors.transparent,
          cardSheenBottom,
        ],
      );

  /// Whether the active theme family is [ArmSphereVisualTheme.forgedMythic].
  bool get isForgedMythic => visualTheme == ArmSphereVisualTheme.forgedMythic;

  /// Whether the active theme family is [ArmSphereVisualTheme.classicArena].
  bool get isClassicArena => visualTheme == ArmSphereVisualTheme.classicArena;

  /// Semantic shorthand aliases for MYTH-03..06A surface compatibility.
  Color get emerald => semanticEmerald;
  Color get amber => semanticAmber;
  Color get cardTopHighlight => cardTopHairline;
  Color get surfaceElevated => cardSurface;
  Color get denseReadableCard => denseCardSurface;
  Color get borderSubtle => cardBorder;

  @override
  ArmSphereThemeTokens copyWith({
    ArmSphereVisualTheme? visualTheme,
    Color? canvas,
    Color? cardSurface,
    Color? denseCardSurface,
    Color? cardBorder,
    Color? cardBorderBottom,
    Color? cardTopHairline,
    Color? cardSheenTop,
    Color? cardSheenBottom,
    Color? modalSurface,
    Color? appBarSurface,
    Color? warmEmberAccent,
    double? emberVignetteOpacity,
    Color? scrimBase,
    Color? primaryAccent,
    Color? primaryAccentLight,
    Color? primaryAccentDeep,
    Color? combatCrimson,
    Color? combatSteelBlue,
    Color? semanticEmerald,
    Color? semanticAmber,
    Color? navCapsuleFill,
    Color? navCapsuleBorder,
    Color? navTopHairline,
    Color? navActiveFill,
    Color? navActiveBorder,
    Color? navActiveIcon,
    Color? navInactiveIcon,
    Color? shimmerBase,
    Color? shimmerHighlight,
    Color? textPure,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
  }) {
    return ArmSphereThemeTokens(
      visualTheme: visualTheme ?? this.visualTheme,
      canvas: canvas ?? this.canvas,
      cardSurface: cardSurface ?? this.cardSurface,
      denseCardSurface: denseCardSurface ?? this.denseCardSurface,
      cardBorder: cardBorder ?? this.cardBorder,
      cardBorderBottom: cardBorderBottom ?? this.cardBorderBottom,
      cardTopHairline: cardTopHairline ?? this.cardTopHairline,
      cardSheenTop: cardSheenTop ?? this.cardSheenTop,
      cardSheenBottom: cardSheenBottom ?? this.cardSheenBottom,
      modalSurface: modalSurface ?? this.modalSurface,
      appBarSurface: appBarSurface ?? this.appBarSurface,
      warmEmberAccent: warmEmberAccent ?? this.warmEmberAccent,
      emberVignetteOpacity: emberVignetteOpacity ?? this.emberVignetteOpacity,
      scrimBase: scrimBase ?? this.scrimBase,
      primaryAccent: primaryAccent ?? this.primaryAccent,
      primaryAccentLight: primaryAccentLight ?? this.primaryAccentLight,
      primaryAccentDeep: primaryAccentDeep ?? this.primaryAccentDeep,
      combatCrimson: combatCrimson ?? this.combatCrimson,
      combatSteelBlue: combatSteelBlue ?? this.combatSteelBlue,
      semanticEmerald: semanticEmerald ?? this.semanticEmerald,
      semanticAmber: semanticAmber ?? this.semanticAmber,
      navCapsuleFill: navCapsuleFill ?? this.navCapsuleFill,
      navCapsuleBorder: navCapsuleBorder ?? this.navCapsuleBorder,
      navTopHairline: navTopHairline ?? this.navTopHairline,
      navActiveFill: navActiveFill ?? this.navActiveFill,
      navActiveBorder: navActiveBorder ?? this.navActiveBorder,
      navActiveIcon: navActiveIcon ?? this.navActiveIcon,
      navInactiveIcon: navInactiveIcon ?? this.navInactiveIcon,
      shimmerBase: shimmerBase ?? this.shimmerBase,
      shimmerHighlight: shimmerHighlight ?? this.shimmerHighlight,
      textPure: textPure ?? this.textPure,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
    );
  }

  @override
  ArmSphereThemeTokens lerp(
    covariant ThemeExtension<ArmSphereThemeTokens>? other,
    double t,
  ) {
    if (other is! ArmSphereThemeTokens) return this;
    return ArmSphereThemeTokens(
      visualTheme: t < 0.5 ? visualTheme : other.visualTheme,
      canvas: Color.lerp(canvas, other.canvas, t) ?? canvas,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t) ?? cardSurface,
      denseCardSurface:
          Color.lerp(denseCardSurface, other.denseCardSurface, t) ??
              denseCardSurface,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t) ?? cardBorder,
      cardBorderBottom:
          Color.lerp(cardBorderBottom, other.cardBorderBottom, t) ??
              cardBorderBottom,
      cardTopHairline:
          Color.lerp(cardTopHairline, other.cardTopHairline, t) ??
              cardTopHairline,
      cardSheenTop:
          Color.lerp(cardSheenTop, other.cardSheenTop, t) ?? cardSheenTop,
      cardSheenBottom:
          Color.lerp(cardSheenBottom, other.cardSheenBottom, t) ??
              cardSheenBottom,
      modalSurface:
          Color.lerp(modalSurface, other.modalSurface, t) ?? modalSurface,
      appBarSurface:
          Color.lerp(appBarSurface, other.appBarSurface, t) ?? appBarSurface,
      warmEmberAccent:
          Color.lerp(warmEmberAccent, other.warmEmberAccent, t) ??
              warmEmberAccent,
      emberVignetteOpacity:
          lerpDouble(emberVignetteOpacity, other.emberVignetteOpacity, t) ??
              emberVignetteOpacity,
      scrimBase: Color.lerp(scrimBase, other.scrimBase, t) ?? scrimBase,
      primaryAccent:
          Color.lerp(primaryAccent, other.primaryAccent, t) ?? primaryAccent,
      primaryAccentLight:
          Color.lerp(primaryAccentLight, other.primaryAccentLight, t) ??
              primaryAccentLight,
      primaryAccentDeep:
          Color.lerp(primaryAccentDeep, other.primaryAccentDeep, t) ??
              primaryAccentDeep,
      combatCrimson:
          Color.lerp(combatCrimson, other.combatCrimson, t) ?? combatCrimson,
      combatSteelBlue:
          Color.lerp(combatSteelBlue, other.combatSteelBlue, t) ??
              combatSteelBlue,
      semanticEmerald:
          Color.lerp(semanticEmerald, other.semanticEmerald, t) ??
              semanticEmerald,
      semanticAmber:
          Color.lerp(semanticAmber, other.semanticAmber, t) ?? semanticAmber,
      navCapsuleFill:
          Color.lerp(navCapsuleFill, other.navCapsuleFill, t) ?? navCapsuleFill,
      navCapsuleBorder:
          Color.lerp(navCapsuleBorder, other.navCapsuleBorder, t) ??
              navCapsuleBorder,
      navTopHairline:
          Color.lerp(navTopHairline, other.navTopHairline, t) ?? navTopHairline,
      navActiveFill:
          Color.lerp(navActiveFill, other.navActiveFill, t) ?? navActiveFill,
      navActiveBorder:
          Color.lerp(navActiveBorder, other.navActiveBorder, t) ??
              navActiveBorder,
      navActiveIcon:
          Color.lerp(navActiveIcon, other.navActiveIcon, t) ?? navActiveIcon,
      navInactiveIcon:
          Color.lerp(navInactiveIcon, other.navInactiveIcon, t) ??
              navInactiveIcon,
      shimmerBase: Color.lerp(shimmerBase, other.shimmerBase, t) ?? shimmerBase,
      shimmerHighlight:
          Color.lerp(shimmerHighlight, other.shimmerHighlight, t) ??
              shimmerHighlight,
      textPure: Color.lerp(textPure, other.textPure, t) ?? textPure,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t) ?? textPrimary,
      textSecondary:
          Color.lerp(textSecondary, other.textSecondary, t) ?? textSecondary,
      textMuted: Color.lerp(textMuted, other.textMuted, t) ?? textMuted,
    );
  }
}
