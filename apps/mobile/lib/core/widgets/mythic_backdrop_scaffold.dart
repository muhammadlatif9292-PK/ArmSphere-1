import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants/armsphere_asset_resolver.dart';
import '../theme/app_theme.dart';
import 'mythic_asset_image.dart';

/// Compositional visual role for background artwork in [MythicBackdropScaffold].
///
/// Controls how strongly background photography is attenuated across the
/// viewport so dramatic championship visuals elevate mood without competing
/// with dense foreground UI:
/// - [ambient]: Balanced cinematic backdrop for browsing tabs (Discover, Events,
///   Arena, Community) — vivid lighting at edges/top/bottom with a calm center
///   reading zone.
/// - [hero]: Clear upper showcase window so focal artwork (Championship Belt,
///   Passport Sanctum Halo) shines at the top of the screen, then smoothly
///   transitions into a calm deep surface for dense content below.
/// - [section]: Restrained atmospheric header glow fading rapidly into a high-
///   clarity reading canvas for dense forms, directories, and settings.
enum MythicBackdropMode {
  ambient,
  hero,
  section,
}

/// Dual-Theme Full-Screen Backdrop Scaffold (MYTH-01 + MYTH-02B + Cinematic Clarity).
///
/// Resolves optional domain artwork through [ArmSphereVisualSlot] (via
/// [ArmSphereAssetResolver]) or an explicit [backgroundAsset], rendered beneath
/// a mode-aware compositional readability veil driven dynamically by
/// [ArmSphereThemeTokens.of].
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
  final MythicBackdropMode backdropMode;
  final double topScrimOpacity;
  final double midScrimOpacity;
  final double bottomScrimOpacity;

  /// Optional explicit mid-viewport dimming override (0.0 to 0.78) for dense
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
    this.backdropMode = MythicBackdropMode.ambient,
    this.topScrimOpacity = 0.74,
    this.midScrimOpacity = 0.42,
    this.bottomScrimOpacity = 0.86,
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

  LinearGradient _buildCompositionalScrim(ArmSphereThemeTokens tokens) {
    if (tokens.isLight) {
      return switch (backdropMode) {
        MythicBackdropMode.hero => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.22, 0.46, 0.72, 1.0],
            colors: [
              tokens.scrimBase.withValues(alpha: 0.72),
              tokens.scrimBase.withValues(alpha: 0.62),
              tokens.scrimBase.withValues(alpha: 0.90),
              tokens.scrimBase.withValues(alpha: 0.96),
              tokens.scrimBase.withValues(alpha: 0.98),
            ],
          ),
        MythicBackdropMode.section => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.25, 1.0],
            colors: [
              tokens.scrimBase.withValues(alpha: 0.88),
              tokens.scrimBase.withValues(alpha: 0.95),
              tokens.scrimBase.withValues(alpha: 0.98),
            ],
          ),
        MythicBackdropMode.ambient => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.20, 0.55, 0.85, 1.0],
            colors: [
              tokens.scrimBase.withValues(alpha: 0.86),
              tokens.scrimBase.withValues(alpha: 0.88),
              tokens.scrimBase.withValues(alpha: 0.92),
              tokens.scrimBase.withValues(alpha: 0.95),
              tokens.scrimBase.withValues(alpha: 0.97),
            ],
          ),
      };
    }

    final double effectiveTop = topScrimOpacity.clamp(0.0, 0.92);
    final double effectiveMid =
        (backdropDimming ?? midScrimOpacity).clamp(0.0, 0.78);
    final double effectiveBottom = bottomScrimOpacity.clamp(0.0, 0.95);

    final double heroMid = backdropDimming != null
        ? backdropDimming!.clamp(0.12, 0.72)
        : 0.22;

    return switch (backdropMode) {
      MythicBackdropMode.hero => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.14, 0.30, 0.50, 0.74, 1.0],
          colors: [
            tokens.scrimBase.withValues(alpha: 0.48),
            tokens.scrimBase.withValues(alpha: heroMid),
            tokens.scrimBase.withValues(alpha: (heroMid + 0.08).clamp(0.18, 0.72)),
            tokens.scrimBase
                .withValues(alpha: (heroMid + 0.36).clamp(0.52, 0.80)),
            tokens.scrimBase.withValues(alpha: 0.84),
            tokens.scrimBase.withValues(alpha: effectiveBottom.clamp(0.84, 0.94)),
          ],
        ),
      MythicBackdropMode.section => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.18, 0.44, 0.80, 1.0],
          colors: [
            tokens.scrimBase.withValues(alpha: effectiveTop.clamp(0.62, 0.86)),
            tokens.scrimBase
                .withValues(alpha: (effectiveMid + 0.18).clamp(0.56, 0.82)),
            tokens.scrimBase.withValues(alpha: 0.82),
            tokens.scrimBase.withValues(alpha: 0.88),
            tokens.scrimBase.withValues(alpha: effectiveBottom.clamp(0.86, 0.94)),
          ],
        ),
      MythicBackdropMode.ambient => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.16, 0.48, 0.78, 1.0],
          colors: [
            tokens.scrimBase.withValues(alpha: effectiveTop),
            tokens.scrimBase.withValues(alpha: effectiveMid),
            tokens.scrimBase
                .withValues(alpha: (effectiveMid + 0.08).clamp(0.0, 0.84)),
            tokens.scrimBase
                .withValues(alpha: (effectiveMid + 0.18).clamp(0.0, 0.88)),
            tokens.scrimBase.withValues(alpha: effectiveBottom),
          ],
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final bool isLight = tokens.isLight;

    Widget content = body;
    final bool needsAppBarTopOffset = !extendBodyBehindAppBar && appBar != null;
    if (needsAppBarTopOffset) {
      final double topInset =
          MediaQuery.paddingOf(context).top + appBar!.preferredSize.height;
      content = Padding(
        padding: EdgeInsets.only(top: topInset),
        child: ClipRect(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: content,
          ),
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

    final SystemUiOverlayStyle overlayStyle = isLight
        ? SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
            systemNavigationBarColor: tokens.canvas,
            systemNavigationBarIconBrightness: Brightness.dark,
          )
        : SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
            systemNavigationBarColor: tokens.canvas,
            systemNavigationBarIconBrightness: Brightness.light,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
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
            // 1. Theme-aware base canvas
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
                  enableEmberAccent: enableEmberVignette && !isLight,
                ),
              ),
            ),

            // 3. Mode-aware Compositional Scrim: preserves atmospheric edge/hero
            //    artwork while keeping dense reading zones calm & legible.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  key: const ValueKey<String>('mythic_backdrop_scrim'),
                  decoration: BoxDecoration(
                    gradient: _buildCompositionalScrim(tokens),
                  ),
                ),
              ),
            ),

            // 4. Subtle central readability pillow in dark ambient mode so outer
            //    arena fire glows dramatically while cards in the center column
            //    stay crisp and unobstructed (zero BackdropFilter).
            if (!isLight && backdropMode == MythicBackdropMode.ambient)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.0, 0.08),
                        radius: 0.92,
                        stops: const [0.0, 0.58, 1.0],
                        colors: [
                          tokens.scrimBase.withValues(alpha: 0.24),
                          tokens.scrimBase.withValues(alpha: 0.12),
                          tokens.scrimBase.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // 5. Optional restrained atmospheric vignette (ember in Forged Mythic, cool slate in Classic Arena)
            if (enableEmberVignette && !isLight)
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

            // 6. Foreground content
            content,
          ],
        ),
      ),
    );
  }
}

/// Harmonized Dual-Theme Sub-Screen AppBar (MYTH-01 + MYTH-02B + Cinematic Clarity).
///
/// Uses a smooth transparent-edge top fade with zero flat opaque seam behind
/// the status bar and zero live [BackdropFilter].
class MythicAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Object? title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool centerTitle;
  final bool automaticallyImplyLeading;
  final double? toolbarHeight;
  final double? leadingWidth;
  final bool showBottomBorder;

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
    this.leadingWidth,
    this.showBottomBorder = true,
  });

  double get _resolvedToolbarHeight {
    if (toolbarHeight != null) return toolbarHeight!;
    if (subtitle != null && subtitle!.trim().isNotEmpty) return 52.0;
    return 46.0;
  }

  @override
  Size get preferredSize => Size.fromHeight(
        _resolvedToolbarHeight + (bottom?.preferredSize.height ?? 0.0),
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
              fontSize: 17.5,
              color: tokens.textPure,
              letterSpacing: 0.2,
              shadows: tokens.adaptiveTextShadows,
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
            fontSize: 11,
            color: tokens.textSecondary,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final bool isLight = tokens.isLight;

    return AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: _resolvedToolbarHeight,
      iconTheme: IconThemeData(color: tokens.textPure, size: 22),
      actionsIconTheme: IconThemeData(color: tokens.textPure, size: 22),
      systemOverlayStyle: isLight
          ? SystemUiOverlayStyle.dark.copyWith(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: Brightness.dark,
              statusBarBrightness: Brightness.light,
            )
          : SystemUiOverlayStyle.light.copyWith(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: Brightness.light,
              statusBarBrightness: Brightness.dark,
            ),
      centerTitle: centerTitle,
      automaticallyImplyLeading: automaticallyImplyLeading,
      leadingWidth: leadingWidth,
      leading: leading,
      actions: actions,
      bottom: bottom,
      title: _buildTitle(tokens),
      flexibleSpace: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.65, 1.0],
            colors: showBottomBorder
                ? [
                    tokens.appBarSurface.withValues(alpha: isLight ? 0.98 : 0.96),
                    tokens.appBarSurface.withValues(alpha: isLight ? 0.95 : 0.92),
                    tokens.appBarSurface.withValues(alpha: isLight ? 0.90 : 0.86),
                  ]
                : [
                    tokens.scrimBase.withValues(alpha: isLight ? 0.94 : 0.80),
                    tokens.scrimBase.withValues(alpha: isLight ? 0.72 : 0.44),
                    tokens.scrimBase.withValues(alpha: 0.0),
                  ],
          ),
          border: showBottomBorder
              ? Border(
                  bottom: BorderSide(
                    color: tokens.cardBorder
                        .withValues(alpha: isLight ? 0.80 : 0.55),
                    width: 0.75,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}
