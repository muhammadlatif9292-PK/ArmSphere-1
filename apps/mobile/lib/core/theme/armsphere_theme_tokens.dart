import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';

/// Selectable ArmSphere visual theme families (MYTH-02B Dual Visual Theme Engine).
///
/// Both families share one unified widget tree, identical routes, and identical
/// WCAG-AA legibility, opaque modal, zero-marquee, and reduced-motion guardrails.
enum ArmSphereVisualTheme {
  /// Original Titanium Luxe / Premium Combat Slate visual family with original
  /// championship photography, cool titanium borders, and crisp crimson/gold balance.
  classicArena,

  /// Forged Mythic visual family with warm volcanic obsidian (`#090705`),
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

/// Canonical Dynamic Design Tokens for the ArmSphere Visual Theme Engine.
///
/// Attached to `ThemeData.extensions` so every screen and shared widget reads
/// from ONE single source of truth via `ArmSphereThemeTokens.of(context)`
/// without duplicating screens or hardcoding a single theme family.
///
/// Supports both dark visual families ([classicArena], [forgedMythic]) and
/// an independently calibrated warm-stone Light Theme ([lightArena]).
@immutable
class ArmSphereThemeTokens extends ThemeExtension<ArmSphereThemeTokens> {
  final ArmSphereVisualTheme visualTheme;
  final Brightness brightness;

  // Canvas & Surface Elevation Ladder
  final Color canvas;
  final Color cardSurface;
  final Color denseCardSurface;
  final Color recessedSurface;
  final Color actionBarSurface;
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
    this.brightness = Brightness.dark,
    required this.canvas,
    required this.cardSurface,
    required this.denseCardSurface,
    required this.recessedSurface,
    required this.actionBarSurface,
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

  /// Classic Arena preset — Refined Neutral Titanium-Obsidian Smoked Glass.
  ///
  /// Grounded neutral graphite-obsidian (`#101116` @ 78% standard / `#13141A`
  /// @ 88% dense) keeps championship photography atmospheric around edges while
  /// delivering crisp card separation, clean titanium borders, and WCAG-AA
  /// typography across every density tier.
  factory ArmSphereThemeTokens.classicArena() => const ArmSphereThemeTokens(
        visualTheme: ArmSphereVisualTheme.classicArena,
        brightness: Brightness.dark,
        canvas: Color(0xFF060608),
        cardSurface: Color(0xC7101116),
        denseCardSurface: Color(0xE013141A),
        recessedSurface: Color(0xD90A0B0F),
        actionBarSurface: Color(0xF50E0F14),
        cardBorder: Color(0x2EFFFFFF),
        cardBorderBottom: Color(0x18FFFFFF),
        cardTopHairline: Color(0x42FFFFFF),
        cardSheenTop: Color(0x0BFFFFFF),
        cardSheenBottom: Color(0x36000000),
        modalSurface: Color(0xF50E0F14),
        appBarSurface: Color(0xDB08090C),
        warmEmberAccent: Color(0xFF18181D),
        emberVignetteOpacity: 0.12,
        scrimBase: Color(0xFF050507),
        primaryAccent: Color(0xFFD4AF5A),
        primaryAccentLight: Color(0xFFF5E096),
        primaryAccentDeep: Color(0xFF997A15),
        combatCrimson: Color(0xFFE23B3B),
        combatSteelBlue: Color(0xFF38BDF8),
        semanticEmerald: Color(0xFF7CD4AE),
        semanticAmber: Color(0xFFF59E0B),
        navCapsuleFill: Color(0xEB0B0C10),
        navCapsuleBorder: Color(0x30FFFFFF),
        navTopHairline: Color(0x40FFFFFF),
        navActiveFill: Color(0x3DE23B3B),
        navActiveBorder: Color(0xFFE23B3B),
        navActiveIcon: Color(0xFFFFFFFF),
        navInactiveIcon: Color(0xFFD6D6DC),
        shimmerBase: Color(0xB30C0D12),
        shimmerHighlight: Color(0xD91E2028),
        textPure: Color(0xFFFFFFFF),
        textPrimary: Color(0xFFF5F5F8),
        textSecondary: Color(0xFFC8C8D2),
        textMuted: Color(0xFFA2A2AE),
      );

  /// Forged Mythic preset — Warm Volcanic Obsidian & Brushed Championship Gold.
  ///
  /// Deep warm roasted-charcoal surfaces (`#140E0A` @ 78% standard / `#16100C`
  /// @ 88% dense, zero cold navy tint) harmonize with molten ember and gold
  /// championship artwork while preventing background interference behind
  /// dense information, biometrics, schedules, and action bars.
  factory ArmSphereThemeTokens.forgedMythic() => const ArmSphereThemeTokens(
        visualTheme: ArmSphereVisualTheme.forgedMythic,
        brightness: Brightness.dark,
        canvas: Color(0xFF090705),
        cardSurface: Color(0xC7140E0A),
        denseCardSurface: Color(0xE016100C),
        recessedSurface: Color(0xD90E0A07),
        actionBarSurface: Color(0xF5120D09),
        cardBorder: Color(0x47E6C274),
        cardBorderBottom: Color(0x249C6D22),
        cardTopHairline: Color(0x5CEAD090),
        cardSheenTop: Color(0x0CF2C96B),
        cardSheenBottom: Color(0x3D080503),
        modalSurface: Color(0xF5120D09),
        appBarSurface: Color(0xDB0B0806),
        warmEmberAccent: Color(0xFF2A180D),
        emberVignetteOpacity: 0.22,
        scrimBase: Color(0xFF070504),
        primaryAccent: Color(0xFFD4AF5A),
        primaryAccentLight: Color(0xFFF2CE7E),
        primaryAccentDeep: Color(0xFF9E7424),
        combatCrimson: Color(0xFFDC2626),
        combatSteelBlue: Color(0xFF38BDF8),
        semanticEmerald: Color(0xFF7CD4AE),
        semanticAmber: Color(0xFFF59E0B),
        navCapsuleFill: Color(0xEB100B08),
        navCapsuleBorder: Color(0x52D4AF5A),
        navTopHairline: Color(0x61F5D27F),
        navActiveFill: Color(0x3DD4AF5A),
        navActiveBorder: Color(0xFFF2CE7E),
        navActiveIcon: Color(0xFFFFE4A0),
        navInactiveIcon: Color(0xFFD8CFC2),
        shimmerBase: Color(0xB3140E0A),
        shimmerHighlight: Color(0xD92B1D12),
        textPure: Color(0xFFFFFFFF),
        textPrimary: Color(0xFFF7F2EA),
        textSecondary: Color(0xFFD0C5B6),
        textMuted: Color(0xFFA99D8E),
      );

  /// Light Arena preset — Independently Designed Warm Championship Ivory & Stone.
  ///
  /// Never an inverted dark theme: pairs a calm warm-stone canvas (`#F4F0E8`)
  /// with elevated warm alabaster cards (`#FCF9F4`), sandstone hairline borders,
  /// deep obsidian ink (`#1E1915`), and WCAG-AA antique championship bronze
  /// (`#8F6518`) accents so every card, chip, and bar reads cleanly in daylight.
  factory ArmSphereThemeTokens.lightArena({
    ArmSphereVisualTheme visualTheme = ArmSphereVisualTheme.forgedMythic,
  }) =>
      ArmSphereThemeTokens(
        visualTheme: visualTheme,
        brightness: Brightness.light,
        canvas: const Color(0xFFF4F0E8),
        cardSurface: const Color(0xFAFCF9F4),
        denseCardSurface: const Color(0xFFFFFFFF),
        recessedSurface: const Color(0xFFECE5D8),
        actionBarSurface: const Color(0xFAFAF6EE),
        cardBorder: const Color(0xFFD9CEBC),
        cardBorderBottom: const Color(0xFFC9BBA6),
        cardTopHairline: const Color(0xFFFFFFFF),
        cardSheenTop: const Color(0x40FFFFFF),
        cardSheenBottom: const Color(0x0A8C7A60),
        modalSurface: const Color(0xFFFCF9F4),
        appBarSurface: const Color(0xF2F4F0E8),
        warmEmberAccent: const Color(0xFFE7DAC6),
        emberVignetteOpacity: 0.06,
        scrimBase: const Color(0xFFF4F0E8),
        primaryAccent: const Color(0xFF7D540D),
        primaryAccentLight: const Color(0xFFA06E1B),
        primaryAccentDeep: const Color(0xFF5E3E08),
        combatCrimson: const Color(0xFFB91C1C),
        combatSteelBlue: const Color(0xFF0369A1),
        semanticEmerald: const Color(0xFF046A4D),
        semanticAmber: const Color(0xFF9A4606),
        navCapsuleFill: const Color(0xF5FAF6EE),
        navCapsuleBorder: const Color(0xFFD4C6B0),
        navTopHairline: const Color(0xFFFFFFFF),
        navActiveFill: const Color(0x267D540D),
        navActiveBorder: const Color(0xFF7D540D),
        navActiveIcon: const Color(0xFF66440A),
        navInactiveIcon: const Color(0xFF5A5145),
        shimmerBase: const Color(0xFFE6DEC8),
        shimmerHighlight: const Color(0xFFF5EFE3),
        textPure: const Color(0xFF14110E),
        textPrimary: const Color(0xFF1E1915),
        textSecondary: const Color(0xFF4B4238),
        textMuted: const Color(0xFF63584B),
      );

  /// Returns the canonical token preset matching [visualTheme] and [brightness].
  factory ArmSphereThemeTokens.forTheme(
    ArmSphereVisualTheme visualTheme, {
    Brightness brightness = Brightness.dark,
  }) {
    if (brightness == Brightness.light) {
      return ArmSphereThemeTokens.lightArena(visualTheme: visualTheme);
    }
    return switch (visualTheme) {
      ArmSphereVisualTheme.classicArena => ArmSphereThemeTokens.classicArena(),
      ArmSphereVisualTheme.forgedMythic => ArmSphereThemeTokens.forgedMythic(),
    };
  }

  /// Safe context accessor — returns the active [ArmSphereThemeTokens] extension
  /// or falls back to [kDefaultArmSphereVisualTheme] matching the ambient theme
  /// brightness when mounted inside a minimal test `MaterialApp`.
  static ArmSphereThemeTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<ArmSphereThemeTokens>() ??
        ArmSphereThemeTokens.forTheme(
          kDefaultArmSphereVisualTheme,
          brightness: theme.brightness,
        );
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

  /// Subtle vertical crystal glass sheen layered over cards.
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

  /// Subtle theme-aware surface elevation shadows for clean card separation.
  List<BoxShadow> get cardElevationShadows => isLight
      ? <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF3A2D1D).withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: const Color(0xFF3A2D1D).withValues(alpha: 0.04),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ]
      : <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ];

  /// Crisp text shadow in dark themes; omitted in light mode to prevent muddy halos.
  List<Shadow>? get adaptiveTextShadows => isLight
      ? null
      : const <Shadow>[
          Shadow(
            color: Color(0xCC000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ];

  /// Whether the active theme family is [ArmSphereVisualTheme.forgedMythic].
  bool get isForgedMythic => visualTheme == ArmSphereVisualTheme.forgedMythic;

  /// Whether the active theme family is [ArmSphereVisualTheme.classicArena].
  bool get isClassicArena => visualTheme == ArmSphereVisualTheme.classicArena;

  /// Whether the active theme uses [Brightness.light].
  bool get isLight => brightness == Brightness.light;

  /// Semantic shorthand aliases for MYTH-03..06A surface compatibility.
  Color get emerald => semanticEmerald;
  Color get amber => semanticAmber;
  Color get cardTopHighlight => cardTopHairline;
  Color get surfaceElevated => cardSurface;
  Color get denseReadableCard => denseCardSurface;
  Color get borderSubtle => cardBorder;

  /// Refined Championship Jade / Deep Pine Emerald badge substrate & rim
  /// (`#0D261E @ 0.48` fill, `#3B8266 @ 0.38` rim in dark themes; calm pine tint in light mode).
  Color get jadeBadgeSurface =>
      isLight ? const Color(0x1F046A4D) : const Color(0x7A0D261E);
  Color get jadeBadgeBorder =>
      isLight ? const Color(0x5C046A4D) : const Color(0x613B8266);

  @override
  ArmSphereThemeTokens copyWith({
    ArmSphereVisualTheme? visualTheme,
    Brightness? brightness,
    Color? canvas,
    Color? cardSurface,
    Color? denseCardSurface,
    Color? recessedSurface,
    Color? actionBarSurface,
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
      brightness: brightness ?? this.brightness,
      canvas: canvas ?? this.canvas,
      cardSurface: cardSurface ?? this.cardSurface,
      denseCardSurface: denseCardSurface ?? this.denseCardSurface,
      recessedSurface: recessedSurface ?? this.recessedSurface,
      actionBarSurface: actionBarSurface ?? this.actionBarSurface,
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
      brightness: t < 0.5 ? brightness : other.brightness,
      canvas: Color.lerp(canvas, other.canvas, t) ?? canvas,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t) ?? cardSurface,
      denseCardSurface:
          Color.lerp(denseCardSurface, other.denseCardSurface, t) ??
              denseCardSurface,
      recessedSurface:
          Color.lerp(recessedSurface, other.recessedSurface, t) ??
              recessedSurface,
      actionBarSurface:
          Color.lerp(actionBarSurface, other.actionBarSurface, t) ??
              actionBarSurface,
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
