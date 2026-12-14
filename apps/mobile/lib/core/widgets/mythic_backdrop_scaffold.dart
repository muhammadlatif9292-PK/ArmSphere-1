import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants/armsphere_asset_resolver.dart';
import '../theme/app_theme.dart';
import 'mythic_asset_image.dart';

/// Dual-Theme Full-Screen Backdrop Scaffold (MYTH-01 + MYTH-02B + MYTH-VISUAL-RESCUE).
///
/// Resolves optional domain artwork through [ArmSphereVisualSlot] (via
/// [ArmSphereAssetResolver]) or an explicit [backgroundAsset], rendered beneath
/// an edge-only showcase gradient (protecting the top status bar / AppBar and
/// bottom navigation dock while leaving the middle 14%–82% showcase zone
/// vibrant and un-muted) plus an optional subtle atmospheric vignette driven
/// dynamically by [ArmSphereThemeTokens.of].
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

  /// Optional subtle mid-viewport dimming veil (capped at 0.30) for dense
  /// scrolling lists such as Settings, Notifications, Training Log, or Auth.
  final double? backdropDimming;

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
    this.topScrimOpacity = 0.72,
    this.midScrimOpacity = 0.06,
    this.bottomScrimOpacity = 0.68,
    this.backdropDimming,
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
    final double effectiveTop = topScrimOpacity.clamp(0.0, 0.85);
    final double effectiveMid =
        (backdropDimming ?? midScrimOpacity).clamp(0.0, 0.30);
    final double effectiveBottom = bottomScrimOpacity.clamp(0.0, 0.85);

    Widget content = body;
    final bool needsAppBarTopOffset = !extendBodyBehindAppBar && appBar != null;
    if (needsAppBarTopOffset) {
      final double topInset =
          MediaQuery.paddingOf(context).top + appBar!.preferredSize.height;
      content = Padding(
        padding: EdgeInsets.only(top: topInset),
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: content,
        ),
      );
      if (safeAreaBottom) {
        content = SafeArea(
          top: false,
          bottom: true,
          child: content,
        );
      }
    } else if (safeAreaTop || safeAreaBottom) {
      content = SafeArea(
        top: safeAreaTop,
        bottom: safeAreaBottom,
        child: content,
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: tokens.canvas,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: tokens.canvas,
        extendBodyBehindAppBar: true,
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

            // 3. Edge-Only Showcase Scrim: protects status bar & bottom dock
            //    while keeping the 14%–82% artwork showcase zone vivid & clear.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  key: const ValueKey<String>('mythic_backdrop_scrim'),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.0, 0.14, 0.50, 0.82, 1.0],
                      colors: [
                        tokens.scrimBase.withValues(alpha: effectiveTop),
                        tokens.scrimBase.withValues(alpha: effectiveMid),
                        tokens.scrimBase.withValues(alpha: effectiveMid),
                        tokens.scrimBase.withValues(alpha: effectiveMid),
                        tokens.scrimBase.withValues(alpha: effectiveBottom),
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
      ),
    );
  }
}

/// Harmonized Dual-Theme Sub-Screen AppBar (MYTH-01 + MYTH-02B + MYTH-VISUAL-RESCUE).
///
/// Uses a smooth transparent-edge top dark fade with zero flat opaque seam behind
/// the Android status bar and zero live [BackdropFilter].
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
              shadows: const [
                Shadow(
                  color: Color(0x88000000),
                  offset: Offset(0, 1),
                  blurRadius: 4,
                ),
              ],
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
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      centerTitle: centerTitle,
      automaticallyImplyLeading: automaticallyImplyLeading,
      toolbarHeight: toolbarHeight,
      leading: leading,
      actions: actions,
      bottom: bottom,
      title: _buildTitle(tokens),
      flexibleSpace: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.72, 1.0],
            colors: [
              tokens.scrimBase.withValues(alpha: 0.78),
              tokens.scrimBase.withValues(alpha: 0.44),
              tokens.scrimBase.withValues(alpha: 0.0),
            ],
          ),
          border: Border(
            bottom: BorderSide(
              color: tokens.cardBorder.withValues(alpha: 0.45),
              width: 0.75,
            ),
          ),
        ),
      ),
    );
  }
}
