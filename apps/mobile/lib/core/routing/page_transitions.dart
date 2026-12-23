import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// App-wide custom page transitions builder for push/pop navigation.
///
/// Engineered for ZERO Background Flash & Zero Double-Exposure Overlap:
/// - **Outgoing route** (`secondaryAnimation`): stays **100% opaque** (never fades
///   transparent to reveal unrelated backdrop images underneath). Instead, it
///   recedes cleanly (`-6%` x-offset, `0.968x` scale) beneath a smooth dark scrim
///   (`0.0 -> 0.44`).
/// - **Incoming route** (`primaryAnimation`): **100% opaque from frame 0** inside
///   a solid theme-canvas substrate, gliding in smoothly with a crisp left-edge
///   metallic hairline and soft elevation shadow so every push/pop feels like a
///   weighted physical plate sliding into place.
/// - Honors [ReducedMotion.isReduced] by skipping slide/scale motion cleanly.
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return AppCustomPageTransition(
      primaryAnimation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

class AppCustomPageTransition extends StatelessWidget {
  final Animation<double> primaryAnimation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  const AppCustomPageTransition({
    super.key,
    required this.primaryAnimation,
    required this.secondaryAnimation,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final canvasColor = tokens.canvas;
    if (ReducedMotion.isReduced(context)) {
      return ColoredBox(
        color: canvasColor,
        child: child,
      );
    }

    final CurvedAnimation primaryCurve = CurvedAnimation(
      parent: primaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final CurvedAnimation secondaryCurve = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final Animation<Offset> primarySlide = Tween<Offset>(
      begin: const Offset(0.22, 0.0),
      end: Offset.zero,
    ).animate(primaryCurve);

    final Animation<double> primaryScale = Tween<double>(
      begin: 0.985,
      end: 1.0,
    ).animate(primaryCurve);

    final Animation<Offset> secondarySlide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.075, 0.0),
    ).animate(secondaryCurve);

    final Animation<double> secondaryScale = Tween<double>(
      begin: 1.0,
      end: 0.968,
    ).animate(secondaryCurve);

    final Color edgeAccent = tokens.primaryAccent.withValues(alpha: 0.38);

    // Keep BOTH routes 100% opaque — dim outgoing with a scrim overlay instead
    // of fading its alpha to 0.0 (which previously punched a transparent hole
    // through the route stack and flashed unrelated background art).
    return SlideTransition(
      position: secondarySlide,
      child: ScaleTransition(
        scale: secondaryScale,
        child: AnimatedBuilder(
          animation: secondaryCurve,
          builder: (context, inner) {
            final dim = (secondaryCurve.value * 0.44).clamp(0.0, 0.44);
            if (dim <= 0.002) return inner!;
            return Stack(
              fit: StackFit.passthrough,
              children: [
                inner!,
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: dim),
                    ),
                  ),
                ),
              ],
            );
          },
          child: SlideTransition(
            position: primarySlide,
            child: ScaleTransition(
              scale: primaryScale,
              child: AnimatedBuilder(
                animation: primaryCurve,
                builder: (context, inner) {
                  final active = primaryCurve.value > 0.005 &&
                      primaryCurve.value < 0.995;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: canvasColor,
                      boxShadow: active
                          ? const [
                              BoxShadow(
                                color: Color(0x66000000),
                                blurRadius: 24,
                                offset: Offset(-6, 0),
                              ),
                            ]
                          : null,
                    ),
                    child: Stack(
                      fit: StackFit.passthrough,
                      children: [
                        ColoredBox(
                          color: canvasColor,
                          child: inner,
                        ),
                        if (active)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            left: 0,
                            width: 1.2,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      edgeAccent.withValues(alpha: 0.0),
                                      edgeAccent,
                                      edgeAccent.withValues(alpha: 0.0),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fast obsidian crossfade page dedicated to the Splash route (`/`) so handoff
/// to Welcome/Home has zero slide jarring or artificial boot delay.
class SplashCrossfadePage extends CustomTransitionPage<void> {
  SplashCrossfadePage({
    required super.child,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  }) : super(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 180),
          reverseTransitionDuration: const Duration(milliseconds: 160),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final canvasColor = ArmSphereThemeTokens.of(context).canvas;
            if (ReducedMotion.isReduced(context)) {
              return ColoredBox(color: canvasColor, child: child);
            }
            return FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: ColoredBox(color: canvasColor, child: child),
            );
          },
        );
}

/// App-wide custom GoRouter transition page (standard directional push).
///
/// Configures transitionDuration to 260ms (forward push) and
/// reverseTransitionDuration to 220ms (reverse pop) with [AppCustomPageTransition].
class AppTransitionPage extends CustomTransitionPage<void> {
  AppTransitionPage({
    required super.child,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  }) : super(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 260),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return AppCustomPageTransition(
              primaryAnimation: animation,
              secondaryAnimation: secondaryAnimation,
              child: child,
            );
          },
        );
}

/// Opaque bottom-up modal rise transition for focused task flows (search,
/// notifications, create post, create team, messages, settings).
///
/// Keeps both outgoing and incoming routes 100% opaque to guarantee zero
/// background flash while delivering a tactile weighted rise + top metallic rim.
class ArenaModalRisePage extends CustomTransitionPage<void> {
  ArenaModalRisePage({
    required super.child,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  }) : super(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 280),
          reverseTransitionDuration: const Duration(milliseconds: 230),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final tokens = ArmSphereThemeTokens.of(context);
            final canvasColor = tokens.canvas;
            if (ReducedMotion.isReduced(context)) {
              return ColoredBox(color: canvasColor, child: child);
            }

            final primary = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final secondary = CurvedAnimation(
              parent: secondaryAnimation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );

            final slide = Tween<Offset>(
              begin: const Offset(0.0, 0.14),
              end: Offset.zero,
            ).animate(primary);
            final scale = Tween<double>(begin: 0.985, end: 1.0).animate(primary);
            final backScale =
                Tween<double>(begin: 1.0, end: 0.962).animate(secondary);

            return ScaleTransition(
              scale: backScale,
              child: AnimatedBuilder(
                animation: secondary,
                builder: (context, inner) {
                  final dim = (secondary.value * 0.42).clamp(0.0, 0.42);
                  if (dim <= 0.002) return inner!;
                  return Stack(
                    fit: StackFit.passthrough,
                    children: [
                      inner!,
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: dim),
                          ),
                        ),
                      ),
                    ],
                  );
                },
                child: SlideTransition(
                  position: slide,
                  child: ScaleTransition(
                    scale: scale,
                    child: AnimatedBuilder(
                      animation: primary,
                      builder: (context, inner) {
                        final active =
                            primary.value > 0.005 && primary.value < 0.995;
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            color: canvasColor,
                            boxShadow: active
                                ? const [
                                    BoxShadow(
                                      color: Color(0x70000000),
                                      blurRadius: 28,
                                      offset: Offset(0, -8),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Stack(
                            fit: StackFit.passthrough,
                            children: [
                              ColoredBox(color: canvasColor, child: inner),
                              if (active)
                                Positioned(
                                  top: 0,
                                  left: 24,
                                  right: 24,
                                  height: 1.2,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [
                                            tokens.primaryAccent
                                                .withValues(alpha: 0.0),
                                            tokens.primaryAccent
                                                .withValues(alpha: 0.55),
                                            tokens.primaryAccent
                                                .withValues(alpha: 0.0),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
        );
}

/// Opaque depth-focus zoom transition for showcase destinations (Head-to-Head
/// Tale of the Tape, Match Dossier, Public Athlete Profile, Event Detail,
/// Brackets, Awards, Rankings, Championships).
///
/// Outgoing route stays 100% opaque while receding with a dark scrim; incoming
/// showcase settles firmly from `0.935x` with a subtle `16px` vertical lift.
class ShowcaseZoomPage extends CustomTransitionPage<void> {
  ShowcaseZoomPage({
    required super.child,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  }) : super(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 280),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final tokens = ArmSphereThemeTokens.of(context);
            final canvasColor = tokens.canvas;
            if (ReducedMotion.isReduced(context)) {
              return ColoredBox(color: canvasColor, child: child);
            }

            final primary = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final secondary = CurvedAnimation(
              parent: secondaryAnimation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );

            final incomingScale =
                Tween<double>(begin: 0.938, end: 1.0).animate(primary);
            final incomingSlide = Tween<Offset>(
              begin: const Offset(0.0, 0.032),
              end: Offset.zero,
            ).animate(primary);
            final backScale =
                Tween<double>(begin: 1.0, end: 0.955).animate(secondary);

            return ScaleTransition(
              scale: backScale,
              child: AnimatedBuilder(
                animation: secondary,
                builder: (context, inner) {
                  final dim = (secondary.value * 0.48).clamp(0.0, 0.48);
                  if (dim <= 0.002) return inner!;
                  return Stack(
                    fit: StackFit.passthrough,
                    children: [
                      inner!,
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: dim),
                          ),
                        ),
                      ),
                    ],
                  );
                },
                child: SlideTransition(
                  position: incomingSlide,
                  child: ScaleTransition(
                    scale: incomingScale,
                    child: ColoredBox(
                      color: canvasColor,
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
        );
}
