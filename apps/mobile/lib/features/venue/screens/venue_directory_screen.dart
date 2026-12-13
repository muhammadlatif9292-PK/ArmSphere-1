import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/providers/venue_provider.dart';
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

/// MYTH-06B: Training Venues Directory Screen.
///
/// - Backed by `GET /venues` via [venueListProvider] (preserving `venueFilterProvider`
///   and `SubmitVenueScreen` cache invalidation).
/// - Uses [MythicBackdropScaffold] with [ArmSphereVisualSlot.arenaBackdrop]
///   (`bg_arena_mythic_obsidian.webp` in Forged Mythic with guaranteed gradient
///   fallback; `ArmSphereAssets.stageVenues9x16` in Classic Arena).
/// - Renders opaque [ForgedSurfaceCard] tiles, sanitized addresses (zero raw
///   lat/lng), verified table indicators, and accurate loading/empty/error states.
class VenueDirectoryScreen extends ConsumerWidget {
  const VenueDirectoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = ArmSphereThemeTokens.of(context);
    final venuesAsync = ref.watch(venueListProvider);
    final venueFilter = ref.watch(venueFilterProvider);
    final hasActiveRegionFilter =
        venueFilter.province.trim().isNotEmpty ||
        venueFilter.city.trim().isNotEmpty;

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stageVenues9x16,
      enableEmberVignette: true,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(fallbackRoute: '/discover'),
        title: 'Training Venues',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: CrystalHeaderActionPill(
                key: const ValueKey('venue_directory_create_button'),
                label: 'SUBMIT VENUE',
                icon: Icons.add_location_alt_outlined,
                onTap: () => context.push('/venues/submit'),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (hasActiveRegionFilter)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.space16,
                AppTheme.space12,
                AppTheme.space16,
                0,
              ),
              child: ForgedSurfaceCard(
                key: const ValueKey<String>('venue_active_filter_bar'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                borderColor: tokens.combatSteelBlue.withValues(alpha: 0.55),
                child: Row(
                  children: [
                    Icon(
                      Icons.filter_alt_outlined,
                      size: 16,
                      color: tokens.combatSteelBlue,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Filtered by ${ArmSphereFormatters.formatCleanAddress([venueFilter.city, venueFilter.province])}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        ref.read(venueFilterProvider.notifier).state =
                            const VenueFilter();
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: tokens.primaryAccent,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 30),
                      ),
                      child: const Text(
                        'Clear',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              color: tokens.primaryAccent,
              backgroundColor: tokens.cardSurface,
              onRefresh: () async =>
                  ref.read(venueListProvider.notifier).refresh(),
              child: venuesAsync.when(
                loading: () => ListView.separated(
                  padding: const EdgeInsets.all(AppTheme.space16),
                  itemCount: 4,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: AppTheme.space12),
                  itemBuilder: (_, __) => const SkeletonPlaceholder(
                    height: 96,
                    borderRadius: AppTheme.radiusMedium,
                  ),
                ),
                error: (e, _) => ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: AppTheme.space32),
                    AppEmptyState(
                      icon: Icons.error_outline,
                      title: 'Could not load venues',
                      subtitle:
                          'Check your connection and retry to load verified training gyms.',
                      ctaLabel: 'Retry',
                      onCtaTap: () => ref.invalidate(venueListProvider),
                    ),
                  ],
                ),
                data: (venues) {
                  if (venues.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const SizedBox(height: AppTheme.space32),
                        AppEmptyState(
                          icon: Icons.location_on_outlined,
                          title: hasActiveRegionFilter
                              ? 'No venues match this region'
                              : 'No venues listed yet',
                          subtitle: hasActiveRegionFilter
                              ? 'Clear the region filter to view all certified training gyms, or submit a local venue.'
                              : 'Know a training gym with official armwrestling tables? Submit it for federation certification.',
                          ctaLabel: 'Submit a Venue',
                          onCtaTap: () {
                            HapticFeedback.lightImpact();
                            context.push('/venues/submit');
                          },
                        ),
                      ],
                    );
                  }

                  return ListView.separated(
                    key: const PageStorageKey<String>(
                      'venue_directory_list_view',
                    ),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      AppTheme.space16,
                      AppTheme.space16,
                      AppTheme.space16,
                      MainShellScope.bottomClearance(
                        context,
                        additionalPadding: 44,
                      ),
                    ),
                    itemCount: venues.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: AppTheme.space12),
                    itemBuilder: (context, index) {
                      final v = venues[index];
                      final id = v['id']?.toString() ?? '';
                      final name = v['name']?.toString() ?? 'Training Venue';
                      final city = ArmSphereFormatters.formatCleanAddress([
                        v['city']?.toString(),
                      ]);
                      final province = ArmSphereFormatters.formatCleanAddress([
                        v['province']?.toString(),
                      ]);
                      final addressLine =
                          ArmSphereFormatters.formatPublicLocation(
                        address: v['address']?.toString(),
                        city: city,
                        province: province,
                        fallback: '',
                      );
                      final tableCount =
                          ((v['tableCount'] ?? v['tablesCount']) as num?)
                              ?.toInt();
                      final verificationStatus =
                          (v['verificationStatus']?.toString() ??
                                  (v['isVerified'] == true
                                      ? 'VERIFIED'
                                      : 'PENDING'))
                              .toUpperCase();
                      final isVerified =
                          verificationStatus == 'VERIFIED' ||
                          v['isVerified'] == true;

                      return RepaintBoundary(
                        child: ForgedSurfaceCard(
                          padding: const EdgeInsets.all(AppTheme.space16),
                          edgeAccentColor: isVerified
                              ? tokens.combatSteelBlue
                              : tokens.semanticAmber,
                          onTap: id.isEmpty
                              ? null
                              : () => context.push('/venues/$id'),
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
                                    color: isVerified
                                        ? tokens.combatSteelBlue
                                            .withValues(alpha: 0.65)
                                        : tokens.cardBorder,
                                    width: 1.0,
                                  ),
                                ),
                                child: Center(
                                  child: Icon(
                                    Icons.storefront_rounded,
                                    color: isVerified
                                        ? tokens.combatSteelBlue
                                        : tokens.textSecondary,
                                    size: 21,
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
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: tokens.textPure,
                                      ),
                                    ),
                                    if (addressLine.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Icon(
                                            Icons.place_outlined,
                                            size: 13,
                                            color: tokens.textMuted,
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              addressLine,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: tokens.textSecondary,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                    const SizedBox(height: AppTheme.space8),
                                    Wrap(
                                      spacing: AppTheme.space6,
                                      runSpacing: 4,
                                      children: [
                                        if (isVerified)
                                          const StatusChip(
                                            label: 'CERTIFIED TABLES',
                                            type: StatusType.success,
                                          )
                                        else
                                          const StatusChip(
                                            label: 'PENDING VERIFICATION',
                                            type: StatusType.warning,
                                          ),
                                        if (tableCount != null &&
                                            tableCount > 0)
                                          StatusChip(
                                            label: ArmSphereFormatters
                                                    .formatProTables(tableCount)
                                                .toUpperCase(),
                                            type: StatusType.neutral,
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
          ),
        ],
      ),
    );
  }
}
