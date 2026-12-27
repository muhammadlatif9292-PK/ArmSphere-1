import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/asset_paths.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../auth/providers/auth_provider.dart';

/// Cinematic 4th-tab Coming Soon showcase for:
/// 1. **TABLE CLASH 3D** — upcoming online 3D 1v1 armwrestling arena.
/// 2. **Exercises & Techniques** — guided breakdowns and mechanics vault.
///
/// Strictly honest: zero fabricated dates, player counts, countdowns, or fake
/// previews. Reuses ArmSphere's `core/motion` tokens and honors `ReducedMotion`
/// and test bindings cleanly.
class TechniquesComingSoonScreen extends ConsumerStatefulWidget {
  const TechniquesComingSoonScreen({super.key});

  @override
  ConsumerState<TechniquesComingSoonScreen> createState() =>
      _TechniquesComingSoonScreenState();
}

class _TechniquesComingSoonScreenState
    extends ConsumerState<TechniquesComingSoonScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entranceCtrl;
  late final AnimationController _glowCtrl;

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    final reduced = ReducedMotion.isReduced(context);
    final tickerEnabled = TickerMode.of(context);
    if (isTest || reduced) {
      _entranceCtrl.value = 1.0;
      if (_glowCtrl.isAnimating) _glowCtrl.stop();
      _glowCtrl.value = 0.5;
    } else {
      if (_entranceCtrl.status == AnimationStatus.dismissed) {
        _entranceCtrl.forward();
      }
      if (tickerEnabled && !_glowCtrl.isAnimating) {
        _glowCtrl.repeat(reverse: true);
      } else if (!tickerEnabled && _glowCtrl.isAnimating) {
        _glowCtrl.stop();
      }
    }
  }

  @override
  void dispose() {
    _entranceCtrl.dispose();
    _glowCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final authState = ref.watch(authProvider);
    final profileAsync = ref.watch(athleteProfileProvider);
    final myProfileId = profileAsync.valueOrNull?['id']?.toString() ??
        authState.userProfile?['id']?.toString();
    final reduced = ReducedMotion.isReduced(context);
    final double scrollBottomPadding =
        MainShellScope.dockedScrollBottomPadding(context);

    final titleOpacity = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.10, 0.72, curve: Curves.easeOutCubic),
    );
    final subOpacity = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.32, 0.96, curve: Curves.easeOutCubic),
    );

    return Scaffold(
      key: const ValueKey('techniques_coming_soon_screen'),
      backgroundColor: const Color(0xFF070606),
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed hero artwork locked forearms over dark obsidian arena
          Positioned.fill(
            child: Image.asset(
              ArmSphereAssets.heroTableClash3d,
              fit: BoxFit.cover,
              alignment: const Alignment(0.0, -0.15),
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => const ColoredBox(
                color: Color(0xFF090707),
              ),
            ),
          ),
          // Breathing subtle warm ember / crimson rim glow behind the locked table
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _glowCtrl,
              builder: (_, __) {
                final alpha = reduced ? 0.14 : (0.09 + 0.11 * _glowCtrl.value);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.0, 0.12),
                      radius: 0.78,
                      colors: [
                        tokens.primaryAccent.withValues(alpha: alpha),
                        tokens.combatCrimson.withValues(alpha: alpha * 0.45),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.48, 1.0],
                    ),
                  ),
                );
              },
            ),
          ),
          // Cinematic dark vignette top & bottom for ultra-crisp typography
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xD9060506),
                    Color(0x45060506),
                    Color(0x9E060506),
                    Color(0xF5060506),
                  ],
                  stops: [0.0, 0.34, 0.62, 1.0],
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: TabForegroundTransition(
              tabIndex: 3,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  22,
                  20,
                  MainShellScope.dockTopBoundary(context) + scrollBottomPadding,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: MediaQuery.sizeOf(context).height * 0.74,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Top Header: Coming Soon sheen badge + TABLE CLASH 3D title
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _ComingSoonSheenPill(
                            label: 'COMING SOON',
                            accent: tokens.primaryAccentLight,
                            glowController: _glowCtrl,
                            reduced: reduced,
                          ),
                          const SizedBox(height: 18),
                          FadeTransition(
                            opacity: titleOpacity,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, 0.14),
                                end: Offset.zero,
                              ).animate(titleOpacity),
                              child: Column(
                                children: [
                                  Text(
                                    'TABLE CLASH 3D',
                                    key: const ValueKey(
                                      'table_clash_3d_headline',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 32,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 2.0,
                                      height: 1.05,
                                      color: tokens.primaryAccentLight,
                                      shadows: [
                                        Shadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.85),
                                          blurRadius: 18,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Online 3D 1v1 armwrestling duels on the regulation table.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontBody,
                                      fontSize: 13.5,
                                      height: 1.38,
                                      color:
                                          Colors.white.withValues(alpha: 0.84),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),

                      SizedBox(
                        height:
                            (MediaQuery.sizeOf(context).height * 0.24).clamp(
                          110.0,
                          240.0,
                        ),
                      ),

                      // Bottom Cinematic Section: Exercises & Techniques + Training Log CTA
                      FadeTransition(
                        opacity: subOpacity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xCC110D0A),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: tokens.primaryAccent
                                      .withValues(alpha: 0.34),
                                  width: 1.0,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 16,
                                        color: tokens.primaryAccentLight,
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          'Exercises & Techniques',
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 17,
                                            fontWeight: FontWeight.w900,
                                            color: Colors.white,
                                            letterSpacing: 0.2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Guided armwrestling mechanics, table setup drills, and online 1v1 arena play are in development. Keep logging your working lifts and PRs while we forge the next release.',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontBody,
                                      fontSize: 12.5,
                                      height: 1.44,
                                      color:
                                          Colors.white.withValues(alpha: 0.78),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  CrystalActionButton(
                                    key: const ValueKey(
                                      'techniques_open_training_log_btn',
                                    ),
                                    label: 'OPEN TRAINING LOG & PRS',
                                    icon: Icons.fitness_center_rounded,
                                    accentColor: tokens.primaryAccent,
                                    expand: true,
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      if (myProfileId != null &&
                                          myProfileId.isNotEmpty) {
                                        context.push(
                                          '/athlete/$myProfileId/training-log',
                                        );
                                      } else {
                                        context.push('/athlete/profile');
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ComingSoonSheenPill extends StatelessWidget {
  final String label;
  final Color accent;
  final AnimationController glowController;
  final bool reduced;

  const _ComingSoonSheenPill({
    required this.label,
    required this.accent,
    required this.glowController,
    required this.reduced,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: glowController,
      builder: (_, __) {
        final sheenPos = reduced ? 0.5 : (glowController.value * 2.0 - 0.5);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xCC120D0A),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: accent.withValues(alpha: 0.62),
              width: 1.0,
            ),
            gradient: reduced
                ? null
                : LinearGradient(
                    begin: Alignment(sheenPos - 0.45, -1.0),
                    end: Alignment(sheenPos + 0.45, 1.0),
                    colors: [
                      const Color(0xCC120D0A),
                      accent.withValues(alpha: 0.22),
                      const Color(0xCC120D0A),
                    ],
                  ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.sports_esports_rounded, size: 13, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                  color: accent,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
