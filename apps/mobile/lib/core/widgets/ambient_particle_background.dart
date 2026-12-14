// lib/core/widgets/ambient_particle_background.dart
import 'package:flutter/material.dart';
import '../constants/asset_paths.dart';
import '../theme/app_theme.dart';
import 'armsphere_image.dart';

/// Full-Screen Crystal-Clear 9:16 Stage Background Substrate
///
/// Renders a 100% sharp, unblurred, full-viewport (`Positioned.fill`) 9:16 stage
/// artwork at 100% native opacity with `Alignment.topCenter` and the Crystal-Clear
/// Top Showcase 4-stop vertical scrim (`stops: [0.0, 0.36, 0.62, 1.0]`).
/// Zero stardust particles, zero cubic grids, and zero milky opacity filters.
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

  String _resolvePrimaryAsset() {
    if (backgroundAsset != null && backgroundAsset!.isNotEmpty) {
      return ArmSphereAssets.resolveSemanticAsset(backgroundAsset!);
    }
    if (isAdminMode) {
      switch (tabIndex) {
        case 4: // Official Dossier
          return ArmSphereAssets.stagePassportVault;
        default: // Command, Roster, Arena Ops, Governance
          return ArmSphereAssets.stageAdminGovernance;
      }
    }
    switch (tabIndex) {
      case 0: // Arena
        return ArmSphereAssets.stageArena;
      case 1: // Discover
        return ArmSphereAssets.stageDiscover;
      case 2: // Events / Championships
        return ArmSphereAssets.stageChampionshipBelts;
      case 3: // Community
        return ArmSphereAssets.stageCommunity;
      case 4: // Passport
        return ArmSphereAssets.stagePassportVault;
      default:
        return ArmSphereAssets.stageArena;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final resolvedAsset = _resolvePrimaryAsset();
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
                    ArmSphereImage(
                      assetPath: resolvedAsset,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      width: double.infinity,
                      height: double.infinity,
                      excludeFromSemantics: true,
                      showLoadingIndicator: false,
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
