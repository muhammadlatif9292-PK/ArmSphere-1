import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/armsphere_image.dart';

/// WO-06: Titanium Launch SplashScreen (`/`)
///
/// Unified pure Obsidian (`#0A0C10`) canvas matching Android native launch window,
/// crowned by the ArmSphere emblem with a single `<=750ms` diagonal gold sheen
/// (`ShaderMask`) that respects `MediaQuery.disableAnimationsOf(context)`.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _sheenAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOut),
    );

    _scaleAnimation = Tween<double>(begin: 0.94, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
      ),
    );

    _sheenAnimation = Tween<double>(begin: -1.4, end: 1.8).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.18, 1.0, curve: Curves.easeInOutCubic),
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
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
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);

    final Widget crest = Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF14171D),
        border: Border.all(
          color: AppTheme.goldPrimary.withValues(alpha: 0.65),
          width: 1.8,
        ),
        boxShadow: const [
          BoxShadow(
            color: AppTheme.goldGlow,
            blurRadius: 28,
            spreadRadius: 2,
          ),
        ],
      ),
      child: ClipOval(
        child: ArmSphereImage(
          assetPath: ArmSphereAssets.iconGold,
          width: 96,
          height: 96,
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
              animation: _sheenAnimation,
              builder: (_, child) {
                final s = _sheenAnimation.value;
                return ShaderMask(
                  blendMode: BlendMode.srcATop,
                  shaderCallback: (Rect bounds) {
                    return LinearGradient(
                      begin: Alignment(s - 0.55, -0.8),
                      end: Alignment(s + 0.55, 0.8),
                      colors: const [
                        Color(0x00FDE68A),
                        Color(0x55FDE68A),
                        Color(0x00FDE68A),
                      ],
                      stops: const [0.0, 0.5, 1.0],
                    ).createShader(bounds);
                  },
                  child: child,
                );
              },
              child: crest,
            ),
          const SizedBox(height: 26),
          const Text(
            'ArmSphere',
            style: TextStyle(
              fontFamily: 'Space Grotesk',
              fontWeight: FontWeight.w800,
              fontSize: 34,
              letterSpacing: -1.1,
              color: AppTheme.goldPrimary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'THE COMPETITIVE ARMWRESTLING ECOSYSTEM',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Space Grotesk',
              fontSize: 10.5,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w700,
              color: AppTheme.textMuted,
            ),
          ),
          const SizedBox(height: 44),
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.0,
              valueColor: AlwaysStoppedAnimation<Color>(AppTheme.goldPrimary),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: const Color(0xFF0A0C10),
      body: GestureDetector(
        onTap: _onSkip,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            color: Color(0xFF0A0C10),
            gradient: RadialGradient(
              center: Alignment(0.0, -0.18),
              radius: 1.15,
              colors: [
                Color(0x1AD4AF37),
                Color(0xFF0A0C10),
              ],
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
