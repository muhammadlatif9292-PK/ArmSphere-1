import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/armsphere_asset_resolver.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/mythic_backdrop_scaffold.dart';
import 'experiments/cards_experiment.dart';
import 'experiments/controls_experiment.dart';
import 'experiments/nav_experiment.dart';
import 'experiments/overlays_experiment.dart';
import 'experiments/signatures_experiment.dart';
import 'experiments/stats_experiment.dart';
import 'motion_lab_models.dart';

/// Private Dev-Only Motion Lab Studio (`/dev/motion-lab`).
///
/// Strictly isolated sandbox for previewing ArmSphere Table Physics treatments
/// side-by-side in BOTH `Classic Arena` and `Forged Mythic` themes.
///
/// Isolation guarantees:
/// - Switching `Classic | Mythic` updates LOCAL state ONLY and NEVER writes to
///   `VisualThemeStore` or `visualThemeProvider`.
/// - Zero network calls, zero writes to `OfflineQrPassCache`, zero real QR data.
/// - Zero `BackdropFilter` blur layers.
class MotionLabScreen extends ConsumerStatefulWidget {
  const MotionLabScreen({super.key});

  @override
  ConsumerState<MotionLabScreen> createState() => _MotionLabScreenState();
}

class _MotionLabScreenState extends ConsumerState<MotionLabScreen> {
  ArmSphereVisualTheme _localTheme = ArmSphereVisualTheme.forgedMythic;
  MotionLabCategory _category = MotionLabCategory.nav;
  MotionLabIntensity _intensity = MotionLabIntensity.medium;
  bool _reducedMotion = false;
  bool _hapticsEnabled = true;
  int _replayToken = 0;

  final Map<MotionLabCategory, int> _variantByCategory = {
    MotionLabCategory.nav: 1,
    MotionLabCategory.cards: 1,
    MotionLabCategory.controls: 1,
    MotionLabCategory.overlays: 1,
    MotionLabCategory.stats: 1,
    MotionLabCategory.signatures: 0,
  };

  List<MotionLabVariantOption> _variantsFor(MotionLabCategory category) =>
      switch (category) {
        MotionLabCategory.nav => kNavLabVariants,
        MotionLabCategory.cards => kCardsLabVariants,
        MotionLabCategory.controls => kControlsLabVariants,
        MotionLabCategory.overlays => kOverlaysLabVariants,
        MotionLabCategory.stats => kStatsLabVariants,
        MotionLabCategory.signatures => kSignaturesLabVariants,
      };

  void _triggerReplay() {
    setState(() => _replayToken++);
  }

  @override
  Widget build(BuildContext context) {
    final localThemeData = AppTheme.themeFor(_localTheme);
    final systemDisableAnimations = MediaQuery.disableAnimationsOf(context);

    return Theme(
      data: localThemeData,
      child: Builder(
        builder: (themedContext) {
          final tokens = ArmSphereThemeTokens.of(themedContext);
          final variants = _variantsFor(_category);
          final selectedIdx = (_variantByCategory[_category] ?? 0)
              .clamp(0, variants.length - 1);
          final activeVariant = variants[selectedIdx];
          final config = MotionLabConfig(
            intensity: _intensity,
            reducedMotion: _reducedMotion,
            systemDisableAnimations: systemDisableAnimations,
            hapticsEnabled: _hapticsEnabled,
            variantIndex: selectedIdx,
            replayToken: _replayToken,
          );

          return MythicBackdropScaffold(
            visualSlot: ArmSphereVisualSlot.arenaBackdrop,
            backdropMode: MythicBackdropMode.ambient,
            backdropDimming: 0.42,
            safeAreaTop: true,
            safeAreaBottom: true,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Compact AppBar (`< Motion Lab` | `Classic | Mythic` | `DEV`)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                  child: Row(
                    children: [
                      IconButton(
                        key: const ValueKey('motion_lab_back_btn'),
                        tooltip: 'Back',
                        onPressed: () {
                          if (themedContext.canPop()) {
                            themedContext.pop();
                          } else {
                            themedContext.go('/home');
                          }
                        },
                        icon: Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 18,
                          color: tokens.textPure,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Motion Lab',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: tokens.textPure,
                          ),
                        ),
                      ),
                      // Local Theme Toggle (never touches VisualThemeStore!)
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: tokens.denseReadableCard.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: tokens.cardBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _LocalThemeChip(
                              buttonKey:
                                  const ValueKey('motion_lab_theme_classic'),
                              label: 'Classic',
                              active:
                                  _localTheme == ArmSphereVisualTheme.classicArena,
                              onTap: () => setState(
                                () => _localTheme =
                                    ArmSphereVisualTheme.classicArena,
                              ),
                            ),
                            _LocalThemeChip(
                              buttonKey:
                                  const ValueKey('motion_lab_theme_mythic'),
                              label: 'Mythic',
                              active:
                                  _localTheme == ArmSphereVisualTheme.forgedMythic,
                              onTap: () => setState(
                                () => _localTheme =
                                    ArmSphereVisualTheme.forgedMythic,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primaryAccent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Text(
                          'DEV',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.primaryAccentLight,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 2. Horizontal Category Pill Strip (6 tabs)
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    scrollDirection: Axis.horizontal,
                    itemCount: MotionLabCategory.values.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final cat = MotionLabCategory.values[i];
                      return MotionLabPill(
                        buttonKey: ValueKey<String>('motion_lab_cat_${cat.name}'),
                        label: cat.label,
                        selected: _category == cat,
                        onTap: () => setState(() => _category = cat),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),

                // 3. Centered Live Preview Stage (`PREVIEW` tag + isolated demo)
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      decoration: BoxDecoration(
                        color: tokens.cardSurface.withValues(alpha: 0.84),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: tokens.cardBorder.withValues(alpha: 0.9),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.canvas.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: tokens.primaryAccent
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                                child: Text(
                                  'PREVIEW',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9,
                                    letterSpacing: 1.0,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.primaryAccentLight,
                                  ),
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  '${_category.label} • ${_localTheme.displayName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontBody,
                                    fontSize: 10.5,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          switch (_category) {
                            MotionLabCategory.nav =>
                              NavMotionExperiment(config: config),
                            MotionLabCategory.cards =>
                              CardsMotionExperiment(config: config),
                            MotionLabCategory.controls =>
                              ControlsMotionExperiment(config: config),
                            MotionLabCategory.overlays =>
                              OverlaysMotionExperiment(config: config),
                            MotionLabCategory.stats =>
                              StatsMotionExperiment(config: config),
                            MotionLabCategory.signatures =>
                              SignaturesMotionExperiment(config: config),
                          },
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // 4. Variant Selector Strip (`A` | `B` | `C` with gold dot on default)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: List.generate(variants.length, (i) {
                      final v = variants[i];
                      return MotionLabPill(
                        buttonKey: ValueKey<String>(
                          'motion_lab_variant_${_category.name}_${v.code}',
                        ),
                        label: '${v.code}. ${v.label}',
                        selected: selectedIdx == i,
                        showRecommendedDot: v.isRecommended,
                        onTap: () => setState(
                          () => _variantByCategory[_category] = i,
                        ),
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 8),

                // 5. Compact Footer Controls (`Subtle | Medium | Expressive`, toggles, `Replay`)
                Container(
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: tokens.denseReadableCard.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: tokens.cardBorder),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: MotionLabIntensity.values.map((level) {
                          return MotionLabPill(
                            buttonKey: ValueKey<String>(
                              'motion_lab_intensity_${level.name}',
                            ),
                            label: '${level.label} (${level.multiplier}×)',
                            selected: _intensity == level,
                            onTap: () => setState(() => _intensity = level),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              MotionLabPill(
                                buttonKey:
                                    const ValueKey('motion_lab_reduced_toggle'),
                                label: _reducedMotion
                                    ? 'Reduced: ON'
                                    : 'Reduced: OFF',
                                selected: _reducedMotion,
                                onTap: () => setState(
                                  () => _reducedMotion = !_reducedMotion,
                                ),
                              ),
                              MotionLabPill(
                                buttonKey:
                                    const ValueKey('motion_lab_haptics_toggle'),
                                label: _hapticsEnabled
                                    ? 'Haptics: ON'
                                    : 'Haptics: OFF',
                                selected: _hapticsEnabled,
                                onTap: () => setState(
                                  () => _hapticsEnabled = !_hapticsEnabled,
                                ),
                              ),
                            ],
                          ),
                          MotionLabPill(
                            buttonKey: const ValueKey('motion_lab_replay_btn'),
                            label: 'Replay',
                            selected: true,
                            onTap: _triggerReplay,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // 1-line engineering readout bar
                      Text(
                        activeVariant.readout.formatSummary(config),
                        key: const ValueKey('motion_lab_readout_text'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 10.2,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LocalThemeChip extends StatelessWidget {
  final Key? buttonKey;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _LocalThemeChip({
    this.buttonKey,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return GestureDetector(
      key: buttonKey,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? tokens.primaryAccent.withValues(alpha: 0.25)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 10.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active ? tokens.primaryAccentLight : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}
