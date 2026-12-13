import 'package:flutter/material.dart';
import '../constants/armsphere_asset_resolver.dart';
import '../constants/asset_paths.dart';
import '../theme/app_theme.dart';
import 'armsphere_image.dart';

/// Unified Dual-Theme Circular Fighter Avatar (MYTH-05).
///
/// Renders:
/// 1. Competitor portrait (`imageUrl` or explicit `assetPath`) when available.
/// 2. Dual-theme silhouette default via [ArmSphereAssetResolver]
///    (`avatar_forged_silhouette_default.webp` in Forged Mythic,
///    `avatar_neutral_dark.webp` in Classic Arena).
/// 3. Level 2 / Level 3 safe fallback inside [ArmSphereImage.avatar] with
///    obsidian gradient + champagne gold initial monogram if any asset fails.
///
/// Includes a restrained dark-edge vignette and molten-gold or combat-corner
/// hairline ring without continuous animations or GPU blur.
class MythicFighterAvatar extends StatelessWidget {
  final String? imageUrl;
  final String? assetPath;
  final String? initial;
  final double size;
  final int? cacheWidth;
  final int? cacheHeight;
  final Color? borderColor;
  final double borderWidth;
  final EdgeInsetsGeometry padding;
  final List<BoxShadow>? boxShadow;
  final bool showEdgeVignette;
  final String? semanticLabel;
  final bool excludeFromSemantics;
  final bool showLoadingIndicator;
  final bool useDefaultSilhouetteWhenEmpty;

  const MythicFighterAvatar({
    super.key,
    this.imageUrl,
    this.assetPath,
    this.initial,
    this.size = 48.0,
    this.cacheWidth,
    this.cacheHeight,
    this.borderColor,
    this.borderWidth = 1.5,
    this.padding = EdgeInsets.zero,
    this.boxShadow,
    this.showEdgeVignette = true,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.showLoadingIndicator = true,
    this.useDefaultSilhouetteWhenEmpty = true,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final trimmedUrl = imageUrl?.trim();
    final hasImageUrl = trimmedUrl != null && trimmedUrl.isNotEmpty;
    final trimmedAsset = assetPath?.trim();
    final hasExplicitAsset = trimmedAsset != null && trimmedAsset.isNotEmpty;

    final String? effectiveAssetPath = hasImageUrl
        ? null
        : (hasExplicitAsset
            ? trimmedAsset
            : (useDefaultSilhouetteWhenEmpty
                ? ArmSphereAssetResolver.resolve(
                    ArmSphereVisualSlot.defaultFighterAvatar,
                    tokens.visualTheme,
                  )
                : null));

    final effectiveBorderColor = borderColor ?? tokens.primaryAccent;

    Widget avatarCore = ArmSphereImage.avatar(
      imageUrl: hasImageUrl ? trimmedUrl : null,
      assetPath: effectiveAssetPath,
      initial: initial,
      size: size,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      fallbackAsset: ArmSphereAssets.avatarNeutralDark,
      semanticLabel: semanticLabel,
      excludeFromSemantics: excludeFromSemantics,
      showLoadingIndicator: showLoadingIndicator,
    );

    if (showEdgeVignette) {
      avatarCore = SizedBox(
        width: size,
        height: size,
        child: ClipOval(
          child: Stack(
            fit: StackFit.expand,
            children: [
              avatarCore,
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 0.92,
                      stops: const [0.58, 1.0],
                      colors: [
                        Colors.transparent,
                        tokens.canvas.withValues(alpha: 0.56),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: tokens.cardSurface,
        border: Border.all(
          color: effectiveBorderColor,
          width: borderWidth,
        ),
        boxShadow: boxShadow,
      ),
      child: avatarCore,
    );
  }
}
