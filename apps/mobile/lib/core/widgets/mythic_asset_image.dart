import 'package:flutter/material.dart';
import '../constants/armsphere_asset_resolver.dart';
import '../constants/asset_paths.dart';
import '../theme/app_theme.dart';

/// Optional Mythic Slate artwork slot paths (`apps/mobile/assets/mythic/`).
///
/// Compatibility path registry alongside [ArmSphereAssetResolver] /
/// [ArmSphereVisualSlot]. Always render through [MythicAssetImage] or
/// [MythicBackdropScaffold] so missing `.webp` files gracefully fall back to
/// the theme-calibrated obsidian-ember gradient without ever throwing.
class MythicAssetSlots {
  const MythicAssetSlots._();

  // MYTH-02 / MYTH-02B canonical v1.2 filenames in assets/mythic/
  static const String heroRoleGripForged =
      'assets/mythic/hero_role_grip_forged.webp';
  static const String bgArenaMythicObsidian =
      'assets/mythic/bg_arena_mythic_obsidian.webp';
  static const String bgChampionshipBeltForged =
      'assets/mythic/bg_championship_belt_forged.webp';
  static const String bgTaleOfTapeRift =
      'assets/mythic/bg_tale_of_tape_rift.webp';
  static const String bgPassportSanctumHalo =
      'assets/mythic/bg_passport_sanctum_halo.webp';
  static const String bgTrainingIronForge =
      'assets/mythic/bg_training_iron_forge.webp';
  static const String bgPodiumChampionsObsidian =
      'assets/mythic/bg_podium_champions_obsidian.webp';
  static const String avatarForgedSilhouetteDefault =
      'assets/mythic/avatar_forged_silhouette_default.webp';
  static const String landmarkIslamabadForged =
      'assets/mythic/landmark_islamabad_faisal.webp';
  static const String landmarkLahoreForged =
      'assets/mythic/landmark_lahore_minar.webp';

  // Core mythic backdrop slot aliases (preserved for backward compatibility)
  static const String splashHero = bgArenaMythicObsidian;
  static const String authBackdrop = bgArenaMythicObsidian;
  static const String arenaBackdrop = bgArenaMythicObsidian;
  static const String discoverBackdrop = landmarkIslamabadForged;
  static const String leaderboardBackdrop = bgPodiumChampionsObsidian;
  static const String tapeBackdrop = bgTaleOfTapeRift;
  static const String eventsBackdrop = bgChampionshipBeltForged;
  static const String matchDetailBackdrop = bgTaleOfTapeRift;
  static const String trainingBackdrop = bgTrainingIronForge;
  static const String radarBackdrop = bgArenaMythicObsidian;
  static const String communityBackdrop = landmarkLahoreForged;
  static const String passportBackdrop = bgPassportSanctumHalo;
  static const String dossierBackdrop = bgPassportSanctumHalo;
  static const String organizationBackdrop = bgArenaMythicObsidian;
  static const String refereeBackdrop = bgArenaMythicObsidian;
  static const String adminBackdrop = bgArenaMythicObsidian;
}

/// Asset-safe dual-theme image wrapper (MYTH-01 + MYTH-02B).
///
/// Accepts either a dynamic [visualSlot] (recommended — automatically resolves
/// via [ArmSphereAssetResolver] against the active [ArmSphereThemeTokens]) or
/// an explicit [assetPath].
///
/// Fallback behavior:
/// - When [visualSlot] is used in [ArmSphereVisualTheme.forgedMythic] and the
///   `.webp` asset is not yet present in `assets/mythic/`, degrades directly to
///   the Forged Mythic obsidian-ember gradient (never throwing and never showing
///   a broken image icon).
/// - When [visualSlot] is used in [ArmSphereVisualTheme.classicArena], loads
///   the verified original bundled asset (with optional [classicAssetOverride]).
/// - Legacy explicit [assetPath] + [fallbackAssetPath] calls retain their full
///   primary -> fallback -> gradient ladder.
class MythicAssetImage extends StatelessWidget {
  final ArmSphereVisualSlot? visualSlot;
  final String? classicAssetOverride;
  final String? assetPath;
  final String? fallbackAssetPath;
  final double? width;
  final double? height;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final BorderRadius? borderRadius;
  final bool excludeFromSemantics;
  final String? semanticLabel;
  final bool enableEmberAccent;
  final List<Color>? fallbackGradientColors;
  final Widget? fallbackChild;
  final bool transparentFallbackOnError;

  const MythicAssetImage({
    super.key,
    this.visualSlot,
    this.classicAssetOverride,
    this.assetPath,
    this.fallbackAssetPath,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.borderRadius,
    this.excludeFromSemantics = true,
    this.semanticLabel,
    this.enableEmberAccent = false,
    this.fallbackGradientColors,
    this.fallbackChild,
    this.transparentFallbackOnError = false,
  });

  /// Resolves the active primary asset path for [context].
  String? resolvedAssetPath(BuildContext context) {
    if (visualSlot != null) {
      final tokens = ArmSphereThemeTokens.of(context);
      return ArmSphereAssetResolver.resolve(
        visualSlot!,
        tokens.visualTheme,
        classicOverride: classicAssetOverride,
      );
    }
    return assetPath?.trim();
  }

  Widget _buildGradientFallback(ArmSphereThemeTokens tokens) {
    if (transparentFallbackOnError) {
      return SizedBox(
        key: const ValueKey<String>('mythic_asset_transparent_fallback'),
        width: width,
        height: height,
        child: fallbackChild,
      );
    }

    final bool warmGradient = enableEmberAccent || tokens.isForgedMythic;
    final colors = fallbackGradientColors ??
        (warmGradient
            ? <Color>[
                tokens.canvas,
                tokens.cardSurface,
                tokens.warmEmberAccent,
                tokens.canvas,
              ]
            : <Color>[
                tokens.canvas,
                tokens.cardSurface,
                tokens.canvas,
              ]);

    return DecoratedBox(
      key: const ValueKey<String>('mythic_asset_gradient_fallback'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: SizedBox(
        width: width,
        height: height,
        child: fallbackChild,
      ),
    );
  }

  Widget _buildSecondaryOrGradient(ArmSphereThemeTokens tokens) {
    // In Forged Mythic visualSlot mode, missing mythic .webp files fall back
    // directly to the Forged Mythic obsidian-ember gradient so the two visual
    // theme families remain cleanly distinct even before custom art is dropped.
    if (visualSlot != null && tokens.isForgedMythic) {
      return _buildGradientFallback(tokens);
    }

    final secondary = fallbackAssetPath?.trim();
    if (secondary == null || secondary.isEmpty) {
      return _buildGradientFallback(tokens);
    }
    final resolvedSecondary = ArmSphereAssets.resolveSemanticAsset(secondary);
    return Image.asset(
      resolvedSecondary,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      excludeFromSemantics: excludeFromSemantics,
      errorBuilder: (_, __, ___) => _buildGradientFallback(tokens),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final primary = resolvedAssetPath(context)?.trim();
    Widget content;

    if (primary == null || primary.isEmpty) {
      content = _buildSecondaryOrGradient(tokens);
    } else {
      final resolvedPrimary = ArmSphereAssets.resolveSemanticAsset(primary);
      content = Image.asset(
        resolvedPrimary,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: excludeFromSemantics,
        errorBuilder: (_, __, ___) => _buildSecondaryOrGradient(tokens),
      );
    }

    if (borderRadius != null) {
      content = ClipRRect(
        borderRadius: borderRadius!,
        child: content,
      );
    }

    if (!excludeFromSemantics &&
        semanticLabel != null &&
        semanticLabel!.trim().isNotEmpty) {
      return Semantics(
        label: semanticLabel,
        image: true,
        child: content,
      );
    }

    return content;
  }
}
