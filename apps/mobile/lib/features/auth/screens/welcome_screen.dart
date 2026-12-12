import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';

/// Canary 1: Welcome & Onboarding Screen (`/welcome` & `/onboarding`)
///
/// Implements Canary 1 & Stage 6 Convergence Specification:
/// - Substrate: L0 Canvas (`#070A11`) pure pitch-black obsidian.
/// - Hero Layer: Sole visual artwork `m1_hero_welcome_grip.webp` (`ArmSphereAssets.welcomeGripHero`)
///   fading smoothly at its bottom edge into `#070A11` obsidian with zero second background bleed.
/// - Role Selection Cards: 4 horizontal cards (Athlete, Referee, Organizer, Spectator) with ForgedCrystalRow edge accents.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _ingressController;
  late final Animation<double> _heroFadeAnimation;
  late final Animation<double> _contentSlideAnimation;

  String _selectedRole = 'athlete';

  static const _roles = <_RoleCardData>[
    _RoleCardData(
      id: 'athlete',
      title: 'ATHLETE',
      subtitle: 'Compete in sanctioned brackets & national rankings',
      icon: Icons.sports_kabaddi,
    ),
    _RoleCardData(
      id: 'referee',
      title: 'REFEREE',
      subtitle: 'Table-side certified match officiating & judging',
      icon: Icons.gavel_outlined,
    ),
  ];

  bool _didStartIngress = false;

  @override
  void initState() {
    super.initState();
    _ingressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );

    _heroFadeAnimation = CurvedAnimation(
      parent: _ingressController,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
    );

    _contentSlideAnimation = CurvedAnimation(
      parent: _ingressController,
      curve: const Interval(0.35, 1.0, curve: Curves.easeOutCubic),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didStartIngress) return;
    _didStartIngress = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _ingressController.value = 1.0;
    } else {
      _ingressController.forward();
    }
  }

  @override
  void dispose() {
    _ingressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. 100% Pure Solid Pitch-Black Obsidian Canvas (#070A11) — zero second 9:16 stage bleed
          const Positioned.fill(
            child: ColoredBox(color: AppTheme.voidBackground),
          ),

          // 2. Sole Visual Artwork: M1-HERO-WELCOME-GRIP fading smoothly into #0A0C10 obsidian
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 290,
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ArmSphereImage(
                    assetPath: ArmSphereAssets.welcomeGripHero,
                    fit: BoxFit.cover,
                    alignment: Alignment(0.0, -0.20),
                    width: double.infinity,
                    height: 290,
                    fallbackAsset: ArmSphereAssets.welcomeGripHero,
                    excludeFromSemantics: true,
                  ),
                  // Smooth bottom edge fade into solid obsidian
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x00070A11),
                          Color(0x00070A11),
                          Color(0xCC070A11),
                          Color(0xFF070A11),
                        ],
                        stops: [0.0, 0.50, 0.80, 1.0],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight - 44).clamp(0.0, double.infinity),
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Compact Hero Showcase Spacer so Role Selection + Organization Portal fit cleanly above bottom safe area
                            const SizedBox(height: 158),
                            FadeTransition(
                              opacity: _heroFadeAnimation,
                              child: const Text(
                                'ARMSPHERE',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  fontWeight: FontWeight.w900,
                                  fontSize: 32,
                                  letterSpacing: 1.5,
                                  color: AppTheme.goldPrimary,
                                ),
                              ),
                            ),

                            const SizedBox(height: 18),

                            // ── Content Slide Ingress (300–550ms) ──────────────────
                            AnimatedBuilder(
                              animation: _contentSlideAnimation,
                              builder: (context, child) {
                                final dy = (1.0 - _contentSlideAnimation.value) * 24.0;
                                return Transform.translate(
                                  offset: Offset(0, dy),
                                  child: Opacity(
                                    opacity: _contentSlideAnimation.value,
                                    child: child,
                                  ),
                                );
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // ── Choose Your Federation Role Header ────────────
                                  Row(
                                    children: [
                                      Container(
                                        width: 3.5,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: AppTheme.goldPrimary,
                                          borderRadius: BorderRadius.circular(2),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const Text(
                                        'SELECT YOUR ROLE IN THE ARENA',
                                        style: TextStyle(
                                          fontFamily: 'Space Grotesk',
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.8,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),

                                  // ── 4 Role Selection Cards (TactileTap Cat A) ─────
                                  ..._roles.asMap().entries.map((entry) {
                                    final int index = entry.key;
                                    final role = entry.value;
                                    final isSelected = _selectedRole == role.id;
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: _RoleSelectCard(
                                        rowIndex: index,
                                        data: role,
                                        isSelected: isSelected,
                                        onTap: () {
                                          HapticFeedback.lightImpact();
                                          setState(() {
                                            _selectedRole = role.id;
                                          });
                                        },
                                      ),
                                    );
                                  }),

                                  const SizedBox(height: 18),

                                  // ── Primary Action: Fixed 52dp "ENTER ARENA" ───────
                                  _TactileEnterArenaButton(
                                    onTap: () {
                                      HapticFeedback.mediumImpact();
                                      context.go('/register', extra: {'role': _selectedRole});
                                    },
                                  ),

                                  const SizedBox(height: 10),

                                  // ── Secondary Action: Existing Account ────────────
                                  OutlinedButton(
                                    onPressed: () {
                                      HapticFeedback.lightImpact();
                                      context.go('/login');
                                    },
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: Colors.transparent,
                                      foregroundColor: AppTheme.textPrimary,
                                      side: const BorderSide(color: Color(0x38FFFFFF), width: 1.2),
                                      minimumSize: const Size(double.infinity, 48),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                                      ),
                                      textStyle: const TextStyle(
                                        fontFamily: 'Space Grotesk',
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.3,
                                      ),
                                    ),
                                    child: const Text('I ALREADY HAVE AN ACCOUNT'),
                                  ),

                                  const SizedBox(height: 12),
                                  TactilePressWrapper(
                                    onTap: () {
                                      HapticFeedback.mediumImpact();
                                      context.push('/organization/portal');
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                      decoration: BoxDecoration(
                                        color: const Color(0x4704060B),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: AppTheme.goldOutline,
                                          width: 1.2,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 3.5,
                                            height: 38,
                                            decoration: BoxDecoration(
                                              color: AppTheme.goldPrimary,
                                              borderRadius: BorderRadius.circular(2),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Container(
                                            padding: const EdgeInsets.all(9),
                                            decoration: BoxDecoration(
                                              color: AppTheme.goldPrimary.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(10),
                                              border: Border.all(color: AppTheme.goldPrimary.withValues(alpha: 0.4)),
                                            ),
                                            child: const Icon(
                                              Icons.shield_outlined,
                                              color: AppTheme.goldPrimary,
                                              size: 22,
                                            ),
                                          ),
                                          const SizedBox(width: 14),
                                          const Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'ORGANIZATION & FEDERATION PORTAL',
                                                  style: TextStyle(
                                                    fontFamily: 'Space Grotesk',
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 12.5,
                                                    letterSpacing: 0.8,
                                                    color: AppTheme.goldPrimary,
                                                  ),
                                                ),
                                                SizedBox(height: 2),
                                                Text(
                                                  'Sanctioning Bodies, Promoters & Floor Staff',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: AppTheme.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const Icon(
                                            Icons.chevron_right_rounded,
                                            color: AppTheme.goldPrimary,
                                            size: 20,
                                          ),
                                        ],
                                      ),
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Tactical Role Selection Card (Canary 1 Cat A TactileTap)
class _RoleSelectCard extends StatelessWidget {
  final int rowIndex;
  final _RoleCardData data;
  final bool isSelected;
  final VoidCallback onTap;

  const _RoleSelectCard({
    required this.rowIndex,
    required this.data,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TactilePressWrapper(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: const Color(0x4704060B),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? AppTheme.goldOutline : const Color(0x38FFFFFF),
            width: isSelected ? 1.2 : 1.0,
          ),
          boxShadow: const [],
        ),
        child: CrystalSlashWrapper(
          variant: CrystalSlashVariant.sequentialRow(
            rowIndex,
            1.0,
            isSelected ? AppTheme.goldPrimary : AppTheme.crimson,
          ),
          borderRadius: BorderRadius.circular(17),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected ? const Color(0x73D4AF37) : const Color(0x38FFFFFF),
                      width: 1.0,
                    ),
                  ),
                  child: Icon(
                    data.icon,
                    size: 20,
                    color: isSelected ? AppTheme.goldPrimary : AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    data.title,
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                      letterSpacing: 0.5,
                      color: isSelected ? AppTheme.goldPrimary : AppTheme.textPrimary,
                      shadows: const [
                        Shadow(color: Color(0xE6000000), blurRadius: 6, offset: Offset(0, 1)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.transparent,
                    border: Border.all(
                      color: isSelected ? AppTheme.goldPrimary : const Color(0x38FFFFFF),
                      width: 1.5,
                    ),
                  ),
                  child: isSelected
                      ? const Icon(Icons.check, size: 13, color: AppTheme.goldPrimary)
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Fixed 52dp "ENTER ARENA" CTA Button with Tactile 120ms Depression
class _TactileEnterArenaButton extends StatefulWidget {
  final VoidCallback onTap;

  const _TactileEnterArenaButton({required this.onTap});

  @override
  State<_TactileEnterArenaButton> createState() => _TactileEnterArenaButtonState();
}

class _TactileEnterArenaButtonState extends State<_TactileEnterArenaButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressController;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _pressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.97).animate(
      CurvedAnimation(parent: _pressController, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _pressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _pressController.forward(),
      onTapUp: (_) {
        _pressController.reverse();
        widget.onTap();
      },
      onTapCancel: () => _pressController.reverse(),
      child: AnimatedBuilder(
        animation: _scaleAnimation,
        builder: (context, child) {
          return Transform.scale(
            scale: _scaleAnimation.value,
            child: child,
          );
        },
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            color: AppTheme.goldActionFill,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: AppTheme.goldOutline,
              width: 1.2,
            ),
            boxShadow: const [],
          ),
          alignment: Alignment.center,
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'ENTER ARENA',
                style: TextStyle(
                  fontFamily: 'Space Grotesk',
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.goldPrimary,
                  letterSpacing: 0.8,
                ),
              ),
              SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: AppTheme.goldPrimary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCardData {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;

  const _RoleCardData({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}
