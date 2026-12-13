import 'package:flutter/material.dart';
import '../constants/armsphere_asset_resolver.dart';
import '../theme/app_theme.dart';
import 'mythic_asset_image.dart';

/// Dual-Theme Full-Screen Backdrop Scaffold (MYTH-01 + MYTH-02B).
///
/// Resolves optional domain artwork through [ArmSphereVisualSlot] (via
/// [ArmSphereAssetResolver]) or an explicit [backgroundAsset], rendered beneath
/// a calibrated top/middle/bottom dark scrim and an optional subtle atmospheric
/// vignette driven dynamically by [ArmSphereThemeTokens.of].
///
/// Zero [BackdropFilter] is used anywhere in this scaffold so scrolling lists
/// and transitions stay locked at 60fps.
class MythicBackdropScaffold extends StatelessWidget {
  final ArmSphereVisualSlot? visualSlot;
  final String? classicAssetOverride;
  final String? backgroundAsset;
  final String? fallbackAsset;
  final AlignmentGeometry artworkAlignment;
  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final Widget? bottomNavigationBar;
  final bool extendBodyBehindAppBar;
  final bool extendBody;
  final bool? resizeToAvoidBottomInset;
  final bool safeAreaTop;
  final bool safeAreaBottom;
  final bool enableEmberVignette;
  final double topScrimOpacity;
  final double midScrimOpacity;
  final double bottomScrimOpacity;

  const MythicBackdropScaffold({
    super.key,
    this.visualSlot,
    this.classicAssetOverride,
    this.backgroundAsset,
    this.fallbackAsset,
    this.artworkAlignment = Alignment.topCenter,
    this.appBar,
    required this.body,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.bottomNavigationBar,
    this.extendBodyBehindAppBar = false,
    this.extendBody = true,
    this.resizeToAvoidBottomInset,
    this.safeAreaTop = false,
    this.safeAreaBottom = false,
    this.enableEmberVignette = false,
    this.topScrimOpacity = 0.56,
    this.midScrimOpacity = 0.78,
    this.bottomScrimOpacity = 0.94,
  });

  /// Resolves the active backdrop asset path for [context].
  String? resolvedBackgroundAsset(BuildContext context) {
    if (visualSlot != null) {
      final tokens = ArmSphereThemeTokens.of(context);
      return ArmSphereAssetResolver.resolve(
        visualSlot!,
        tokens.visualTheme,
        classicOverride: classicAssetOverride,
      );
    }
    return backgroundAsset;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);

    Widget content = body;
    if (safeAreaTop || safeAreaBottom) {
      content = SafeArea(
        top: safeAreaTop,
        bottom: safeAreaBottom,
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: tokens.canvas,
      extendBodyBehindAppBar: extendBodyBehindAppBar,
      extendBody: extendBody,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      appBar: appBar,
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      bottomNavigationBar: bottomNavigationBar,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Theme-aware deep base canvas
          Positioned.fill(
            child: ColoredBox(color: tokens.canvas),
          ),

          // 2. Dual-theme asset-safe artwork with guaranteed gradient fallback
          Positioned.fill(
            child: IgnorePointer(
              child: MythicAssetImage(
                visualSlot: visualSlot,
                classicAssetOverride: classicAssetOverride,
                assetPath: backgroundAsset,
                fallbackAssetPath: fallbackAsset,
                alignment: artworkAlignment,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                enableEmberAccent: enableEmberVignette,
              ),
            ),
          ),

          // 3. Consistent top/middle/bottom dark scrim for calm WCAG-AA legibility
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                key: const ValueKey<String>('mythic_backdrop_scrim'),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.48, 1.0],
                    colors: [
                      tokens.scrimBase.withValues(alpha: topScrimOpacity),
                      tokens.scrimBase.withValues(alpha: midScrimOpacity),
                      tokens.scrimBase.withValues(alpha: bottomScrimOpacity),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 4. Optional restrained atmospheric vignette (ember in Forged Mythic, cool slate in Classic Arena)
          if (enableEmberVignette)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  key: const ValueKey<String>('mythic_ember_vignette'),
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.0, -0.55),
                      radius: 1.15,
                      colors: [
                        tokens.warmEmberAccent
                            .withValues(alpha: tokens.emberVignetteOpacity),
                        tokens.warmEmberAccent.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 5. Foreground content
          content,
        ],
      ),
    );
  }
}

/// Harmonized Dual-Theme Sub-Screen AppBar (MYTH-01 + MYTH-02B).
///
/// Reads its matte header fill and bottom hairline dynamically from
/// [ArmSphereThemeTokens.of] with zero live [BackdropFilter].
class MythicAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Object? title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool centerTitle;
  final bool automaticallyImplyLeading;
  final double? toolbarHeight;

  const MythicAppBar({
    super.key,
    this.title,
    this.subtitle,
    this.leading,
    this.actions,
    this.bottom,
    this.centerTitle = false,
    this.automaticallyImplyLeading = true,
    this.toolbarHeight,
  });

  @override
  Size get preferredSize => Size.fromHeight(
        (toolbarHeight ?? kToolbarHeight) + (bottom?.preferredSize.height ?? 0.0),
      );

  Widget? _buildTitle(ArmSphereThemeTokens tokens) {
    if (title == null) return null;
    final Widget primary = title is Widget
        ? title as Widget
        : Text(
            title.toString(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontWeight: FontWeight.w700,
              fontSize: 18,
              color: tokens.textPure,
              letterSpacing: 0.2,
            ),
          );

    if (subtitle == null || subtitle!.trim().isEmpty) {
      return primary;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          centerTitle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        primary,
        Text(
          subtitle!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.fontBody,
            fontSize: 11.5,
            color: tokens.textSecondary,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);

    return AppBar(
      backgroundColor: tokens.appBarSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: centerTitle,
      automaticallyImplyLeading: automaticallyImplyLeading,
      toolbarHeight: toolbarHeight,
      leading: leading,
      actions: actions,
      bottom: bottom,
      title: _buildTitle(tokens),
      flexibleSpace: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.appBarSurface,
          border: Border(
            bottom: BorderSide(
              color: tokens.cardBorder,
              width: 1.0,
            ),
          ),
        ),
      ),
    );
  }
}
