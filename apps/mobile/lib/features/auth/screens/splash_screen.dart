import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/widgets/armsphere_image.dart';

/// MYTH-02: Molten Forged Launch SplashScreen (`/`)
///
/// Unified obsidian (`#090A0E`) canvas matching Android native launch styles,
/// with one subtle warm amber/ember aura and one diagonal champagne-gold glint
/// (`#F2CE7E -> #D4AF5A -> #9E7424`) sweeping across the real ArmSphere crest
/// in 700ms (`<= 750ms`).
///
/// Runs purely alongside session initialization with zero artificial delay;
/// warm resumes bypass `/` automatically via GoRouter state preservation.
/// Honors [ReducedMotion.isReduced].
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const Duration revealDuration = Duration(milliseconds: 700);

  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _glintAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: revealDuration,
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
    );

    _scaleAnimation = Tween<double>(begin: 0.96, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
      ),
    );

    _glintAnimation = Tween<double>(begin: -1.35, end: 1.65).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.14, 1.0, curve: Curves.easeInOutCubic),
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ReducedMotion.isReduced(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onSkip() {
    if (!_controller.isCompleted) {
      HapticFeedback.selectionClick();
      _controller.value = 1.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final bool disableAnimations = ReducedMotion.isReduced(context);

    final Widget crest = Container(
      key: const ValueKey<String>('mythic_splash_crest'),
      width: 104,
      height: 104,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: tokens.canvas,
        boxShadow: [
          BoxShadow(
            color: tokens.warmEmberAccent.withValues(alpha: 0.40),
            blurRadius: 36,
            spreadRadius: 6,
          ),
          BoxShadow(
            color: tokens.primaryAccent.withValues(alpha: 0.16),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      child: ClipOval(
        child: ArmSphereImage(
          assetPath: ArmSphereAssets.iconGold,
          width: 104,
          height: 104,
          fit: BoxFit.cover,
          semanticLabel: 'ArmSphere Official Federation Emblem',
          fallbackIcon: Icons.sports_kabaddi,
        ),
      ),
    );

    final Widget brandContent = Semantics(
      label: 'ArmSphere Mobile. Verifying session.',
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (disableAnimations)
            crest
          else
            AnimatedBuilder(
              animation: _glintAnimation,
              builder: (_, child) {
                final g = _glintAnimation.value;
                return ShaderMask(
                  blendMode: BlendMode.srcATop,
                  shaderCallback: (Rect bounds) {
                    return LinearGradient(
                      begin: Alignment(g - 0.50, -0.85),
                      end: Alignment(g + 0.50, 0.85),
                      colors: [
                        tokens.primaryAccentLight.withValues(alpha: 0.0),
                        tokens.primaryAccentLight.withValues(alpha: 0.40),
                        tokens.primaryAccent.withValues(alpha: 0.23),
                        tokens.primaryAccentDeep.withValues(alpha: 0.0),
                      ],
                      stops: const [0.0, 0.46, 0.62, 1.0],
                    ).createShader(bounds);
                  },
                  child: child,
                );
              },
              child: crest,
            ),
          const SizedBox(height: 18),
          ChalkTraceDivider(
            color: tokens.primaryAccentLight,
            maxWidth: 168,
            thickness: 1.1,
            delay: const Duration(milliseconds: 90),
            duration: const Duration(milliseconds: 300),
          ),
          const SizedBox(height: 12),
          Text(
            'ArmSphere',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontWeight: FontWeight.w800,
              fontSize: 34,
              letterSpacing: -1.0,
              color: tokens.primaryAccentLight,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'THE COMPETITIVE ARMWRESTLING ECOSYSTEM',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10.5,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w700,
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: 40),
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.0,
              valueColor: AlwaysStoppedAnimation<Color>(tokens.primaryAccent),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: GestureDetector(
        onTap: _onSkip,
        behavior: HitTestBehavior.opaque,
        child: Container(
          key: const ValueKey<String>('mythic_splash_canvas'),
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            color: tokens.canvas,
            gradient: RadialGradient(
              center: const Alignment(0.0, -0.14),
              radius: 0.95,
              colors: [
                tokens.warmEmberAccent.withValues(alpha: 0.30),
                tokens.warmEmberAccent.withValues(alpha: 0.08),
                tokens.canvas,
              ],
              stops: const [0.0, 0.42, 1.0],
            ),
          ),
          child: Center(
            child: disableAnimations
                ? brandContent
                : FadeTransition(
                    opacity: _fadeAnimation,
                    child: ScaleTransition(
                      scale: _scaleAnimation,
                      child: brandContent,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
