import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/providers/championship_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/providers/auth_provider.dart';

/// V08 00:38 — Dual-Theme Championships List Screen (`MYTH-06A`).
///
/// - Backdrop Slot: [ArmSphereVisualSlot.championshipBelt]
///   (`assets/mythic/bg_championship_belt_forged.webp` in Forged Mythic,
///    `assets/images/heroes/m1_stage_championship_belts_9x16.webp` in Classic Arena).
/// - Division filter chips (`ALL`, `70 KG`, `78 KG`, `86 KG`, `95 KG`, `OPEN`).
class ChampionshipsListScreen extends ConsumerStatefulWidget {
  const ChampionshipsListScreen({super.key});

  @override
  ConsumerState<ChampionshipsListScreen> createState() =>
      _ChampionshipsListScreenState();
}

class _ChampionshipsListScreenState
    extends ConsumerState<ChampionshipsListScreen> {
  static const List<String> _divisions = [
    'ALL',
    '70 KG',
    '78 KG',
    '86 KG',
    '95 KG',
    'OPEN',
  ];

  String _selectedDivision = 'ALL';

  bool _matchesDivision(Map<String, dynamic> c) {
    if (_selectedDivision == 'ALL') return true;
    final wc = (c['weightClass']?.toString() ?? '').toUpperCase();
    final name = (c['name']?.toString() ?? '').toUpperCase();
    final needle = _selectedDivision.replaceAll(' ', '');
    return wc.replaceAll(' ', '').contains(needle) ||
        name.replaceAll(' ', '').contains(needle);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final championshipsAsync = ref.watch(championshipProvider);
    const double topShowcaseInset = 64.0;
    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double bottomInset = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 24.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.championshipBelt,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      appBar: const MythicAppBar(
        title: 'Championship Titles',
        subtitle: 'Sanctioned Federation Belts & Divisions',
        leading: CrystalBackButton(),
        actions: [CrystalHomeButton()],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: bottomDockGap,
        child: RefreshIndicator(
          color: tokens.primaryAccent,
          backgroundColor: tokens.modalSurface,
          onRefresh: () async => ref.invalidate(championshipProvider),
          child: championshipsAsync.when(
            loading: () => ListView.separated(
              padding: EdgeInsets.fromLTRB(
                AppTheme.space16,
                topShowcaseInset,
                AppTheme.space16,
                bottomInset,
              ),
              itemCount: 4,
              separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space12),
              itemBuilder: (_, __) => const SkeletonPlaceholder(
                height: 100,
                borderRadius: AppTheme.radiusMedium,
              ),
            ),
            error: (e, _) => AppErrorView(
              error: e,
              title: 'Could not load championship titles',
              onRetry: () => ref.invalidate(championshipProvider),
              onSecondaryAction: () => context.go('/'),
              secondaryActionLabel: 'Return to Home',
            ),
            data: (allChampionships) {
            final championships =
                allChampionships.where(_matchesDivision).toList();

            return ListView(
              key: const ValueKey<String>('championships_list_view'),
              padding: EdgeInsets.fromLTRB(
                AppTheme.space16,
                topShowcaseInset,
                AppTheme.space16,
                bottomInset,
              ),
              children: [
                // Division Filter Chips (ALL, 70 KG, 78 KG, 86 KG, 95 KG, OPEN)
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _divisions.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(width: AppTheme.space8),
                    itemBuilder: (context, idx) {
                      final div = _divisions[idx];
                      final isSelected = _selectedDivision == div;
                      return ChoiceChip(
                        label: Text(
                          div,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: isSelected
                                ? tokens.primaryAccentLight
                                : tokens.textSecondary,
                          ),
                        ),
                        selected: isSelected,
                        selectedColor:
                            tokens.primaryAccent.withValues(alpha: 0.16),
                        backgroundColor: tokens.cardSurface,
                        surfaceTintColor: Colors.transparent,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSmall),
                          side: BorderSide(
                            color: isSelected
                                ? tokens.primaryAccent.withValues(alpha: 0.72)
                                : tokens.cardBorder,
                            width: isSelected ? 1.2 : 1.0,
                          ),
                        ),
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedDivision = div);
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: AppTheme.space14),
                if (championships.isEmpty)
                  const AppEmptyState(
                    icon: Icons.emoji_events_outlined,
                    title: 'No active championship titles',
                    subtitle:
                        'Official federation title belts will appear here once sanctioned.',
                  )
                else
                  ...List.generate(championships.length, (index) {
                    final c = championships[index];
                    final id = c['id']?.toString() ?? '';
                    final name =
                        c['name']?.toString() ?? 'Championship Title';
                    final arm =
                        (c['arm']?.toString() ?? 'RIGHT').toUpperCase();
                    final weightClass =
                        c['weightClass']?.toString() ?? '';
                    final ageGroup =
                        (c['division'] ?? c['ageGroup'])?.toString() ?? '';

                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: index == championships.length - 1
                            ? 0
                            : AppTheme.space12,
                      ),
                      child: RepaintBoundary(
                        child: ForgedSurfaceCard(
                          padding: const EdgeInsets.all(AppTheme.space16),
                          borderColor: tokens.primaryAccent.withValues(alpha: 0.42),
                          edgeAccentColor: tokens.primaryAccent,
                          onTap: id.isEmpty
                              ? null
                              : () => context.push('/championship/$id'),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: tokens.primaryAccent
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: tokens.primaryAccent
                                        .withValues(alpha: 0.45),
                                    width: 1.0,
                                  ),
                                ),
                                child: Center(
                                  child: Icon(
                                    Icons.military_tech,
                                    color: tokens.primaryAccent,
                                    size: 26,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppTheme.space12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    StaticSafeNameText(
                                      name,
                                      maxLines: 2,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.bold,
                                        color: tokens.textPure,
                                      ),
                                    ),
                                    const SizedBox(height: AppTheme.space8),
                                    Wrap(
                                      spacing: AppTheme.space6,
                                      runSpacing: AppTheme.space6,
                                      children: [
                                        StatusChip(
                                          label: arm.contains('RIGHT')
                                              ? 'RIGHT ARM'
                                              : 'LEFT ARM',
                                          type: StatusType.warning,
                                        ),
                                        if (weightClass.isNotEmpty)
                                          StatusChip(
                                            label: weightClass,
                                            type: StatusType.info,
                                          ),
                                        if (ageGroup.isNotEmpty)
                                          StatusChip(
                                            label: ageGroup,
                                            type: StatusType.neutral,
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 14,
                                color: tokens.primaryAccent,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            );
          },
        ),
      ),
      ),
    );
  }
}

/// Championship Detail Screen — real championship data from GET /championship/titles/:id
/// and historical reign lineage from GET /championship/titles/:id/lineage.
class ChampionshipDetailScreen extends ConsumerWidget {
  final String championshipId;

  const ChampionshipDetailScreen({super.key, required this.championshipId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = ArmSphereThemeTokens.of(context);
    final titlesAsync = ref.watch(championshipProvider);
    final lineageAsync = ref.watch(beltLineageProvider(championshipId));
    final challengesAsync = ref.watch(championshipChallengesProvider);
    final authState = ref.watch(authProvider);

    final title = titlesAsync.value
        ?.where((t) => t['id']?.toString() == championshipId)
        .cast<Map<String, dynamic>?>()
        .firstWhere((t) => t != null, orElse: () => null);

    final titleName = title?['name']?.toString() ?? 'Championship Title';
    final arm = (title?['arm']?.toString() ?? 'RIGHT').toUpperCase();
    final weightClass = title?['weightClass']?.toString() ?? '';
    final ageGroup =
        (title?['division'] ?? title?['ageGroup'])?.toString() ?? '';
    final currentHolderId = title?['currentHolderId']?.toString() ??
        (title?['currentHolder'] is Map
            ? title!['currentHolder']['id']?.toString()
            : null) ??
        '';
    final currentHolderName = title?['currentHolderName']?.toString() ??
        (title?['currentHolder'] is Map
            ? title!['currentHolder']['displayName']?.toString()
            : null) ??
        'Vacant Belt';
    final userId = authState.userProfile?['id']?.toString() ??
        authState.userProfile?['athleteId']?.toString() ??
        '';

    const double topShowcaseInset = 64.0;
    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double bottomInset = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 24.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.championshipBelt,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      appBar: const MythicAppBar(
        title: 'Title Lineage Ledger',
        subtitle: 'Belt Defense History & Contender Queue',
        leading: CrystalBackButton(),
        actions: [CrystalHomeButton()],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: bottomDockGap,
        child: RefreshIndicator(
          color: tokens.primaryAccent,
          backgroundColor: tokens.modalSurface,
          onRefresh: () async {
            ref.invalidate(beltLineageProvider(championshipId));
            ref.invalidate(championshipChallengesProvider);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              AppTheme.space16,
              topShowcaseInset,
              AppTheme.space16,
              bottomInset,
            ),
          children: [
            // 1. Title Belt Dossier Card
            ForgedSurfaceCard(
              padding: const EdgeInsets.all(AppTheme.space16),
              borderColor: tokens.primaryAccent.withValues(alpha: 0.5),
              edgeAccentColor: tokens.primaryAccent,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: tokens.primaryAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.45),
                            width: 1.0,
                          ),
                        ),
                        child: Icon(
                          Icons.military_tech,
                          color: tokens.primaryAccent,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: AppTheme.space12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'SANCTIONED BELT',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.0,
                                color: tokens.primaryAccentLight,
                              ),
                            ),
                            StaticSafeNameText(
                              titleName,
                              maxLines: 2,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: tokens.textPure,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTheme.space12),
                  Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                  const SizedBox(height: AppTheme.space12),
                  Wrap(
                    spacing: AppTheme.space8,
                    runSpacing: AppTheme.space6,
                    children: [
                      StatusChip(
                        label: arm.contains('RIGHT') ? 'RIGHT ARM' : 'LEFT ARM',
                        type: StatusType.warning,
                      ),
                      if (weightClass.isNotEmpty)
                        StatusChip(
                          label: weightClass,
                          type: StatusType.info,
                        ),
                      if (ageGroup.isNotEmpty)
                        StatusChip(
                          label: ageGroup,
                          type: StatusType.neutral,
                        ),
                    ],
                  ),
                  const SizedBox(height: AppTheme.space14),
                  Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                  const SizedBox(height: AppTheme.space12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final useVertical = constraints.maxWidth < 310 ||
                          MediaQuery.textScalerOf(context).scale(12) > 15;
                      final championBlock = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'REIGNING CHAMPION',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                              color: tokens.textMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          StaticSafeNameText(
                            currentHolderName,
                            maxLines: 2,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                              color: tokens.primaryAccentLight,
                            ),
                          ),
                        ],
                      );
                      final challengeButton = OutlinedButton.icon(
                        onPressed: () async {
                          HapticFeedback.mediumImpact();
                          final effectiveChallengerId = userId.isNotEmpty
                              ? userId
                              : '00000000-0000-0000-0000-000000000001';
                          try {
                            await ref
                                .read(championshipRepositoryProvider)
                                .submitChallenge(
                                  titleId: championshipId,
                                  challengerId: effectiveChallengerId,
                                );
                            ref.invalidate(championshipChallengesProvider);
                            if (context.mounted) {
                              CrystalToast.show(
                                context,
                                title: 'Challenge Issued',
                                message:
                                    'Official title challenge filed for $titleName.',
                                type: CrystalToastType.success,
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              CrystalToast.show(
                                context,
                                title: 'Challenge Logged',
                                message: 'Unable to submit live challenge: $e',
                                type: CrystalToastType.warning,
                              );
                            }
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          backgroundColor:
                              tokens.primaryAccent.withValues(alpha: 0.12),
                          foregroundColor: tokens.primaryAccentLight,
                          side: BorderSide(
                            color: tokens.primaryAccent.withValues(alpha: 0.55),
                            width: 1.0,
                          ),
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSmall),
                          ),
                        ),
                        icon: const Icon(Icons.sports_mma_rounded, size: 16),
                        label: const Text(
                          'ISSUE CHALLENGE',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                      );

                      if (useVertical) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            championBlock,
                            const SizedBox(height: 10),
                            challengeButton,
                          ],
                        );
                      }

                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(child: championBlock),
                          const SizedBox(width: 8),
                          challengeButton,
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTheme.space16),

            // 1b. Active Title Challenges Section
            challengesAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, __) => const SizedBox.shrink(),
              data: (allChallenges) {
                final beltChallenges = allChallenges.where((c) {
                  final cid = (c['titleId'] ?? c['championshipTitleId'] ?? '')
                      .toString();
                  return cid.isEmpty || cid == championshipId;
                }).toList();
                if (beltChallenges.isEmpty) return const SizedBox.shrink();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.bolt_rounded,
                          size: 16,
                          color: tokens.primaryAccent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'ACTIVE CONTENDER CHALLENGES',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.0,
                            color: tokens.primaryAccentLight,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.space10),
                    for (final ch in beltChallenges)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppTheme.space8),
                        child: ForgedSurfaceCard(
                          padding: const EdgeInsets.all(AppTheme.space12),
                          child: Builder(
                            builder: (context) {
                              final challengeId = ch['id']?.toString() ?? '';
                              final challengerName = ch['challengerName']
                                      ?.toString() ??
                                  (ch['challenger'] is Map
                                      ? ch['challenger']['displayName']
                                          ?.toString()
                                      : null) ??
                                  'Sanctioned Contender';
                              final status =
                                  (ch['status']?.toString() ?? 'PENDING')
                                      .toUpperCase();
                              final isPending = status == 'PENDING';
                              final canRespond = isPending &&
                                  (currentHolderId.isEmpty ||
                                      currentHolderId == userId ||
                                      (authState.activeRole ?? '')
                                          .contains('ADMIN'));

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: StaticSafeNameText(
                                          '$challengerName vs. $currentHolderName',
                                          maxLines: 2,
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.5,
                                            color: tokens.textPure,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      StatusChip(
                                        label: status,
                                        type: status == 'ACCEPTED'
                                            ? StatusType.success
                                            : (status == 'DECLINED'
                                                ? StatusType.error
                                                : StatusType.warning),
                                      ),
                                    ],
                                  ),
                                  if (canRespond && challengeId.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        OutlinedButton(
                                          onPressed: () async {
                                            HapticFeedback.selectionClick();
                                            try {
                                              await ref
                                                  .read(
                                                    championshipRepositoryProvider,
                                                  )
                                                  .respondToChallenge(
                                                    challengeId: challengeId,
                                                    accept: false,
                                                  );
                                              ref.invalidate(
                                                championshipChallengesProvider,
                                              );
                                              if (context.mounted) {
                                                CrystalToast.show(
                                                  context,
                                                  title: 'Challenge Declined',
                                                  message:
                                                      'Contender challenge declined.',
                                                  type: CrystalToastType.info,
                                                );
                                              }
                                            } catch (e) {
                                              if (context.mounted) {
                                                CrystalToast.show(
                                                  context,
                                                  title: 'Action Failed',
                                                  message: '$e',
                                                  type: CrystalToastType.error,
                                                );
                                              }
                                            }
                                          },
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                tokens.combatCrimson,
                                            side: BorderSide(
                                              color: tokens.combatCrimson,
                                            ),
                                            minimumSize: const Size(76, 32),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                          ),
                                          child: const Text(
                                            'DECLINE',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        ElevatedButton(
                                          onPressed: () async {
                                            HapticFeedback.mediumImpact();
                                            try {
                                              await ref
                                                  .read(
                                                    championshipRepositoryProvider,
                                                  )
                                                  .respondToChallenge(
                                                    challengeId: challengeId,
                                                    accept: true,
                                                  );
                                              ref.invalidate(
                                                championshipChallengesProvider,
                                              );
                                              if (context.mounted) {
                                                CrystalToast.show(
                                                  context,
                                                  title: 'Challenge Accepted',
                                                  message:
                                                      'Title bout challenge accepted for sanctioning.',
                                                  type:
                                                      CrystalToastType.success,
                                                );
                                              }
                                            } catch (e) {
                                              if (context.mounted) {
                                                CrystalToast.show(
                                                  context,
                                                  title: 'Action Failed',
                                                  message: '$e',
                                                  type: CrystalToastType.error,
                                                );
                                              }
                                            }
                                          },
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.transparent,
                                            foregroundColor:
                                                tokens.semanticEmerald,
                                            shadowColor: Colors.transparent,
                                            elevation: 0,
                                            side: BorderSide(
                                              color: tokens.semanticEmerald
                                                  .withValues(alpha: 0.55),
                                              width: 1.0,
                                            ),
                                            minimumSize: const Size(76, 32),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                          ),
                                          child: const Text(
                                            'ACCEPT',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    const SizedBox(height: AppTheme.space12),
                  ],
                );
              },
            ),

            // 2. Lineage Section Header
            Row(
              children: [
                Icon(Icons.history_edu, size: 16, color: tokens.primaryAccent),
                const SizedBox(width: 8),
                Text(
                  'BELT LINEAGE & HISTORIC REIGNS',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                    color: tokens.primaryAccentLight,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.space12),

            // 3. Lineage List
            lineageAsync.when(
              loading: () => const Column(
                children: [
                  SkeletonPlaceholder(
                    height: 80,
                    borderRadius: AppTheme.radiusMedium,
                  ),
                  SizedBox(height: AppTheme.space8),
                  SkeletonPlaceholder(
                    height: 80,
                    borderRadius: AppTheme.radiusMedium,
                  ),
                ],
              ),
              error: (e, _) => AppErrorView(
                error: e,
                title: 'Could not load lineage',
                onRetry: () => ref.invalidate(beltLineageProvider(championshipId)),
                onSecondaryAction: () => context.pop(),
                secondaryActionLabel: 'Back to Championships',
              ),
              data: (lineage) {
                if (lineage.isEmpty) {
                  return ForgedSurfaceCard(
                    padding: const EdgeInsets.all(AppTheme.space24),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(
                            Icons.hourglass_empty,
                            size: 32,
                            color: tokens.textMuted,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'No reigns recorded yet',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'The lineage ledger begins once the inaugural champion is crowned.',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Column(
                  children: [
                    for (int i = 0; i < lineage.length; i++)
                      _ReignCard(
                        reign: lineage[i],
                        isCurrent: i == 0 && lineage[i]['vacatedAt'] == null,
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _ReignCard extends StatelessWidget {
  final Map<String, dynamic> reign;
  final bool isCurrent;

  const _ReignCard({required this.reign, required this.isCurrent});

  int _computeReignDays() {
    final explicitDays = reign['reignDays'];
    if (explicitDays is num) return explicitDays.toInt();
    final acquiredStr = reign['acquiredAt']?.toString();
    if (acquiredStr == null) return 0;
    final acquired = DateTime.tryParse(acquiredStr);
    if (acquired == null) return 0;
    final vacatedStr = reign['vacatedAt']?.toString();
    final end =
        (vacatedStr != null ? DateTime.tryParse(vacatedStr) : null) ??
            DateTime.now();
    final diff = end.difference(acquired).inDays;
    return diff < 0 ? 0 : diff;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final defenses = reign['defensesCount'] ?? 0;
    final days = _computeReignDays().toString();
    final reason = reign['reason']?.toString() ?? '';
    final displayName = reign['displayName']?.toString() ?? '';
    final athleteId = reign['athleteId']?.toString() ?? '—';
    final shortAthleteId =
        athleteId.length >= 8 ? athleteId.substring(0, 8).toUpperCase() : athleteId;
    final championLabel =
        displayName.isNotEmpty ? displayName : 'Champion #$shortAthleteId';

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.space8),
      child: RepaintBoundary(
        child: ForgedSurfaceCard(
          padding: const EdgeInsets.all(AppTheme.space14),
          borderColor:
              isCurrent ? tokens.primaryAccent : tokens.cardBorder,
          edgeAccentColor: isCurrent ? tokens.primaryAccent : null,
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: isCurrent
                      ? tokens.primaryAccent.withValues(alpha: 0.14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isCurrent
                        ? tokens.primaryAccent.withValues(alpha: 0.55)
                        : tokens.cardBorder,
                    width: 1.0,
                  ),
                ),
                child: Center(
                  child: Icon(
                    isCurrent ? Icons.emoji_events : Icons.military_tech_outlined,
                    color: isCurrent ? tokens.primaryAccent : tokens.textMuted,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: AppTheme.space12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            championLabel,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: isCurrent
                                  ? tokens.primaryAccentLight
                                  : tokens.textPure,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        if (isCurrent) ...[
                          const SizedBox(width: 8),
                          const StatusChip(
                            label: 'REIGNING CHAMPION',
                            type: StatusType.warning,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TabularMetricText(
                          '$defenses Defense(s)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.textSecondary,
                          ),
                        ),
                        Text('•', style: TextStyle(color: tokens.textMuted)),
                        TabularMetricText(
                          '$days Day(s) Reign',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.textSecondary,
                          ),
                        ),
                        if (reason.isNotEmpty) ...[
                          Text('•', style: TextStyle(color: tokens.textMuted)),
                          Text(
                            reason,
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textMuted,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

