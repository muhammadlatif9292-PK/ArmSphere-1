import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/providers/informal_event_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/status_chip.dart';

/// MYTH-06B: Pickup Meetups (Informal Practice Sessions) Directory Screen.
///
/// - Backed by `GET /informal-events` via [informalEventListProvider].
/// - Uses [MythicBackdropScaffold] with [ArmSphereVisualSlot.arenaBackdrop]
///   (`bg_arena_mythic_obsidian.webp` in Forged Mythic with guaranteed gradient
///   fallback; `ArmSphereAssets.stageVenues9x16` in Classic Arena).
/// - Renders opaque [ForgedSurfaceCard] tiles, sanitized city/region text
///   (zero raw lat/lng), tabular date/attendee counts, and accurate states.
class InformalEventDirectoryScreen extends ConsumerWidget {
  const InformalEventDirectoryScreen({super.key});

  String _formatDate(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return 'Schedule TBA';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final amPm = dt.hour >= 12 ? 'PM' : 'AM';
    return '${dt.day} ${months[dt.month - 1]}, $h:${dt.minute.toString().padLeft(2, '0')} $amPm';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = ArmSphereThemeTokens.of(context);
    final eventsAsync = ref.watch(informalEventListProvider);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stageVenues9x16,
      enableEmberVignette: true,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(fallbackRoute: '/discover'),
        title: 'Pickup Meetups',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: CrystalHeaderActionPill(
                key: const ValueKey('informal_event_directory_create_button'),
                label: 'HOST MEETUP',
                icon: Icons.add,
                onTap: () => context.push('/informal-events/create'),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: tokens.primaryAccent,
        backgroundColor: tokens.cardSurface,
        onRefresh: () async => ref.invalidate(informalEventListProvider),
        child: eventsAsync.when(
          loading: () => ListView.separated(
            padding: const EdgeInsets.all(AppTheme.space16),
            itemCount: 4,
            separatorBuilder: (_, __) =>
                const SizedBox(height: AppTheme.space12),
            itemBuilder: (_, __) => const SkeletonPlaceholder(
              height: 104,
              borderRadius: AppTheme.radiusMedium,
            ),
          ),
          error: (e, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: AppTheme.space32),
              AppEmptyState(
                icon: Icons.error_outline,
                title: 'Could not load practice meetups',
                subtitle:
                    'Check your connection and retry to load local sparring sessions.',
                ctaLabel: 'Retry',
                onCtaTap: () => ref.invalidate(informalEventListProvider),
              ),
            ],
          ),
          data: (events) {
            if (events.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: AppTheme.space32),
                  AppEmptyState(
                    icon: Icons.sports_martial_arts_outlined,
                    title: 'No upcoming practice meetups',
                    subtitle:
                        'Local sparring sessions near you will appear here. Host one to get pullers to your table.',
                    ctaLabel: 'Host a Meetup',
                    onCtaTap: () {
                      HapticFeedback.lightImpact();
                      context.push('/informal-events/create');
                    },
                  ),
                ],
              );
            }

            return ListView.separated(
              key: const PageStorageKey<String>(
                'informal_event_directory_list_view',
              ),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                AppTheme.space16,
                AppTheme.space16,
                AppTheme.space16,
                MainShellScope.bottomClearance(context, additionalPadding: 44),
              ),
              itemCount: events.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(height: AppTheme.space12),
              itemBuilder: (context, index) {
                final e = events[index];
                final id = e['id']?.toString() ?? '';
                final title = e['title']?.toString() ?? 'Pickup Meetup';
                final city = ArmSphereFormatters.formatCleanAddress([
                  e['city']?.toString(),
                ]);
                final locationLine = ArmSphereFormatters.formatCleanAddress([
                  e['city']?.toString(),
                  e['province']?.toString(),
                ]);
                final date = _formatDate(e['scheduledAt']?.toString() ?? '');
                final participantCount =
                    (e['participantCount'] as num?)?.toInt() ?? 0;
                final maxParticipants = e['maxParticipants'] as num?;
                final isFull = maxParticipants != null &&
                    participantCount >= maxParticipants.toInt();

                return RepaintBoundary(
                  child: ForgedSurfaceCard(
                    padding: const EdgeInsets.all(AppTheme.space16),
                    edgeAccentColor: isFull
                        ? tokens.combatCrimson
                        : tokens.primaryAccent,
                    onTap: id.isEmpty
                        ? null
                        : () => context.push('/informal-events/$id'),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: tokens.surfaceElevated,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.55),
                              width: 1.0,
                            ),
                          ),
                          child: Center(
                            child: Icon(
                              Icons.sports_martial_arts,
                              color: tokens.primaryAccent,
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppTheme.space12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              StaticSafeNameText(
                                title,
                                maxLines: 2,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: tokens.textPure,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(
                                    Icons.schedule,
                                    size: 13,
                                    color: tokens.textMuted,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: TabularMetricText(
                                      locationLine.isNotEmpty
                                          ? '$date • $locationLine'
                                          : date,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppTheme.space8),
                              Wrap(
                                spacing: AppTheme.space6,
                                runSpacing: 4,
                                children: [
                                  StatusChip(
                                    label: isFull
                                        ? 'TABLE FULL ($participantCount)'
                                        : '$participantCount PULLERS JOINED',
                                    type: isFull
                                        ? StatusType.error
                                        : StatusType.success,
                                  ),
                                  if (city.isNotEmpty)
                                    StatusChip(
                                      label: city.toUpperCase(),
                                      type: StatusType.neutral,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: tokens.primaryAccent,
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
