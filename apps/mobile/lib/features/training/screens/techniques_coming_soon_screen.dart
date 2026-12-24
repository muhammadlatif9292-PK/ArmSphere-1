import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_modal_sheet.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../auth/providers/auth_provider.dart';

@immutable
class TechniqueDisciplinePreview {
  final String id;
  final String title;
  final String subtitle;
  final String focusSummary;
  final List<String> keyVectors;
  final IconData icon;

  const TechniqueDisciplinePreview({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.focusSummary,
    required this.keyVectors,
    required this.icon,
  });
}

const List<TechniqueDisciplinePreview> kTechniqueDisciplinePreviews =
    <TechniqueDisciplinePreview>[
  TechniqueDisciplinePreview(
    id: 'toproll',
    title: 'Toproll',
    subtitle: 'Leverage & Hand Control',
    focusSummary:
        'Attack your opponent’s fingertips by combining pronation, posting height, and steady backpressure toward your own pad.',
    keyVectors: <String>[
      'Rising & posting height at the go',
      'Active thumb & radial pronation',
      'Drag backpressure across the center',
    ],
    icon: Icons.trending_up_rounded,
  ),
  TechniqueDisciplinePreview(
    id: 'hook',
    title: 'Hook',
    subtitle: 'Inside Power & Cupping',
    focusSummary:
        'Pull the match inside by locking wrist flexion, sealing shoulder commitment, and driving side pressure through the elbow.',
    keyVectors: <String>[
      'Immediate wrist cup & supination',
      'Tight shoulder-to-hand connection',
      'Controlled lat drag off the start',
    ],
    icon: Icons.replay_rounded,
  ),
  TechniqueDisciplinePreview(
    id: 'pronation',
    title: 'Pronation',
    subtitle: 'Rotational Torque',
    focusSummary:
        'Develop rotational thumb-to-forearm strength to resist cupping attacks and open your opponent’s hand under load.',
    keyVectors: <String>[
      'Belt & strap isometric holds',
      'Dynamic rotational cable work',
      'Neutral-wrist torque endurance',
    ],
    icon: Icons.rotate_right_rounded,
  ),
  TechniqueDisciplinePreview(
    id: 'cupping',
    title: 'Cupping & Wrist',
    subtitle: 'Finger Containment',
    focusSummary:
        'Build deep finger and wrist flexion to secure high knuckles, absorb surges, and maintain table leverage.',
    keyVectors: <String>[
      'Thick-handle containment curls',
      'Low-knuckle & riser transitions',
      'End-range wrist stability',
    ],
    icon: Icons.front_hand_outlined,
  ),
  TechniqueDisciplinePreview(
    id: 'backpressure',
    title: 'Backpressure',
    subtitle: 'Drag & Hammer Lock',
    focusSummary:
        'Anchor your elbow angle with hammer curls, rising drags, and static lock-offs so you never get opened on the start.',
    keyVectors: <String>[
      '90-degree static elbow lock',
      'Cable hammer drag mechanics',
      'Defensive defensive-to-attack shift',
    ],
    icon: Icons.fitness_center_rounded,
  ),
  TechniqueDisciplinePreview(
    id: 'setup',
    title: 'Table Setup',
    subtitle: 'Grip, Stance & Safety',
    focusSummary:
        'Learn square shoulders, neutral elbow placement, and safe arm angles to maximize power while protecting tendons and joints.',
    keyVectors: <String>[
      'Fair webbing & knuckle height',
      'Hip anchor & stance balance',
      'Safe shoulder-inside-hand alignment',
    ],
    icon: Icons.sports_martial_arts_rounded,
  ),
];

/// Dual-theme Exercises & Techniques hub (Coming Soon).
///
/// Strictly honest: zero fabricated videos, launch dates, counts, or countdowns.
class TechniquesComingSoonScreen extends ConsumerWidget {
  const TechniquesComingSoonScreen({super.key});

  void _openDisciplineSheet(
    BuildContext context,
    TechniqueDisciplinePreview discipline,
    ArmSphereThemeTokens tokens,
  ) {
    HapticFeedback.selectionClick();
    CrystalModalSheet.show<void>(
      context: context,
      title: discipline.title,
      subtitle: discipline.subtitle,
      icon: discipline.icon,
      accentColor: tokens.primaryAccent,
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              discipline.focusSummary,
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                fontSize: 13.5,
                height: 1.48,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'PLANNED BREAKDOWNS',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: tokens.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            for (final vector in discipline.keyVectors)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tokens.primaryAccent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        vector,
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 13,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.recessedSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: tokens.primaryAccent.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.hourglass_top_rounded,
                    size: 15,
                    color: tokens.primaryAccentLight,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Guided drills and form breakdowns are in preparation.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = ArmSphereThemeTokens.of(context);
    final authState = ref.watch(authProvider);
    final profileAsync = ref.watch(athleteProfileProvider);
    final myProfileId = profileAsync.valueOrNull?['id']?.toString() ??
        authState.userProfile?['id']?.toString();
    final double scrollBottomPadding =
        MainShellScope.dockedScrollBottomPadding(context);

    return Scaffold(
      key: const ValueKey('techniques_coming_soon_screen'),
      backgroundColor: tokens.canvas,
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(
              domain: ArmSphereStageDomain.discover,
              scrimOpacity: 0.72,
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
                  16,
                  10,
                  16,
                  MainShellScope.dockTopBoundary(context) + scrollBottomPadding,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Hero Coming Soon Showcase Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: tokens.denseCardSurface,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            tokens.primaryAccent.withValues(alpha: 0.14),
                            tokens.denseCardSurface,
                            tokens.recessedSurface,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.36),
                          width: 1.15,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4.5,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: tokens.primaryAccent
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 13,
                                  color: tokens.primaryAccentLight,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'TRAINING LAB • COMING SOON',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.0,
                                    color: tokens.primaryAccentLight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Exercises & Techniques',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.3,
                              color: tokens.textPure,
                              height: 1.12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'A dedicated library for armwrestling mechanics, table drills, and strength progressions is on the way. Tap any discipline below to preview the core focus areas.',
                            style: TextStyle(
                              fontFamily: AppTheme.fontBody,
                              fontSize: 13,
                              height: 1.48,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'CORE DISCIPLINES PREVIEW',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w700,
                            fontSize: 10.5,
                            color: tokens.textMuted,
                          ),
                        ),
                        Text(
                          'TAP TO PREVIEW',
                          style: TextStyle(
                            fontFamily: AppTheme.fontMono,
                            letterSpacing: 0.6,
                            fontWeight: FontWeight.w700,
                            fontSize: 9.5,
                            color: tokens.primaryAccent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: kTechniqueDisciplinePreviews.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: 1.06,
                      ),
                      itemBuilder: (context, index) {
                        final discipline = kTechniqueDisciplinePreviews[index];
                        return TactilePressWrapper(
                          onTap: () => _openDisciplineSheet(
                            context,
                            discipline,
                            tokens,
                          ),
                          child: Container(
                            key: ValueKey('technique_card_${discipline.id}'),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: tokens.cardSurface,
                              gradient: tokens.cardGlassGradient,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: tokens.cardBorder,
                                width: 1.0,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: tokens.primaryAccent
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(11),
                                        border: Border.all(
                                          color: tokens.primaryAccent
                                              .withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: Icon(
                                        discipline.icon,
                                        size: 19,
                                        color: tokens.primaryAccentLight,
                                      ),
                                    ),
                                    Icon(
                                      Icons.arrow_outward_rounded,
                                      size: 15,
                                      color: tokens.textMuted,
                                    ),
                                  ],
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      discipline.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      discipline.subtitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontBody,
                                        fontSize: 11,
                                        height: 1.25,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    ElevatedActionCard(
                      padding: const EdgeInsets.all(16),
                      enableSlashes: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.timeline_rounded,
                                size: 18,
                                color: tokens.semanticEmerald,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Already Tracking Your Lifts?',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Use the 9-Lift Training Log to record working sets and personal records while technique modules are prepared.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          CrystalActionButton(
                            label: 'OPEN TRAINING LOG & PRS',
                            icon: Icons.fitness_center_rounded,
                            accentColor: tokens.primaryAccent,
                            expand: true,
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              if (myProfileId != null &&
                                  myProfileId.isNotEmpty) {
                                context.push(
                                    '/athlete/$myProfileId/training-log');
                              } else {
                                context.push('/athlete/profile');
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
