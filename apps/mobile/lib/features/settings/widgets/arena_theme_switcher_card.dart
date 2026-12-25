import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/visual_theme_provider.dart';
import '../../../core/providers/theme_entitlements_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/forged_surface_card.dart';

/// MYTH-02B: Instant-Switching Arena Theme Selector inside Settings -> PREFERENCES.
///
/// Renders two compact side-by-side preview cards (`Classic Arena` and
/// `Forged Mythic`) calibrated to fit 360dp viewports and >=1.25x text scales
/// with zero `RenderFlex` overflow. Switching updates [visualThemeProvider]
/// instantaneously without disrupting auth, GoRouter state, or Official QR passes.
class ArenaThemeSwitcherCard extends ConsumerStatefulWidget {
  const ArenaThemeSwitcherCard({super.key});

  @override
  ConsumerState<ArenaThemeSwitcherCard> createState() =>
      _ArenaThemeSwitcherCardState();
}

class _ArenaThemeSwitcherCardState
    extends ConsumerState<ArenaThemeSwitcherCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(themeEntitlementsProvider.notifier).revalidateIfNeeded();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeTheme = ref.watch(effectiveVisualThemeProvider);
    final entitlements = ref.watch(themeEntitlementsProvider);
    final forgedUnlocked = ref.watch(canRenderForgedMythicProvider);
    final tokens = ArmSphereThemeTokens.of(context);

    return ForgedSurfaceCard(
      key: const ValueKey<String>('settings_arena_theme_card'),
      backgroundColor: tokens.cardSurface,
      borderColor: tokens.cardBorder,
      borderRadius: 17,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.palette_outlined,
                size: 18,
                color: tokens.primaryAccent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Arena Theme',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: tokens.textPure,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.navActiveFill,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: tokens.navActiveBorder.withValues(alpha: 0.7),
                      width: 1,
                    ),
                  ),
                  child: Text(
                    activeTheme.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w700,
                      fontSize: 10.5,
                      color: tokens.navActiveIcon,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _ThemeOptionTile(
                    key: const ValueKey<String>('theme_option_classicArena'),
                    themeOption: ArmSphereVisualTheme.classicArena,
                    previewTokens: ArmSphereThemeTokens.classicArena(),
                    isSelected:
                        activeTheme == ArmSphereVisualTheme.classicArena,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ref
                          .read(visualThemeProvider.notifier)
                          .setTheme(ArmSphereVisualTheme.classicArena);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ThemeOptionTile(
                    key: const ValueKey<String>('theme_option_forgedMythic'),
                    themeOption: ArmSphereVisualTheme.forgedMythic,
                    previewTokens: ArmSphereThemeTokens.forgedMythic(),
                    isSelected:
                        activeTheme == ArmSphereVisualTheme.forgedMythic,
                    isLocked: !forgedUnlocked,
                    badgeLabel: forgedUnlocked ? entitlements.badgeLabel : null,
                    onTap: () {
                      if (!forgedUnlocked) {
                        HapticFeedback.lightImpact();
                        final msg = entitlements.isLoading
                            ? 'Checking theme access…'
                            : 'Unlocked for accounts created during the early launch period.';
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(msg),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        return;
                      }
                      HapticFeedback.selectionClick();
                      ref
                          .read(visualThemeProvider.notifier)
                          .setTheme(ArmSphereVisualTheme.forgedMythic);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 13.5,
                color: tokens.semanticEmerald,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Switching themes never affects your account data, ELO ratings, or Official QR credentials.',
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    fontSize: 11,
                    height: 1.35,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ThemeOptionTile extends StatelessWidget {
  final ArmSphereVisualTheme themeOption;
  final ArmSphereThemeTokens previewTokens;
  final bool isSelected;
  final bool isLocked;
  final String? badgeLabel;
  final VoidCallback onTap;

  const _ThemeOptionTile({
    super.key,
    required this.themeOption,
    required this.previewTokens,
    required this.isSelected,
    this.isLocked = false,
    this.badgeLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeTokens = ArmSphereThemeTokens.of(context);
    final duration = ReducedMotion.duration(
      context,
      const Duration(milliseconds: 160),
    );
    final semanticsExtra = isLocked
        ? ' Locked.'
        : (badgeLabel != null ? ' $badgeLabel.' : '');

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${themeOption.displayName}. ${themeOption.subtitle}.$semanticsExtra',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: isSelected
                ? previewTokens.modalSurface
                : previewTokens.canvas,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: isSelected
                  ? previewTokens.primaryAccent
                  : activeTokens.cardBorder,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Mini visual palette swatch preview
              Container(
                height: 36,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      previewTokens.canvas,
                      previewTokens.warmEmberAccent,
                      previewTokens.cardSurface,
                    ],
                  ),
                  border: Border.all(
                    color: previewTokens.cardBorder,
                    width: 0.9,
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Accent metallic bar
                    Container(
                      height: 4,
                      width: 34,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        gradient: previewTokens.primaryMetallicGradient,
                      ),
                    ),
                    // Mini nav pill + rivalry swatch dots
                    Row(
                      children: [
                        Container(
                          width: 18,
                          height: 7,
                          decoration: BoxDecoration(
                            color: previewTokens.navActiveFill,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: previewTokens.navActiveBorder,
                              width: 0.8,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: previewTokens.combatCrimson,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: previewTokens.primaryAccent,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      themeOption.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        height: 1.2,
                        color: isSelected
                            ? previewTokens.primaryAccentLight
                            : activeTokens.textPure,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    isLocked
                        ? Icons.lock_outline_rounded
                        : (isSelected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked),
                    key: isLocked
                        ? ValueKey<String>(
                            'theme_option_${themeOption.name}_locked',
                          )
                        : null,
                    size: 16,
                    color: isLocked
                        ? activeTokens.textMuted
                        : (isSelected
                            ? previewTokens.primaryAccent
                            : activeTokens.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                themeOption.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontBody,
                  fontSize: 10.5,
                  height: 1.25,
                  color: activeTokens.textSecondary,
                ),
              ),
              if (badgeLabel != null && badgeLabel!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  key: const ValueKey<String>('theme_entitlement_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: previewTokens.primaryAccent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: previewTokens.primaryAccent.withValues(alpha: 0.5),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    badgeLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w700,
                      fontSize: 9.5,
                      color: previewTokens.primaryAccentLight,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
