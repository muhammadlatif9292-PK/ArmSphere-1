import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/storage/device_account_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_asset_image.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../providers/auth_provider.dart';
import '../widgets/account_switcher_sheet.dart';

/// MYTH-02 / POLISH-02: Role Selection & Entry Screen (`/welcome`)
///
/// - Obsidian canvas (`#090A0E`) with `hero_role_grip_forged.webp` wired via
///   [MythicAssetImage] over the verified bundled grip hero and guaranteed
///   obsidian-ember gradient fallback (zero double-background bleed).
/// - Responsive vertical rhythm fits Athlete, Referee (with concise accurate
///   descriptions), Enter Arena, Existing Account / Saved Accounts, and
///   Organization Portal without clipping.
/// - Root double-back-to-exit guard (2-second window) prevents accidental exits.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  DateTime? _lastBackPressAt;
  bool _isQuickResuming = false;
  late final AnimationController _ingressController;
  late final Animation<double> _heroFadeAnimation;
  late final Animation<double> _contentSlideAnimation;

  String _selectedRole = 'athlete';

  static const _roles = <_RoleCardData>[
    _RoleCardData(
      id: 'athlete',
      title: 'ATHLETE',
      subtitle: 'Compete in sanctioned brackets & climb national rankings',
      icon: Icons.sports_kabaddi,
    ),
    _RoleCardData(
      id: 'referee',
      title: 'REFEREE',
      subtitle: 'Officiate table-side bouts as a federation-certified judge',
      icon: Icons.gavel_outlined,
    ),
  ];

  bool _didStartIngress = false;

  @override
  void initState() {
    super.initState();
    _ingressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );

    _heroFadeAnimation = CurvedAnimation(
      parent: _ingressController,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
    );

    _contentSlideAnimation = CurvedAnimation(
      parent: _ingressController,
      curve: const Interval(0.30, 1.0, curve: Curves.easeOutCubic),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didStartIngress) return;
    _didStartIngress = true;
    if (ReducedMotion.isReduced(context)) {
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

  void _handleRootBackPressed() {
    final now = DateTime.now();
    if (_lastBackPressAt != null &&
        now.difference(_lastBackPressAt!) <= const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPressAt = now;
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      CrystalSnackBar(
        content: const Text('Press back again to exit ArmSphere'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _quickContinueSavedAccount(SavedDeviceAccount account) async {
    if (_isQuickResuming) return;
    HapticFeedback.selectionClick();
    setState(() => _isQuickResuming = true);
    try {
      final result = await ref
          .read(authProvider.notifier)
          .switchToSavedAccount(account.userId);
      if (!mounted) return;
      if (result.isSwitched) {
        final nextStatus = ref.read(authProvider).status;
        context.go(
          nextStatus == AuthStatus.onboardingRequired
              ? '/onboarding'
              : '/home',
        );
      } else if (result.needsReauth) {
        final email = result.prefillEmail ?? account.email;
        context.push('/login?email=${Uri.encodeQueryComponent(email)}');
      } else {
        CrystalToast.error(
          context,
          result.message ?? 'Please sign in to continue.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isQuickResuming = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final savedAccounts = ref.watch(savedDeviceAccountsProvider);
    final bool reducedMotion = ReducedMotion.isReduced(context);
    final double viewportHeight = MediaQuery.sizeOf(context).height;
    final bool isCompactViewport = viewportHeight <= 820;
    final double heroHeight =
        (viewportHeight * (isCompactViewport ? 0.27 : 0.30)).clamp(185.0, 275.0);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleRootBackPressed();
        }
      },
      child: Scaffold(
      backgroundColor: tokens.canvas,
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Solid theme-aware base canvas
          Positioned.fill(
            child: ColoredBox(color: tokens.canvas),
          ),

          // 2. Dual-theme Role Selection Hero Header via ArmSphereVisualSlot.roleHeroGrip
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: heroHeight,
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    key: const ValueKey<String>(
                      'mythic_role_hero_gradient_fallback',
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          tokens.warmEmberAccent,
                          tokens.cardSurface,
                          tokens.canvas,
                        ],
                        stops: const [0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                  ArmSphereImage(
                    assetPath: ArmSphereAssets.heroWelcomeGrip,
                    fit: BoxFit.cover,
                    alignment: const Alignment(0.0, -0.22),
                    width: double.infinity,
                    height: heroHeight,
                    fallbackAsset: ArmSphereAssets.heroWelcomeGrip,
                    excludeFromSemantics: true,
                  ),
                  MythicAssetImage(
                    visualSlot: ArmSphereVisualSlot.roleHeroGrip,
                    fit: BoxFit.cover,
                    alignment: const Alignment(0.0, -0.22),
                    width: double.infinity,
                    height: heroHeight,
                    transparentFallbackOnError: true,
                  ),
                  // Smooth theme-calibrated edge fade into canvas
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          tokens.canvas.withValues(alpha: 0.18),
                          tokens.canvas.withValues(alpha: 0.34),
                          tokens.canvas.withValues(alpha: 0.85),
                          tokens.canvas,
                        ],
                        stops: const [0.0, 0.45, 0.80, 1.0],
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
                final bool compact = constraints.maxHeight < 780;
                final double heroSpacer = compact
                    ? (constraints.maxHeight * 0.14).clamp(78.0, 114.0)
                    : (constraints.maxHeight * 0.175).clamp(118.0, 152.0);
                final double sectionGap = compact ? 10.0 : 14.0;

                final Widget roleSection = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Role Section Header ──────────────────────────────
                    Row(
                      children: [
                        Container(
                          width: 3.5,
                          height: 14,
                          decoration: BoxDecoration(
                            color: AppTheme.mythicGold,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'SELECT YOUR ROLE IN THE ARENA',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: compact ? 10 : 12),

                    // ── Role Selection Cards (Athlete & Referee) — staggered entrance ──
                    for (int i = 0; i < _roles.length; i++)
                      Padding(
                        padding: EdgeInsets.only(bottom: compact ? 8 : 10),
                        child: _StaggeredRoleEntrance(
                          index: i,
                          animation: _contentSlideAnimation,
                          reducedMotion: reducedMotion,
                          child: _RoleSelectCard(
                            data: _roles[i],
                            compact: compact,
                            isSelected: _selectedRole == _roles[i].id,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _selectedRole = _roles[i].id;
                              });
                            },
                          ),
                        ),
                      ),

                    SizedBox(height: compact ? 6 : 10),

                    // ── Primary Action: ENTER ARENA ──────────────────────
                    _TactileEnterArenaButton(
                      compact: compact,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push(
                          '/register',
                          extra: {'role': _selectedRole},
                        );
                      },
                    ),

                    SizedBox(height: compact ? 8 : 10),

                    // ── Saved Accounts Quick-Resume (if remembered on device) ──
                    if (savedAccounts.isNotEmpty) ...[
                      ForgedSurfaceCard(
                        key: const ValueKey<String>(
                          'welcome_saved_account_quick_card',
                        ),
                        dense: true,
                        borderColor:
                            tokens.emerald.withValues(alpha: 0.55),
                        edgeAccentColor: tokens.emerald,
                        borderRadius: 14,
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: compact ? 8 : 10,
                        ),
                        onTap: _isQuickResuming
                            ? null
                            : () => _quickContinueSavedAccount(
                                  savedAccounts.first,
                                ),
                        child: Row(
                          children: [
                            MythicFighterAvatar(
                              imageUrl: savedAccounts.first.avatarUrl,
                              initial: savedAccounts.first.displayName,
                              size: 36,
                              borderColor: tokens.emerald,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'CONTINUE AS ${savedAccounts.first.displayName.toUpperCase()}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 11.5,
                                      letterSpacing: 0.4,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    savedAccounts.first.email,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontBody,
                                      fontSize: 11,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (_isQuickResuming)
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: tokens.primaryAccentLight,
                                ),
                              )
                            else if (savedAccounts.length > 1)
                              TextButton(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  AccountSwitcherSheet.show(context, ref);
                                },
                                child: Text(
                                  'ALL (${savedAccounts.length})',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.primaryAccentLight,
                                  ),
                                ),
                              )
                            else
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 18,
                                color: tokens.emerald,
                              ),
                          ],
                        ),
                      ),
                      SizedBox(height: compact ? 8 : 10),
                    ],

                    // ── Secondary Action: Existing Account / Saved Switcher ──
                    OutlinedButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        if (savedAccounts.isNotEmpty) {
                          AccountSwitcherSheet.show(context, ref);
                        } else {
                          context.push('/login');
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        backgroundColor: tokens.cardSurface,
                        foregroundColor: tokens.textPrimary,
                        side: BorderSide(
                          color: tokens.cardBorder,
                          width: 1.1,
                        ),
                        minimumSize: Size(double.infinity, compact ? 46 : 48),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusMedium),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                        ),
                      ),
                      child: Text(
                        savedAccounts.isNotEmpty
                            ? 'SAVED ACCOUNTS & SIGN IN'
                            : 'I ALREADY HAVE AN ACCOUNT',
                      ),
                    ),

                    SizedBox(height: compact ? 18 : 24),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 1,
                            color: tokens.cardBorder.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: tokens.textMuted.withValues(alpha: 0.6),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Container(
                            height: 1,
                            color: tokens.cardBorder.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: compact ? 14 : 18),

                    // ── Separate Organization Portal Entry ───────────────
                    ForgedSurfaceCard(
                      key: const ValueKey<String>(
                        'welcome_organization_portal_card',
                      ),
                      backgroundColor: tokens.recessedSurface,
                      borderColor: tokens.cardBorder,
                      borderRadius: 16,
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: compact ? 14 : 16,
                      ),
                      semanticLabel: 'Organization portal',
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/organization/portal');
                      },
                      child: Row(
                        children: [
                          const SizedBox(width: 22),
                          Expanded(
                            child: Text(
                              'Organization',
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                letterSpacing: 0.4,
                                color: tokens.textPure,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: tokens.textSecondary,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ],
                );

                return SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    compact ? 8 : 14,
                    20,
                    compact ? 14 : 22,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: heroSpacer),
                          reducedMotion
                              ? Text(
                                  'ARMSPHERE',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w900,
                                    fontSize: compact ? 30 : 32,
                                    letterSpacing: 1.5,
                                    color: AppTheme.mythicGoldLight,
                                  ),
                                )
                              : FadeTransition(
                                  opacity: _heroFadeAnimation,
                                  child: Text(
                                    'ARMSPHERE',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w900,
                                      fontSize: compact ? 30 : 32,
                                      letterSpacing: 1.5,
                                      color: AppTheme.mythicGoldLight,
                                    ),
                                  ),
                                ),
                          SizedBox(height: sectionGap),
                          if (reducedMotion)
                            roleSection
                          else
                            AnimatedBuilder(
                              animation: _contentSlideAnimation,
                              builder: (context, child) {
                                final dy =
                                    (1.0 - _contentSlideAnimation.value) * 16.0;
                                return Transform.translate(
                                  offset: Offset(0, dy),
                                  child: Opacity(
                                    opacity: _contentSlideAnimation.value,
                                    child: child,
                                  ),
                                );
                              },
                              child: roleSection,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// Forged Mythic Slate Role Selection Card.
///
/// Unselected cards use calm neutral obsidian borders (no red/crimson edge).
/// Selected cards highlight with champagne-gold edge accent and warm ember tint.
class _RoleSelectCard extends StatelessWidget {
  final _RoleCardData data;
  final bool compact;
  final bool isSelected;
  final VoidCallback onTap;

  const _RoleSelectCard({
    required this.data,
    required this.compact,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);

    return Semantics(
      selected: isSelected,
      button: true,
      label: '${data.title}. ${data.subtitle}',
      child: ForgedSurfaceCard(
        key: ValueKey<String>('welcome_role_card_${data.id}'),
        backgroundColor: isSelected ? tokens.modalSurface : tokens.cardSurface,
        borderColor: isSelected ? tokens.primaryAccent : tokens.cardBorder,
        edgeAccentColor: isSelected ? tokens.primaryAccent : null,
        borderRadius: 16,
        padding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compact ? 10 : 12,
        ),
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: compact ? 38 : 40,
              height: compact ? 38 : 40,
              decoration: BoxDecoration(
                color: isSelected ? tokens.warmEmberAccent : tokens.canvas,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected ? tokens.primaryAccent : tokens.cardBorder,
                  width: 1.0,
                ),
              ),
              child: Icon(
                data.icon,
                size: 20,
                color: isSelected
                    ? tokens.primaryAccentLight
                    : tokens.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    data.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                      letterSpacing: 0.5,
                      color: isSelected
                          ? tokens.primaryAccentLight
                          : tokens.textPure,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    data.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 11.5,
                      height: 1.3,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: ReducedMotion.duration(
                context,
                const Duration(milliseconds: 190),
              ),
              curve: Curves.easeOutCubic,
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected
                    ? AppTheme.mythicGold.withValues(alpha: 0.16)
                    : Colors.transparent,
                border: Border.all(
                  color: isSelected
                      ? AppTheme.mythicGold
                      : AppTheme.forgedCardBorder,
                  width: 1.5,
                ),
              ),
              child: AnimatedScale(
                scale: isSelected ? 1.0 : 0.0,
                duration: ReducedMotion.duration(
                  context,
                  const Duration(milliseconds: 180),
                ),
                curve: Curves.easeOutBack,
                child: const Icon(
                  Icons.check_rounded,
                  size: 14,
                  color: AppTheme.mythicGoldLight,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Primary "ENTER ARENA" CTA Button honoring [ReducedMotion].
class _TactileEnterArenaButton extends StatefulWidget {
  final VoidCallback onTap;
  final bool compact;

  const _TactileEnterArenaButton({
    required this.onTap,
    this.compact = false,
  });

  @override
  State<_TactileEnterArenaButton> createState() =>
      _TactileEnterArenaButtonState();
}

class _TactileEnterArenaButtonState extends State<_TactileEnterArenaButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressController;
  late final Animation<double> _scaleAnimation;
  bool _isEntering = false;

  @override
  void initState() {
    super.initState();
    _pressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 110),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.98).animate(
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
    final reduced = ReducedMotion.isReduced(context);
    final Widget buttonSurface = Container(
      height: widget.compact ? 48 : 52,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppTheme.warmEmber,
            Color(0xFF1F160E),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.mythicGold,
          width: 1.25,
        ),
      ),
      alignment: Alignment.center,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (_isEntering) ...[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2.0,
                color: AppTheme.mythicGoldLight,
              ),
            ),
            const SizedBox(width: 9),
          ],
          const Text(
            'ENTER ARENA',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 14.5,
              fontWeight: FontWeight.w900,
              color: AppTheme.mythicGoldLight,
              letterSpacing: 0.8,
            ),
          ),
          if (!_isEntering) ...[
            const SizedBox(width: 8),
            const Icon(
              Icons.arrow_forward_rounded,
              size: 18,
              color: AppTheme.mythicGoldLight,
            ),
          ],
        ],
      ),
    );

    return Semantics(
      button: true,
      label: 'Enter Arena',
      child: GestureDetector(
        onTapDown: (_) {
          if (!reduced) _pressController.forward();
        },
        onTapUp: (_) {
          if (!reduced) _pressController.reverse();
          if (_isEntering) return;
          setState(() => _isEntering = true);
          widget.onTap();
          Future<void>.delayed(const Duration(milliseconds: 500), () {
            if (mounted) setState(() => _isEntering = false);
          });
        },
        onTapCancel: () {
          if (!reduced) _pressController.reverse();
        },
        child: reduced
            ? buttonSurface
            : AnimatedBuilder(
                animation: _scaleAnimation,
                builder: (context, child) {
                  return Transform.scale(
                    scale: _scaleAnimation.value,
                    child: child,
                  );
                },
                child: buttonSurface,
              ),
      ),
    );
  }
}

class _StaggeredRoleEntrance extends StatelessWidget {
  final int index;
  final Animation<double> animation;
  final bool reducedMotion;
  final Widget child;

  const _StaggeredRoleEntrance({
    required this.index,
    required this.animation,
    required this.reducedMotion,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (reducedMotion) return child;
    final start = (index * 0.14).clamp(0.0, 0.5);
    final end = (start + 0.5).clamp(0.0, 1.0);
    return AnimatedBuilder(
      animation: animation,
      builder: (_, child) {
        final t = Curves.easeOutCubic.transform(
          ((animation.value - start) / (end - start)).clamp(0.0, 1.0),
        );
        return Transform.translate(
          offset: Offset(0, (1.0 - t) * 14.0),
          child: Opacity(opacity: t, child: child),
        );
      },
      child: child,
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
