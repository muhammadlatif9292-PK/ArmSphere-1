// lib/core/widgets/ambient_particle_background.dart
import 'package:flutter/material.dart';
import '../constants/armsphere_asset_resolver.dart';
import '../constants/asset_paths.dart';
import '../theme/app_theme.dart';
import 'armsphere_image.dart';
import 'mythic_asset_image.dart';

/// Full-Screen Crystal-Clear 9:16 Stage Background Substrate
///
/// Renders a 100% sharp, unblurred, full-viewport (`Positioned.fill`) 9:16 stage
/// artwork at 100% native opacity with `Alignment.topCenter` and the Crystal-Clear
/// Top Showcase edge vignette. Supports both Classic Arena and Forged Mythic.
class AmbientParticleBackground extends StatelessWidget {
  final Widget? child;
  final Color? particleColor;
  final int? tabIndex;
  final String? backgroundAsset;
  final bool isAdminMode;

  const AmbientParticleBackground({
    super.key,
    this.child,
    this.particleColor,
    this.tabIndex,
    this.backgroundAsset,
    this.isAdminMode = false,
  });

  ArmSphereVisualSlot _resolveVisualSlot() {
    if (isAdminMode) {
      return tabIndex == 4
          ? ArmSphereVisualSlot.passportSanctum
          : ArmSphereVisualSlot.adminCommand;
    }
    return switch (tabIndex) {
      0 => ArmSphereVisualSlot.arenaBackdrop,
      1 => ArmSphereVisualSlot.landmarkIslamabad,
      2 => ArmSphereVisualSlot.championshipBelt,
      3 => ArmSphereVisualSlot.landmarkLahore,
      4 => ArmSphereVisualSlot.passportSanctum,
      _ => ArmSphereVisualSlot.arenaBackdrop,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final customAsset = backgroundAsset?.trim();
    final bool hasCustomAsset = customAsset != null && customAsset.isNotEmpty;
    final view = View.maybeOf(context);
    final double dpr =
        view?.devicePixelRatio ?? MediaQuery.devicePixelRatioOf(context);
    final Size physicalSize =
        (view != null && dpr > 0 && view.physicalSize.height > 0)
            ? (view.physicalSize / dpr)
            : MediaQuery.sizeOf(context);
    final double targetWidth =
        physicalSize.width > 0 ? physicalSize.width : 400.0;
    final double targetHeight =
        physicalSize.height > 0 ? physicalSize.height : 840.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minWidth: targetWidth,
                maxWidth: targetWidth,
                minHeight: targetHeight,
                maxHeight: targetHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: tokens.canvas),
                    if (hasCustomAsset)
                      ArmSphereImage(
                        assetPath: ArmSphereAssets.resolveSemanticAsset(customAsset),
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        width: double.infinity,
                        height: double.infinity,
                        excludeFromSemantics: true,
                        showLoadingIndicator: false,
                      )
                    else
                      MythicAssetImage(
                        visualSlot: _resolveVisualSlot(),
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        width: double.infinity,
                        height: double.infinity,
                        enableEmberAccent: !tokens.isLight,
                        excludeFromSemantics: true,
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0.0, 0.14, 0.82, 1.0],
                          colors: [
                            tokens.scrimBase.withValues(alpha: 0.72),
                            const Color(0x00000000),
                            const Color(0x00000000),
                            tokens.scrimBase.withValues(alpha: 0.68),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (child != null) Positioned.fill(child: child!),
      ],
    );
  }
}
