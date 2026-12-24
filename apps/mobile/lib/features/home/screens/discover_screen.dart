// lib/features/home/screens/discover_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/cache/mythic_swr_cache.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/discover_provider.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/providers/venue_provider.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/match_result_semantics.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/crystal_modal_sheet.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/hold_to_peek_text.dart';
import '../../../core/widgets/event_status_badge.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_swr_banner.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/organization_crest_avatar.dart';
import '../../../core/widgets/pulse_indicator.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../tournament/services/tournament_offline_store.dart';
import '../../radar/widgets/radar_entry_card.dart';
import '../widgets/discover_bounded_list.dart';

/// Canonical Pakistan provinces / regions supported by backend `/athletes/search`,
/// `/rankings/leaderboard`, `/venues`, and `/organizations` query params.
const List<String> kDiscoverRegions = <String>[
  'Punjab',
  'Sindh',
  'KPK',
  'Balochistan',
  'Islamabad',
  'AJK',
  'Gilgit-Baltistan',
];

/// Canonical weight classes supported by backend `/athletes/search` & `/rankings/leaderboard`.
/// Strictly restricted to athlete scopes — never applied to venues or federations.
const List<String> kDiscoverWeightClasses = <String>[
  '65kg',
  '75kg',
  '85kg',
  '95kg',
  '105kg',
  '105kg+',
];

/// Federation Discovery Segment Categories (MYTH-06B consolidated scope bar).
enum DiscoverCategory {
  all('ALL', Icons.grid_view_rounded, 'Complete Federation Overview'),
  tournaments('TOURNAMENTS', Icons.emoji_events_outlined, 'Sanctioned Brackets & Events'),
  athletes('ATHLETES', Icons.person_outline, 'National ELO Standings & Roster'),
  clubsAndVenues('CLUBS & VENUES', Icons.storefront_outlined, 'Verified Training Tables & Gyms'),
  announcements('ANNOUNCEMENTS', Icons.campaign_outlined, 'Official Federation Bulletins');

  final String label;
  final IconData icon;
  final String description;
  const DiscoverCategory(this.label, this.icon, this.description);

  /// Whether this category supports genuine server-backed Region (`province`) filtering.
  bool get supportsRegion =>
      this == DiscoverCategory.all ||
      this == DiscoverCategory.athletes ||
      this == DiscoverCategory.clubsAndVenues;

  /// Whether this category supports genuine server-backed Weight Class filtering.
  /// Strictly athlete-only — NEVER applied to venues, federations, or bulletins.
  bool get supportsWeightClass => this == DiscoverCategory.athletes;

  /// Whether this category supports genuine server-backed Verification filtering
  /// (`verificationStatus=VERIFIED` on `/athletes/search`).
  bool get supportsVerification => this == DiscoverCategory.athletes;

  Color resolveAccent(ArmSphereThemeTokens tokens) {
    switch (this) {
      case DiscoverCategory.all:
        return tokens.primaryAccent;
      case DiscoverCategory.tournaments:
        return tokens.combatCrimson;
      case DiscoverCategory.athletes:
        return tokens.combatSteelBlue;
      case DiscoverCategory.clubsAndVenues:
        return tokens.semanticEmerald;
      case DiscoverCategory.announcements:
        return tokens.primaryAccentLight;
    }
  }
}

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _filterScrollController = ScrollController();
  Timer? _debounceTimer;
  String _activeQuery = '';
  DiscoverCategory _selectedCategory = DiscoverCategory.all;
  int? _lastDiscoverResetEpoch;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final int? currentEpoch =
        MainShellScope.maybeOf(context)?.discoverResetEpoch;
    if (_lastDiscoverResetEpoch != null &&
        currentEpoch != null &&
        currentEpoch != _lastDiscoverResetEpoch) {
      // User switched to another bottom-nav tab and re-entered Discover:
      // reset category chip to ALL and clear transient search input while
      // preserving persisted Region/Weight/Verification filter preferences.
      _debounceTimer?.cancel();
      if (_searchController.text.isNotEmpty) {
        _searchController.clear();
      }
      _activeQuery = '';
      _selectedCategory = DiscoverCategory.all;
      if (_filterScrollController.hasClients) {
        try {
          _filterScrollController.jumpTo(0.0);
        } catch (_) {}
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          ref.read(athleteSearchQueryProvider.notifier).state = '';
          ref.read(discoverFeedProvider.notifier).refresh();
          if (_filterScrollController.hasClients) {
            _filterScrollController.jumpTo(0.0);
          }
        } catch (_) {}
      });
    }
    _lastDiscoverResetEpoch = currentEpoch;
  }

  void _onSearchChanged() {
    final text = _searchController.text.trim();
    if (text == _activeQuery) return;

    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _activeQuery = text;
      });
      ref.read(athleteSearchQueryProvider.notifier).state = text;
    });
  }

  void _clearSearch() {
    HapticFeedback.selectionClick();
    _debounceTimer?.cancel();
    _searchController.clear();
    setState(() {
      _activeQuery = '';
    });
    ref.read(athleteSearchQueryProvider.notifier).state = '';
  }

  void _selectCategory(DiscoverCategory category) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedCategory = category;
    });
  }

  void _setRegionFilter(String region) {
    HapticFeedback.selectionClick();
    final normalized = region.trim();
    final current = ref.read(discoverFilterProvider);
    ref.read(discoverFilterProvider.notifier).state =
        current.copyWith(region: normalized);
    // Sync server-side GET /venues?province=... filter with Discover region.
    final currentVenueFilter = ref.read(venueFilterProvider);
    if (currentVenueFilter.province != normalized) {
      ref.read(venueFilterProvider.notifier).state =
          currentVenueFilter.copyWith(province: normalized);
    }
  }

  void _setWeightClassFilter(String weightClass) {
    HapticFeedback.selectionClick();
    final current = ref.read(discoverFilterProvider);
    ref.read(discoverFilterProvider.notifier).state =
        current.copyWith(weightClass: weightClass.trim());
  }

  void _toggleVerifiedOnlyFilter() {
    HapticFeedback.selectionClick();
    final current = ref.read(discoverFilterProvider);
    ref.read(discoverFilterProvider.notifier).state =
        current.copyWith(verifiedOnly: !current.verifiedOnly);
  }

  void _clearAttributeFilters() {
    HapticFeedback.selectionClick();
    ref.read(discoverFilterProvider.notifier).state =
        const DiscoverFilterState();
    final currentVenueFilter = ref.read(venueFilterProvider);
    if (currentVenueFilter.province.isNotEmpty) {
      ref.read(venueFilterProvider.notifier).state =
          currentVenueFilter.copyWith(province: '');
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _filterScrollController.dispose();
    super.dispose();
  }

  Future<void> _handleRefresh() async {
    HapticFeedback.lightImpact();
    ref.invalidate(tournamentProvider);
    ref.invalidate(venueListProvider);
    ref.invalidate(allOrganizationsProvider);
    if (ref.read(discoverFilterProvider).hasAnyAthleteFilter) {
      ref.invalidate(discoverFilteredAthletesProvider);
    }
    await ref.read(discoverFeedProvider.notifier).refresh();
  }

  void _navigateFromDiscover(BuildContext context, String route) {
    if (route == '/tournaments' ||
        route == '/home' ||
        route == '/discover' ||
        route == '/athlete/profile') {
      MainShellScope.goToMainTabByPath(context, route);
      return;
    }
    context.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final discoverAsync = ref.watch(discoverFeedProvider);
    final discoverSwrMeta = ref.watch(discoverSwrMetaProvider);
    final tournamentsAsync = ref.watch(tournamentProvider);
    final venuesAsync = ref.watch(venueListProvider);
    final filterState = ref.watch(discoverFilterProvider);
    final athleteSearchResults = _activeQuery.isNotEmpty &&
            filterState.hasAnyAthleteFilter
        ? ref.watch(discoverSearchAthletesProvider(_activeQuery))
        : ref.watch(athleteSearchProvider);
    final filteredAthletesAsync =
        filterState.hasAnyAthleteFilter && _selectedCategory == DiscoverCategory.athletes
            ? ref.watch(discoverFilteredAthletesProvider)
            : null;

    final double bottomDockGap = MainShellScope.dockTopBoundary(context);
    final double bottomClearance =
        MainShellScope.dockedScrollBottomPadding(context);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stageDiscover9x16,
      backdropMode: MythicBackdropMode.ambient,
      enableEmberVignette: true,
      safeAreaTop: true,
      safeAreaBottom: false,
      resizeToAvoidBottomInset: false,
      body: TabForegroundTransition(
        tabIndex: 1,
        child: Column(
        children: [
          // Fixed Unified Top Search & Notification Bell Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
            child: _buildTopSearchAndActionBar(context, tokens),
          ),
          // Scrollable Discover Hub Body clipped cleanly above floating dock
          Expanded(
            child: CrystalVaporDissolve(
              bottomMargin: bottomDockGap,
              child: RefreshIndicator(
                color: tokens.primaryAccent,
                backgroundColor: tokens.cardSurface,
                onRefresh: _handleRefresh,
                child: CustomScrollView(
                key: const PageStorageKey<String>('discover_tab_scroll'),
                controller: MainShellScope.scrollControllerForTab(context, 1),
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: MythicSwrStatusBanner(
                      meta: discoverSwrMeta,
                      refreshingLabel: 'Updating Discover feed…',
                      errorLabel:
                          'Showing cached Discover feed · Refresh failed',
                      onRetry: _handleRefresh,
                    ),
                  ),
                  // Compact Scope / Category Filter Row (~14dp breathing room below search bar)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _buildFilterChips(context, tokens),
                    ),
                  ),
                  // Type-Aware Server Filter Row (Region / Weight / Verified)
                  if (_selectedCategory.supportsRegion ||
                      _selectedCategory.supportsWeightClass ||
                      _selectedCategory.supportsVerification)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: _buildAttributeFilterRow(
                          context,
                          tokens,
                          filterState,
                        ),
                      ),
                    ),
                  // Pinned Open Radar Entry Card
                  if (_activeQuery.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          AppTheme.space16,
                          14.0,
                          AppTheme.space16,
                          0.0,
                        ),
                        child: RadarDiscoverEntryCard(),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: _activeQuery.isEmpty ? 16.0 : 12.0,
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      AppTheme.space16,
                      0.0,
                      AppTheme.space16,
                      bottomClearance,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _activeQuery.isNotEmpty
                          ? _buildSearchResults(
                              context,
                              tokens,
                              athleteSearchResults,
                              tournamentsAsync,
                              venuesAsync,
                            )
                          : discoverAsync.when(
                              data: (feed) => _buildFeedContent(
                                context,
                                tokens,
                                feed,
                                tournamentsAsync,
                                venuesAsync,
                                filterState,
                                filteredAthletesAsync,
                              ),
                              loading: () => _buildLoadingState(),
                              error: (err, stack) => _buildErrorState(
                                tokens,
                                err,
                                _handleRefresh,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildTopSearchAndActionBar(
    BuildContext context,
    ArmSphereThemeTokens tokens,
  ) {
    final BorderRadius searchRadius = BorderRadius.circular(24);
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: tokens.denseCardSurface,
                gradient: tokens.cardGlassGradient,
                borderRadius: searchRadius,
                boxShadow: tokens.cardElevationShadows,
                border: Border.all(
                  color: _activeQuery.isNotEmpty
                      ? tokens.primaryAccent.withValues(alpha: 0.72)
                      : tokens.cardBorder,
                  width: 1.0,
                ),
              ),
              child: TextField(
                key: const ValueKey('discover_search_field'),
                controller: _searchController,
                style: TextStyle(
                  fontFamily: AppTheme.fontBody,
                  color: tokens.textPrimary,
                  fontSize: 13.5,
                ),
                decoration: InputDecoration(
                  hintText: 'Search athletes, clubs, events',
                  hintStyle: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    color: tokens.textSecondary,
                    fontSize: 13,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: tokens.primaryAccent,
                    size: 18,
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 38,
                    minHeight: 38,
                  ),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            color: tokens.textSecondary,
                            size: 16,
                          ),
                          tooltip: 'Clear search',
                          onPressed: _clearSearch,
                        )
                      : null,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 13,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Builder(
            builder: (context) {
              final notifications =
                  ref.watch(notificationProvider).valueOrNull ?? const [];
              final hasUnread = notifications.any(
                (n) => n['isRead'] != true && n['read'] != true,
              );
              return _buildTopCircleActionButton(
                tokens: tokens,
                icon: Icons.notifications_outlined,
                tooltip: 'Notifications',
                showCrimsonDot: hasUnread,
                onTap: () => context.push('/notifications'),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTopCircleActionButton({
    required ArmSphereThemeTokens tokens,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool showCrimsonDot = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: TactilePressWrapper(
        onTap: onTap,
        semanticLabel: tooltip,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: tokens.denseCardSurface,
            shape: BoxShape.circle,
            boxShadow: tokens.cardElevationShadows,
            border: Border.all(
              color: tokens.cardBorder,
              width: 1.0,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                icon,
                size: 19,
                color: tokens.textPrimary,
              ),
              if (showCrimsonDot)
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: tokens.combatCrimson,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: tokens.canvas,
                        width: 1.2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChips(
    BuildContext context,
    ArmSphereThemeTokens tokens,
  ) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        controller: _filterScrollController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.space16),
        itemCount: DiscoverCategory.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: AppTheme.space8),
        itemBuilder: (context, index) {
          final category = DiscoverCategory.values[index];
          final isSelected = _selectedCategory == category;
          final accent = category.resolveAccent(tokens);
          final chipRadius = BorderRadius.circular(AppTheme.radiusSmall);

          return InkWell(
            key: ValueKey<String>('discover_category_${category.name}'),
            onTap: () => _selectCategory(category),
            borderRadius: chipRadius,
            child: AnimatedContainer(
              duration: ReducedMotion.duration(
                context,
                const Duration(milliseconds: 150),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: 12.0,
                vertical: 5.0,
              ),
              decoration: BoxDecoration(
                color: isSelected
                    ? Color.alphaBlend(
                        accent.withValues(alpha: tokens.isLight ? 0.14 : 0.22),
                        tokens.denseCardSurface,
                      )
                    : tokens.denseCardSurface,
                borderRadius: chipRadius,
                border: Border.all(
                  color: isSelected ? accent : tokens.cardBorder,
                  width: isSelected ? 1.25 : 1.0,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    category.icon,
                    size: 13,
                    color: isSelected ? accent : tokens.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    category.label,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w600,
                      fontSize: 11,
                      color: isSelected ? tokens.textPure : tokens.textPrimary,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Type-aware secondary filter strip exposing ONLY backend-supported filters
  /// for the active category:
  /// - Region (`province`): ALL, ATHLETES, CLUBS & VENUES
  /// - Weight (`weightClass`): ATHLETES ONLY (never venues/federations)
  /// - Verified (`verificationStatus=VERIFIED`): ATHLETES ONLY
  Widget _buildAttributeFilterRow(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    DiscoverFilterState filter,
  ) {
    final bool showRegion = _selectedCategory.supportsRegion;
    final bool showWeight = _selectedCategory.supportsWeightClass;
    final bool showVerified = _selectedCategory.supportsVerification;

    final bool hasRelevantActiveFilter = (showRegion && filter.hasRegion) ||
        (showWeight && filter.hasWeightClass) ||
        (showVerified && filter.verifiedOnly);

    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.space16),
        children: [
          if (showRegion)
            _DiscoverAttributePill(
              key: const ValueKey<String>('discover_filter_region'),
              icon: Icons.public_rounded,
              label: filter.hasRegion ? 'Region: ${filter.region}' : 'Region',
              isActive: filter.hasRegion,
              accentColor: tokens.primaryAccent,
              onTap: () => _showRegionPickerSheet(context, tokens, filter.region),
            ),
          if (showWeight) ...[
            const SizedBox(width: 8),
            _DiscoverAttributePill(
              key: const ValueKey<String>('discover_filter_weight'),
              icon: Icons.fitness_center_rounded,
              label: filter.hasWeightClass
                  ? 'Weight: ${filter.weightClass}'
                  : 'Weight Class',
              isActive: filter.hasWeightClass,
              accentColor: tokens.combatSteelBlue,
              onTap: () =>
                  _showWeightPickerSheet(context, tokens, filter.weightClass),
            ),
          ],
          if (showVerified) ...[
            const SizedBox(width: 8),
            _DiscoverAttributePill(
              key: const ValueKey<String>('discover_filter_verified'),
              icon: Icons.verified_rounded,
              label: 'Verified Only',
              isActive: filter.verifiedOnly,
              accentColor: tokens.semanticEmerald,
              onTap: _toggleVerifiedOnlyFilter,
            ),
          ],
          if (hasRelevantActiveFilter) ...[
            const SizedBox(width: 8),
            _DiscoverAttributePill(
              key: const ValueKey<String>('discover_filter_reset'),
              icon: Icons.close_rounded,
              label: 'Reset',
              isActive: false,
              accentColor: tokens.combatCrimson,
              onTap: _clearAttributeFilters,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showRegionPickerSheet(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    String currentRegion,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: tokens.modalSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(
            top: BorderSide(color: tokens.cardBorder, width: 1.0),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.paddingOf(ctx).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.cardBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'FILTER BY REGION',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: tokens.textPure,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Uses server-side province filtering across athletes and venues.',
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                fontSize: 12,
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _SheetOptionChip(
                  label: 'All Regions',
                  selected: currentRegion.isEmpty,
                  accentColor: tokens.primaryAccent,
                  onTap: () {
                    _setRegionFilter('');
                    Navigator.of(ctx).pop();
                  },
                ),
                ...kDiscoverRegions.map(
                  (region) => _SheetOptionChip(
                    label: region,
                    selected: currentRegion == region,
                    accentColor: tokens.primaryAccent,
                    onTap: () {
                      _setRegionFilter(region);
                      Navigator.of(ctx).pop();
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showWeightPickerSheet(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    String currentWeight,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: tokens.modalSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(
            top: BorderSide(color: tokens.cardBorder, width: 1.0),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.paddingOf(ctx).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.cardBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'FILTER BY WEIGHT CLASS',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: tokens.textPure,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Applied strictly to athlete rosters via server query.',
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                fontSize: 12,
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _SheetOptionChip(
                  label: 'All Weights',
                  selected: currentWeight.isEmpty,
                  accentColor: tokens.combatSteelBlue,
                  onTap: () {
                    _setWeightClassFilter('');
                    Navigator.of(ctx).pop();
                  },
                ),
                ...kDiscoverWeightClasses.map(
                  (weight) => _SheetOptionChip(
                    label: weight,
                    selected: currentWeight == weight,
                    accentColor: tokens.combatSteelBlue,
                    onTap: () {
                      _setWeightClassFilter(weight);
                      Navigator.of(ctx).pop();
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResults(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    AsyncValue<List<Map<String, dynamic>>> athleteSearchResults,
    AsyncValue<List<Map<String, dynamic>>> tournamentsAsync,
    AsyncValue<List<Map<String, dynamic>>> venuesAsync,
  ) {
    final query = _activeQuery.toLowerCase();

    final allTournaments = (tournamentsAsync.value ?? []).where((t) {
      final id = (t['id'] ?? '').toString();
      if (TournamentOfflineStore.isTournamentDeleted(id)) return false;
      final status = (t['status'] ?? '').toString().toUpperCase();
      return status != 'CANCELLED' && status != 'DELETED';
    }).toList();
    final matchingTournaments = allTournaments.where((t) {
      final name = (t['name'] ?? '').toString().toLowerCase();
      final location = (t['location'] ?? '').toString().toLowerCase();
      final city = (t['city'] ?? '').toString().toLowerCase();
      return name.contains(query) ||
          location.contains(query) ||
          city.contains(query);
    }).toList();

    final allVenues = venuesAsync.value ?? [];
    final matchingVenues = allVenues.where((v) {
      final name = (v['name'] ?? '').toString().toLowerCase();
      final city = (v['city'] ?? '').toString().toLowerCase();
      final address = (v['address'] ?? '').toString().toLowerCase();
      return name.contains(query) ||
          city.contains(query) ||
          address.contains(query);
    }).toList();

    return athleteSearchResults.when(
      data: (athletes) {
        final totalResults =
            athletes.length + matchingTournaments.length + matchingVenues.length;

        if (totalResults == 0) {
          return _FramedDirectorySection(
            title: 'Search Directory',
            icon: Icons.search_off_outlined,
            accentColor: tokens.combatCrimson,
            actionLabel: 'Clear Search',
            onActionTap: _clearSearch,
            child: _CompactEmptyBanner(
              icon: Icons.search_off_outlined,
              accentColor: tokens.combatCrimson,
              title: 'No matches for "$_activeQuery"',
              actionLabel: 'Reset',
              onAction: _clearSearch,
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ForgedSurfaceCard(
              margin: const EdgeInsets.only(bottom: AppTheme.space16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              borderRadius: AppTheme.radiusMedium,
              child: Row(
                children: [
                  Icon(
                    Icons.manage_search_rounded,
                    color: tokens.primaryAccent,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Found $totalResults result${totalResults == 1 ? '' : 's'} for "$_activeQuery"',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: _clearSearch,
                    child: Text(
                      'Clear',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: tokens.combatCrimson,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (athletes.isNotEmpty) ...[
              _FramedDirectorySection(
                title: 'Matching Athletes',
                icon: Icons.person_outline,
                accentColor: tokens.primaryAccent,
                child: DiscoverBoundedSectionList(
                  sectionKey: 'search_athletes',
                  itemCount: athletes.length,
                  maxVisibleItems: 3,
                  estimatedItemHeight: 68.0,
                  accentColor: tokens.primaryAccent,
                  itemBuilder: (ctx, idx) => _buildAthleteSearchCard(
                    ctx,
                    tokens,
                    athletes[idx],
                    isLast: true,
                  ),
                ),
              ),
              const SizedBox(height: AppTheme.space16),
            ],
            if (matchingTournaments.isNotEmpty) ...[
              _FramedDirectorySection(
                title: 'Matching Tournaments',
                icon: Icons.emoji_events_outlined,
                accentColor: tokens.combatCrimson,
                child: DiscoverBoundedSectionList(
                  sectionKey: 'search_tournaments',
                  itemCount: matchingTournaments.length,
                  maxVisibleItems: 3,
                  estimatedItemHeight: 72.0,
                  accentColor: tokens.combatCrimson,
                  itemBuilder: (ctx, idx) => _buildTournamentCard(
                    ctx,
                    tokens,
                    matchingTournaments[idx],
                    isLast: true,
                  ),
                ),
              ),
              const SizedBox(height: AppTheme.space16),
            ],
            if (matchingVenues.isNotEmpty) ...[
              _FramedDirectorySection(
                title: 'Matching Venues & Gyms',
                icon: Icons.storefront_outlined,
                accentColor: tokens.semanticEmerald,
                child: DiscoverBoundedSectionList(
                  sectionKey: 'search_venues',
                  itemCount: matchingVenues.length,
                  maxVisibleItems: 3,
                  estimatedItemHeight: 70.0,
                  accentColor: tokens.semanticEmerald,
                  itemBuilder: (ctx, idx) => _buildVenueCard(
                    ctx,
                    tokens,
                    matchingVenues[idx],
                    isLast: true,
                  ),
                ),
              ),
            ],
          ],
        );
      },
      loading: () => _buildLoadingState(),
      error: (err, _) => _FramedDirectorySection(
        title: 'Search Unavailable',
        icon: Icons.error_outline,
        accentColor: tokens.combatCrimson,
        actionLabel: 'Retry',
        onActionTap: () {
          ref.invalidate(athleteSearchProvider);
          ref.invalidate(discoverSearchAthletesProvider(_activeQuery));
        },
        child: _CompactEmptyBanner(
          icon: Icons.wifi_off_rounded,
          accentColor: tokens.combatCrimson,
          title: 'Could not complete search right now',
          actionLabel: 'Clear',
          onAction: _clearSearch,
        ),
      ),
    );
  }

  Widget _buildAthleteSearchCard(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    Map<String, dynamic> athlete, {
    bool isLast = false,
  }) {
    final id = athlete['id'] ?? athlete['athleteId'];
    final name = athlete['displayName'] ?? athlete['fullName'] ?? 'Athlete';
    final elo =
        athlete['eloRating'] ?? athlete['rightArmElo'] ?? athlete['rating'];
    final division = athlete['division'] ?? athlete['weightClass'];
    final province = athlete['province']?.toString().trim();
    final club = athlete['clubName'] ?? athlete['club'];
    final isVerified =
        (athlete['verificationStatus'] ?? '').toString().toUpperCase() ==
                'VERIFIED' ||
            athlete['isVerified'] == true;
    final metaParts = [division, province, club]
        .where((e) => e != null && e.toString().trim().isNotEmpty)
        .map((e) => e.toString().trim())
        .toList();

    return ForgedSurfaceCard(
      personality: CardPersonality.arenaTile,
      margin: EdgeInsets.only(bottom: isLast ? 0 : 8),
      borderRadius: AppTheme.radiusMedium,
      onTap: () {
        if (id != null) context.push('/athlete/$id');
      },
      semanticLabel: 'View profile of $name',
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          MythicFighterAvatar(
            imageUrl: (athlete['avatarUrl'] ??
                    athlete['profilePhoto'] ??
                    athlete['profileImageUrl'] ??
                    athlete['photoUrl'])
                ?.toString(),
            initial: name.toString(),
            size: 38,
            ringState: resolveAvatarRingState(
              profileMap: athlete,
              isVerifiedAthlete: isVerified ? true : null,
            ),
            semanticLabel: 'Avatar for $name',
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: StaticSafeNameText(
                        name.toString(),
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (isVerified) ...[
                      const SizedBox(width: 5),
                      Icon(
                        Icons.verified_rounded,
                        size: 14,
                        color: tokens.semanticEmerald,
                      ),
                    ],
                  ],
                ),
                if (metaParts.isNotEmpty)
                  Text(
                    metaParts.join(' • '),
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      color: tokens.textSecondary,
                      fontSize: 11.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (elo != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.canvas,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: tokens.combatSteelBlue.withValues(alpha: 0.5),
                ),
              ),
              child: TabularMetricText(
                '$elo ELO',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  color: tokens.combatSteelBlue,
                ),
              ),
            ),
          ],
          const SizedBox(width: 6),
          Icon(Icons.chevron_right, color: tokens.textMuted, size: 18),
        ],
      ),
    );
  }

  Widget _buildFeedContent(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    dynamic feed,
    AsyncValue<List<Map<String, dynamic>>> tournamentsAsync,
    AsyncValue<List<Map<String, dynamic>>> venuesAsync,
    DiscoverFilterState filterState,
    AsyncValue<List<Map<String, dynamic>>>? filteredAthletesAsync,
  ) {
    final liveMatches = (feed['liveMatches'] as List?) ?? [];
    final announcements = (feed['announcements'] as List?) ?? [];
    final topAthletes = (feed['topAthletes'] as List?) ?? [];
    final recentMatches = (feed['recentCompletedMatches'] as List?) ?? [];

    final feedTournaments = (feed['upcomingTournaments'] as List?) ?? [];
    final providerTournaments = tournamentsAsync.value ?? [];
    final rawTournaments =
        feedTournaments.isNotEmpty ? feedTournaments : providerTournaments;
    final tournaments = rawTournaments.where((t) {
      if (t is! Map) return false;
      final id = (t['id'] ?? '').toString();
      if (TournamentOfflineStore.isTournamentDeleted(id)) return false;
      final status = (t['status'] ?? '').toString().toUpperCase();
      return status != 'CANCELLED' && status != 'DELETED';
    }).toList();

    final venues = venuesAsync.value ?? [];
    final verifiedVenuesFirst = <Map<String, dynamic>>[
      ...venues.where((v) =>
          v['isVerified'] == true ||
          (v['verificationStatus'] ?? '').toString().toUpperCase() ==
              'VERIFIED'),
      ...venues.where((v) =>
          v['isVerified'] != true &&
          (v['verificationStatus'] ?? '').toString().toUpperCase() !=
              'VERIFIED'),
    ];

    switch (_selectedCategory) {
      case DiscoverCategory.tournaments:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (liveMatches.isNotEmpty) ...[
              _buildLiveMatchesSection(context, tokens, liveMatches),
              const SizedBox(height: AppTheme.space16),
            ],
            _buildUpcomingTournamentsSection(
              context,
              tokens,
              tournaments,
              showAll: true,
            ),
            if (recentMatches.isNotEmpty) ...[
              const SizedBox(height: AppTheme.space16),
              _buildRecentMatchesSection(context, tokens, recentMatches),
            ],
          ],
        );

      case DiscoverCategory.athletes:
        if (filterState.hasAnyAthleteFilter && filteredAthletesAsync != null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildFilteredAthletesSection(
                context,
                tokens,
                filterState,
                filteredAthletesAsync,
              ),
              if (recentMatches.isNotEmpty) ...[
                const SizedBox(height: AppTheme.space16),
                _buildRecentMatchesSection(context, tokens, recentMatches),
              ],
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildTopAthletesSection(
              context,
              tokens,
              topAthletes,
              showAll: true,
            ),
            if (recentMatches.isNotEmpty) ...[
              const SizedBox(height: AppTheme.space16),
              _buildRecentMatchesSection(context, tokens, recentMatches),
            ],
          ],
        );

      case DiscoverCategory.clubsAndVenues:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildVenuesSection(
              context,
              tokens,
              verifiedVenuesFirst,
              showAll: true,
              regionLabel: filterState.hasRegion ? filterState.region : null,
            ),
          ],
        );

      case DiscoverCategory.announcements:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildAnnouncementsSection(
              context,
              tokens,
              announcements,
              showAll: true,
            ),
          ],
        );

      case DiscoverCategory.all:
        final orgs = ref.watch(allOrganizationsProvider).valueOrNull ?? const [];
        final filteredOrgs = filterState.hasRegion
            ? orgs.where((o) {
                final prov = (o['province'] ?? o['region'] ?? '')
                    .toString()
                    .trim()
                    .toLowerCase();
                return prov.isEmpty ||
                    prov == filterState.region.toLowerCase();
              }).toList()
            : orgs;

        final hasAnyCuratedSection = filteredOrgs.isNotEmpty ||
            liveMatches.isNotEmpty ||
            topAthletes.isNotEmpty ||
            verifiedVenuesFirst.isNotEmpty ||
            tournaments.isNotEmpty ||
            announcements.isNotEmpty ||
            recentMatches.isNotEmpty;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Fixed 2x2 Federation Directory Bento Grid (distinct destinations only)
            _buildFederationHubSection(context, tokens),

            // 2. Sanctioning Organizations & Leagues Carousel (hide when empty)
            if (filteredOrgs.isNotEmpty) ...[
              const SizedBox(height: AppTheme.space16),
              _buildOrganizationsSection(context, tokens, filteredOrgs),
            ],

            // 3. Live Sanctioned Matches (only when live tables are active)
            if (liveMatches.isNotEmpty) ...[
              const SizedBox(height: AppTheme.space16),
              _buildLiveMatchesSection(context, tokens, liveMatches),
            ],

            // 4. Curated Top Ranked Athletes (only when populated)
            if (topAthletes.isNotEmpty) ...[
              const SizedBox(height: AppTheme.space16),
              _buildTopAthletesSection(
                context,
                tokens,
                topAthletes,
                showAll: false,
              ),
            ],

            // 5. Curated Verified Venues Near You (only when populated)
            if (verifiedVenuesFirst.isNotEmpty) ...[
              const SizedBox(height: AppTheme.space16),
              _buildVenuesSection(
                context,
                tokens,
                verifiedVenuesFirst,
                showAll: false,
                regionLabel: filterState.hasRegion ? filterState.region : null,
              ),
            ],

            // 6. Curated Upcoming Tournaments (only when populated)
            if (tournaments.isNotEmpty) ...[
              const SizedBox(height: AppTheme.space16),
              _buildUpcomingTournamentsSection(
                context,
                tokens,
                tournaments,
                showAll: false,
              ),
            ],

            // 7. Federation Bulletins (only when populated)
            if (announcements.isNotEmpty) ...[
              const SizedBox(height: AppTheme.space16),
              _buildAnnouncementsSection(
                context,
                tokens,
                announcements,
                showAll: false,
              ),
            ],

            // 8. Recent Sanctioned Bouts (only when match history exists)
            if (recentMatches.isNotEmpty) ...[
              const SizedBox(height: AppTheme.space16),
              _buildRecentMatchesSection(context, tokens, recentMatches),
            ],

            // Accurate empty state when no curated content exists
            if (!hasAnyCuratedSection) ...[
              const SizedBox(height: AppTheme.space16),
              _FramedDirectorySection(
                title: 'Federation Activity',
                icon: Icons.explore_outlined,
                accentColor: tokens.primaryAccent,
                actionLabel: filterState.hasRegion ? 'Reset' : 'Refresh',
                onActionTap: filterState.hasRegion
                    ? _clearAttributeFilters
                    : _handleRefresh,
                child: _CompactEmptyBanner(
                  icon: Icons.explore_outlined,
                  accentColor: tokens.primaryAccent,
                  title: filterState.hasRegion
                      ? 'No directory activity in ${filterState.region} yet'
                      : 'No federation activity in this view yet',
                  actionLabel: filterState.hasRegion ? 'All Regions' : 'Refresh',
                  onAction: filterState.hasRegion
                      ? _clearAttributeFilters
                      : _handleRefresh,
                ),
              ),
            ],
          ],
        );
    }
  }

  Widget _buildFilteredAthletesSection(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    DiscoverFilterState filter,
    AsyncValue<List<Map<String, dynamic>>> filteredAthletesAsync,
  ) {
    final activeLabels = <String>[
      if (filter.hasRegion) filter.region,
      if (filter.hasWeightClass) filter.weightClass,
      if (filter.verifiedOnly) 'Verified',
    ];
    final heading = activeLabels.isEmpty
        ? 'Filtered Athletes'
        : 'Athletes · ${activeLabels.join(' · ')}';

    return _FramedDirectorySection(
      title: heading,
      icon: Icons.filter_list_rounded,
      accentColor: tokens.combatSteelBlue,
      actionLabel: 'Full Rankings',
      onActionTap: () => context.push('/rankings'),
      child: filteredAthletesAsync.when(
        loading: () => Column(
          children: List.generate(
            3,
            (_) => const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: SkeletonPlaceholder(height: 64),
            ),
          ),
        ),
        error: (_, __) => _CompactEmptyBanner(
          icon: Icons.error_outline,
          accentColor: tokens.combatCrimson,
          title: 'Could not load filtered athletes',
          actionLabel: 'Retry',
          onAction: () => ref.invalidate(discoverFilteredAthletesProvider),
        ),
        data: (athletes) {
          if (athletes.isEmpty) {
            return _CompactEmptyBanner(
              icon: Icons.person_search_outlined,
              accentColor: tokens.combatSteelBlue,
              title: 'No athletes match active filters',
              actionLabel: 'Reset',
              onAction: _clearAttributeFilters,
            );
          }
          return DiscoverBoundedSectionList(
            sectionKey: 'filtered_athletes',
            itemCount: athletes.length,
            maxVisibleItems: 3,
            estimatedItemHeight: 68.0,
            accentColor: tokens.combatSteelBlue,
            itemBuilder: (ctx, idx) => _buildAthleteSearchCard(
              ctx,
              tokens,
              athletes[idx],
              isLast: true,
            ),
          );
        },
      ),
    );
  }

  /// Sanctioning Organizations & Leagues Carousel Section
  Widget _buildOrganizationsSection(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    List<Map<String, dynamic>> orgs,
  ) {
    return _FramedDirectorySection(
      title: 'Federations & Leagues',
      icon: Icons.shield_outlined,
      accentColor: tokens.primaryAccent,
      actionLabel: 'View All',
      onActionTap: () {
        HapticFeedback.selectionClick();
        context.push('/organizations');
      },
      child: SizedBox(
        height: 146,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: orgs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (context, index) {
            final org = orgs[index];
            final id = (org['id'] ?? '').toString();
            final name = ArmSphereFormatters.formatOrganizationName(
              org['name']?.toString(),
              fallback: 'Organization',
            );
            final country = (org['country'] ?? 'PK').toString();
            final city = (org['city'] ?? '').toString();
            final locationMeta = [city, country]
                .where((p) => p.trim().isNotEmpty)
                .join(' • ');
            final activeCount =
                (org['activeEventsCount'] as num?)?.toInt() ?? 0;

            return SizedBox(
              width: 244,
              child: ForgedSurfaceCard(
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.push('/organizations/$id');
                },
                borderColor: tokens.primaryAccent.withValues(alpha: 0.42),
                borderRadius: AppTheme.radiusMedium,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        OrganizationCrestAvatar(
                          logoUrl: org['logoUrl']?.toString(),
                          organizationName: name,
                          abbreviation: (org['abbreviation'] ?? org['shortCode'])?.toString(),
                          size: 36,
                          borderColor: tokens.primaryAccent.withValues(alpha: 0.65),
                          borderWidth: 1.25,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: StaticSafeNameText(
                                      name,
                                      maxLines: 2,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.verified_rounded,
                                    color: tokens.primaryAccent,
                                    size: 14,
                                  ),
                                ],
                              ),
                              if (locationMeta.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  locationMeta,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        StatusChip(
                          label: '$activeCount ACTIVE EVENTS',
                          color: tokens.semanticEmerald,
                          icon: Icons.emoji_events_outlined,
                        ),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 12,
                          color: tokens.primaryAccent,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Fixed 2x2 Bento Grid exposing distinct network destinations.
  /// Community and Events remain bottom navigation tabs, not duplicate tiles.
  Widget _buildFederationHubSection(
    BuildContext context,
    ArmSphereThemeTokens tokens,
  ) {
    final hubItems = [
      _HubItem(
        title: 'Training Venues',
        subtitle: 'Verified clubs & tables',
        icon: Icons.storefront_outlined,
        color: tokens.combatSteelBlue,
        route: '/venues',
        bgAsset: ArmSphereAssets.resolveSemanticAsset(
          ArmSphereAssets.semanticDiscoverHubVenuesTile,
        ),
        bgAlignment: const Alignment(0.35, 0.0),
      ),
      _HubItem(
        title: 'Pickup Meetups',
        subtitle: 'Sparring & roll calls',
        icon: Icons.handshake_outlined,
        color: tokens.semanticEmerald,
        route: '/informal-events',
        bgAsset: ArmSphereAssets.resolveSemanticAsset(
          ArmSphereAssets.semanticDiscoverHubPickupMeetupsTile,
        ),
        bgAlignment: const Alignment(0.30, -0.15),
      ),
      _HubItem(
        title: 'Federations',
        subtitle: 'Sanctioning bodies & leagues',
        icon: Icons.shield_outlined,
        color: tokens.primaryAccent,
        route: '/organizations',
        bgAsset: ArmSphereAssets.resolveSemanticAsset(
          ArmSphereAssets.semanticDiscoverHubCommunityFeedTile,
        ),
        bgAlignment: const Alignment(0.30, -0.15),
      ),
      _HubItem(
        title: 'ELO Rankings',
        subtitle: 'National leaderboards',
        icon: Icons.leaderboard_outlined,
        color: tokens.semanticAmber,
        route: '/rankings',
        bgAsset: ArmSphereAssets.resolveSemanticAsset(
          ArmSphereAssets.semanticDiscoverHubEloRankingsTile,
        ),
        bgAlignment: const Alignment(0.35, -0.10),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, right: 2, bottom: 10),
          child: Text(
            'Federation Directory',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: tokens.textPrimary,
              letterSpacing: 0.2,
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _buildBentoPortalTile(context, tokens, hubItems[0]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildBentoPortalTile(context, tokens, hubItems[1]),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _buildBentoPortalTile(context, tokens, hubItems[2]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildBentoPortalTile(context, tokens, hubItems[3]),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBentoPortalTile(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    _HubItem item,
  ) {
    return TactilePressWrapper(
      onTap: () => _navigateFromDiscover(context, item.route),
      semanticLabel: item.title,
      child: Container(
        height: 126,
        decoration: BoxDecoration(
          color: tokens.denseCardSurface,
          borderRadius: BorderRadius.circular(16),
          boxShadow: tokens.cardElevationShadows,
          border: Border.all(
            color: tokens.cardBorder,
            width: 1.0,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(15),
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ArmSphereImage(
                        assetPath: item.bgAsset,
                        fit: BoxFit.cover,
                        alignment: item.bgAlignment,
                        excludeFromSemantics: true,
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.0, 0.44, 0.78, 1.0],
                            colors: [
                              Color(0x1F070504),
                              Color(0x6E070504),
                              Color(0xCC070504),
                              Color(0xEB070504),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        tokens.cardTopHairline.withValues(alpha: 0.0),
                        tokens.cardTopHairline,
                        tokens.cardTopHairline.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Text(
                  item.title,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: Color(0xFFFFFFFF),
                    letterSpacing: -0.1,
                    shadows: [
                      Shadow(
                        color: Color(0xCC000000),
                        blurRadius: 6,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveMatchesSection(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    List<dynamic> liveMatches,
  ) {
    return _FramedDirectorySection(
      title: 'Live Matches',
      icon: Icons.sensors_rounded,
      accentColor: tokens.combatCrimson,
      leadingBadge: const PulseIndicator(),
      child: DiscoverBoundedSectionList(
        sectionKey: 'live_matches',
        itemCount: liveMatches.length,
        maxVisibleItems: 3,
        estimatedItemHeight: 88.0,
        accentColor: tokens.combatCrimson,
        itemBuilder: (ctx, idx) {
          final match = liveMatches[idx] as Map<String, dynamic>;
          final matchId = match['id'];
          final status = match['status'] ?? 'LIVE';
          final rawA = (match['athleteAName'] ??
                  match['challengerName'] ??
                  match['athlete1Name'] ??
                  '')
              .toString()
              .trim();
          final rawB = (match['athleteBName'] ??
                  match['opponentName'] ??
                  match['athlete2Name'] ??
                  '')
              .toString()
              .trim();
          final athleteA = rawA.isNotEmpty ? rawA : 'Challenger';
          final athleteB = rawB.isNotEmpty ? rawB : 'Opponent';
          final scoreA = match['scoreA'] ?? 0;
          final scoreB = match['scoreB'] ?? 0;
          final tableNumber = match['tableNumber'] ?? match['tableName'];

          return ForgedSurfaceCard(
            margin: EdgeInsets.zero,
            borderRadius: AppTheme.radiusMedium,
            onTap: () {
              if (matchId != null) {
                ctx.push('/matches/$matchId/live', extra: match);
              }
            },
            semanticLabel:
                'Live match: $athleteA versus $athleteB, score $scoreA to $scoreB',
            borderColor: tokens.combatCrimson.withValues(alpha: 0.45),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    StatusChip.live(label: status.toString()),
                    if (tableNumber != null)
                      Text(
                        'Table $tableNumber',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          color: tokens.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: StaticSafeNameText(
                        athleteA,
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          color: tokens.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSmall),
                        border: Border.all(color: tokens.cardBorder, width: 1),
                      ),
                      child: TabularMetricText(
                        '$scoreA - $scoreB',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          color: tokens.primaryAccent,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Expanded(
                      child: StaticSafeNameText(
                        athleteB,
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          color: tokens.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Bulletins section preserving confirmed shortcut mapping:
  /// - In `ALL` (`showAll: false`): `Bulletins -> View All` switches in-place to
  ///   `DiscoverCategory.announcements`, revealing `Notifications >`.
  /// - In `ANNOUNCEMENTS` (`showAll: true`): exposes `Notifications >` shortcut
  ///   to `/notifications` plus direct link to `/announcements`.
  Widget _buildAnnouncementsSection(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    List<dynamic> announcements, {
    required bool showAll,
  }) {
    return _FramedDirectorySection(
      title: 'Bulletins',
      icon: Icons.campaign_outlined,
      accentColor: tokens.primaryAccent,
      actionLabel: showAll ? 'Notifications' : 'View All',
      actionKey: showAll
          ? const ValueKey<String>('discover_bulletins_notifications_action')
          : const ValueKey<String>('discover_bulletins_view_all_action'),
      onActionTap: () {
        if (showAll) {
          context.push('/notifications');
        } else {
          _selectCategory(DiscoverCategory.announcements);
        }
      },
      child: announcements.isEmpty
          ? _CompactEmptyBanner(
              icon: Icons.campaign_outlined,
              accentColor: tokens.primaryAccent,
              title: 'No federation bulletins yet',
              actionLabel: 'All Bulletins',
              onAction: () => context.push('/announcements'),
            )
          : DiscoverBoundedSectionList(
              sectionKey: 'announcements',
              itemCount: announcements.length,
              maxVisibleItems: showAll ? 6 : 3,
              estimatedItemHeight: showAll ? 120.0 : 88.0,
              accentColor: tokens.primaryAccent,
              footer: showAll
                  ? Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => context.push('/announcements'),
                          icon: Icon(
                            Icons.article_outlined,
                            size: 15,
                            color: tokens.primaryAccent,
                          ),
                          label: Text(
                            'Full Bulletin Archive',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: tokens.primaryAccent,
                            ),
                          ),
                        ),
                      ),
                    )
                  : null,
              itemBuilder: (ctx, idx) {
                final ann = announcements[idx] as Map<String, dynamic>;
                final isPinned = ann['isPinned'] == true;
                final title = ann['title'] ?? 'Announcement';
                final body = ann['body'] ?? '';

                return ForgedSurfaceCard(
                  margin: EdgeInsets.zero,
                  borderRadius: AppTheme.radiusMedium,
                  onTap: () =>
                      _showAnnouncementDetailModal(ctx, tokens, ann),
                  semanticLabel: 'Bulletin: $title',
                  borderColor: isPinned
                      ? tokens.primaryAccent.withValues(alpha: 0.45)
                      : tokens.cardBorder,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isPinned
                                ? Icons.push_pin
                                : Icons.campaign_outlined,
                            color: isPinned
                                ? tokens.primaryAccent
                                : tokens.combatCrimson,
                            size: 15,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: StaticSafeNameText(
                              title.toString(),
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          if (isPinned)
                            const StatusChip.warning(label: 'PINNED'),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        body.toString(),
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          color: tokens.textSecondary,
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                        maxLines: showAll ? 5 : 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  void _showAnnouncementDetailModal(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    Map<String, dynamic> ann,
  ) {
    final title = ann['title'] ?? 'Federation Bulletin';
    final body = ann['body'] ?? '';
    final isPinned = ann['isPinned'] == true;

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CrystalModalSheet(
        title: title.toString(),
        headerIcon: isPinned ? Icons.push_pin_rounded : Icons.campaign_outlined,
        primaryActionLabel: 'Close Bulletin',
        onPrimaryAction: () => Navigator.of(ctx).pop(),
        child: Text(
          body.toString(),
          style: TextStyle(
            fontFamily: AppTheme.fontBody,
            color: tokens.textSecondary,
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _buildUpcomingTournamentsSection(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    List<dynamic> tournaments, {
    required bool showAll,
  }) {
    return _FramedDirectorySection(
      title: 'Tournaments',
      icon: Icons.emoji_events_outlined,
      accentColor: tokens.combatCrimson,
      actionLabel: 'All Events',
      actionKey: const ValueKey<String>('discover_tournaments_all_events_action'),
      onActionTap: () => _navigateFromDiscover(context, '/tournaments'),
      child: tournaments.isEmpty
          ? _CompactEmptyBanner(
              icon: Icons.emoji_events_outlined,
              accentColor: tokens.primaryAccent,
              title: 'No upcoming tournaments',
              actionLabel: 'All Events',
              onAction: () => _navigateFromDiscover(context, '/tournaments'),
            )
          : DiscoverBoundedSectionList(
              sectionKey: 'tournaments',
              itemCount: tournaments.length,
              maxVisibleItems: 3,
              estimatedItemHeight: 72.0,
              accentColor: tokens.combatCrimson,
              itemBuilder: (ctx, idx) => _buildTournamentCard(
                ctx,
                tokens,
                tournaments[idx] as Map<String, dynamic>,
                isLast: true,
              ),
            ),
    );
  }

  Widget _buildTournamentCard(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    Map<String, dynamic> tournament, {
    bool isLast = false,
  }) {
    final id = tournament['id'];
    final name = tournament['name'] ?? 'Tournament';
    final status = tournament['status'] ?? 'UPCOMING';
    final location = ArmSphereFormatters.formatPublicLocation(
      venueName: (tournament['venue'] ?? tournament['location'])?.toString(),
      city: tournament['city']?.toString(),
      province: tournament['province']?.toString(),
      fallback: 'Pakistan',
    );
    final startDate = tournament['startDate'] != null
        ? tournament['startDate'].toString().split('T').first
        : null;

    return ForgedSurfaceCard(
      personality: CardPersonality.media,
      margin: EdgeInsets.only(bottom: isLast ? 0 : 8),
      borderRadius: AppTheme.radiusMedium,
      onTap: () {
        if (id != null) {
          context.push('/tournament/$id');
        } else {
          _navigateFromDiscover(context, '/tournaments');
        }
      },
      semanticLabel: 'Tournament: $name in $location',
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: tokens.primaryAccent.withValues(alpha: 0.55),
                width: 1.0,
              ),
            ),
            child: Icon(
              Icons.emoji_events_outlined,
              color: tokens.primaryAccent,
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StaticSafeNameText(
                  name.toString(),
                  maxLines: 2,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  startDate != null ? '$location • $startDate' : location,
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          EventStatusBadge(
            status: status.toString(),
            compact: true,
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right, color: tokens.textMuted, size: 18),
        ],
      ),
    );
  }

  Widget _buildVenuesSection(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    List<Map<String, dynamic>> venues, {
    required bool showAll,
    String? regionLabel,
  }) {
    final title = regionLabel != null && regionLabel.isNotEmpty
        ? 'Training Venues · $regionLabel'
        : 'Training Venues';

    return _FramedDirectorySection(
      title: title,
      icon: Icons.storefront_outlined,
      accentColor: tokens.combatSteelBlue,
      actionLabel: 'Directory',
      actionKey: const ValueKey<String>('discover_venues_directory_action'),
      onActionTap: () => _navigateFromDiscover(context, '/venues'),
      child: venues.isEmpty
          ? _CompactEmptyBanner(
              icon: Icons.storefront_outlined,
              accentColor: tokens.combatSteelBlue,
              title: regionLabel != null && regionLabel.isNotEmpty
                  ? 'No venues listed in $regionLabel yet'
                  : 'No venues listed yet',
              actionLabel:
                  regionLabel != null && regionLabel.isNotEmpty
                      ? 'All Regions'
                      : 'Directory',
              onAction: regionLabel != null && regionLabel.isNotEmpty
                  ? _clearAttributeFilters
                  : () => _navigateFromDiscover(context, '/venues'),
            )
          : DiscoverBoundedSectionList(
              sectionKey: 'venues',
              itemCount: venues.length,
              maxVisibleItems: showAll ? 6 : 3,
              estimatedItemHeight: 70.0,
              accentColor: tokens.combatSteelBlue,
              itemBuilder: (ctx, idx) => _buildVenueCard(
                ctx,
                tokens,
                venues[idx],
                isLast: true,
              ),
            ),
    );
  }

  Widget _buildVenueCard(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    Map<String, dynamic> venue, {
    bool isLast = false,
  }) {
    final id = venue['id'];
    final name = venue['name'] ?? 'Training Venue';
    final location = ArmSphereFormatters.formatPublicLocation(
      city: venue['city']?.toString(),
      province: venue['province']?.toString(),
      fallback: 'Pakistan',
    );
    final rawTableCount = venue['tableCount'] ?? venue['tablesCount'];
    final int? tableCount = (rawTableCount as num?)?.toInt();
    final isVerified = venue['isVerified'] == true ||
        (venue['verificationStatus'] ?? '').toString().toUpperCase() ==
            'VERIFIED';
    final metaLine = tableCount != null && tableCount > 0
        ? '$location • $tableCount Table${tableCount == 1 ? '' : 's'}'
        : location;

    return ForgedSurfaceCard(
      personality: CardPersonality.media,
      margin: EdgeInsets.only(bottom: isLast ? 0 : 8),
      borderRadius: AppTheme.radiusMedium,
      onTap: () {
        if (id != null) {
          context.push('/venues/$id');
        } else {
          context.push('/venues');
        }
      },
      semanticLabel: 'Venue: $name in $location',
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isVerified
                    ? tokens.combatSteelBlue.withValues(alpha: 0.65)
                    : tokens.cardBorder,
                width: 1.0,
              ),
            ),
            child: Icon(
              Icons.storefront_outlined,
              color:
                  isVerified ? tokens.combatSteelBlue : tokens.textSecondary,
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: StaticSafeNameText(
                        name.toString(),
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (isVerified) ...[
                      const SizedBox(width: 5),
                      Icon(
                        Icons.verified,
                        color: tokens.combatSteelBlue,
                        size: 14,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  metaLine,
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: tokens.textMuted, size: 18),
        ],
      ),
    );
  }

  Widget _buildTopAthletesSection(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    List<dynamic> topAthletes, {
    required bool showAll,
  }) {
    return _FramedDirectorySection(
      title: 'Top Rankings',
      icon: Icons.leaderboard_outlined,
      accentColor: tokens.primaryAccent,
      actionLabel: 'Full Rankings',
      actionKey: const ValueKey<String>('discover_rankings_full_action'),
      onActionTap: () => context.push('/rankings'),
      child: topAthletes.isEmpty
          ? _CompactEmptyBanner(
              icon: Icons.leaderboard_outlined,
              accentColor: tokens.primaryAccent,
              title: 'No ranked athletes available yet',
              actionLabel: 'Standings',
              onAction: () => context.push('/rankings'),
            )
          : DiscoverBoundedSectionList(
              sectionKey: 'top_rankings',
              itemCount: topAthletes.length,
              maxVisibleItems: 3,
              estimatedItemHeight: 64.0,
              accentColor: tokens.primaryAccent,
              itemBuilder: (ctx, idx) => _buildAthleteRankingCard(
                ctx,
                tokens,
                topAthletes[idx] as Map<String, dynamic>,
                idx,
                isLast: true,
              ),
            ),
    );
  }

  Widget _buildAthleteRankingCard(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    Map<String, dynamic> athlete,
    int idx, {
    bool isLast = false,
  }) {
    final athleteId = athlete['athleteId'] ?? athlete['id'];
    final rank = athlete['rank'] ?? (idx + 1);
    final name = athlete['displayName'] ?? 'Athlete';
    final division = athlete['division'] ?? athlete['weightClass'] ?? 'Open';
    final elo = athlete['eloRating'] ?? 1200;

    return ForgedSurfaceCard(
      personality: idx == 0 ? CardPersonality.hero : CardPersonality.row,
      margin: EdgeInsets.only(bottom: isLast ? 0 : 8),
      borderRadius: 14,
      borderColor: idx == 0
          ? tokens.primaryAccent.withValues(alpha: 0.55)
          : tokens.cardBorder,
      onTap: () {
        if (athleteId != null) {
          context.push('/athlete/$athleteId');
        } else {
          context.push('/rankings');
        }
      },
      semanticLabel: 'Rank $rank: $name, $division division, $elo ELO',
      padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: idx < 3
                    ? tokens.primaryAccent.withValues(alpha: 0.55)
                    : tokens.cardBorder,
                width: 1.0,
              ),
            ),
            child: TabularMetricText(
              '#$rank',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                color: idx < 3 ? tokens.primaryAccent : tokens.textSecondary,
                fontWeight: FontWeight.bold,
                fontSize: 11,
              ),
            ),
          ),
          const SizedBox(width: 8),
          MythicFighterAvatar(
            imageUrl: (athlete['avatarUrl'] ??
                    athlete['profilePhoto'] ??
                    athlete['profileImageUrl'])
                ?.toString(),
            initial: name.toString(),
            size: 34,
            ringState: resolveAvatarRingState(profileMap: athlete),
            semanticLabel: 'Rank $rank avatar for $name',
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                HoldToPeekText(
                  name.toString(),
                  label: 'Athlete',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  division.toString().toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    color: tokens.textSecondary,
                    fontSize: 10.5,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: idx == 0
                    ? tokens.primaryAccent.withValues(alpha: 0.55)
                    : tokens.combatSteelBlue.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            child: TabularMetricText(
              '$elo ELO',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w800,
                fontSize: 10.5,
                color: idx == 0
                    ? tokens.primaryAccent
                    : tokens.combatSteelBlue,
              ),
            ),
          ),
          const SizedBox(width: 2),
          Icon(
            Icons.chevron_right,
            color: tokens.textMuted,
            size: 16,
          ),
        ],
      ),
    );
  }

  Widget _buildRecentMatchesSection(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    List<dynamic> recentMatches,
  ) {
    return _FramedDirectorySection(
      title: 'Recent Sanctioned Bouts',
      icon: Icons.history_rounded,
      accentColor: tokens.semanticEmerald,
      child: recentMatches.isEmpty
          ? _CompactEmptyBanner(
              icon: Icons.history_rounded,
              accentColor: tokens.textSecondary,
              title: 'No recent match results',
            )
          : DiscoverBoundedSectionList(
              sectionKey: 'recent_matches',
              itemCount: recentMatches.length,
              maxVisibleItems: 3,
              estimatedItemHeight: 76.0,
              accentColor: tokens.semanticEmerald,
              itemBuilder: (ctx, idx) {
                final match = recentMatches[idx] as Map<String, dynamic>;
                final matchId = match['id'];
                final rawA = (match['athleteAName'] ??
                        match['challengerName'] ??
                        match['athlete1Name'] ??
                        '')
                    .toString()
                    .trim();
                final rawB = (match['athleteBName'] ??
                        match['opponentName'] ??
                        match['athlete2Name'] ??
                        '')
                    .toString()
                    .trim();
                final athleteA = rawA.isNotEmpty ? rawA : 'Challenger';
                final athleteB = rawB.isNotEmpty ? rawB : 'Opponent';
                final scoreLabel =
                    MatchResultSemanticsHelper.formatFeedScoreLabel(match);
                final arm = (match['arm'] ?? 'RIGHT').toString().toUpperCase();
                final teamA = (match['athleteATeamName'] ??
                        match['challengerTeamName'])
                    ?.toString()
                    .trim();
                final teamB = (match['athleteBTeamName'] ??
                        match['opponentTeamName'])
                    ?.toString()
                    .trim();
                final eventName = (match['eventName'] ?? match['tournamentName'])
                    ?.toString()
                    .trim();
                final venueName = match['venueName']?.toString().trim();

                final teamSummary = (teamA != null && teamA.isNotEmpty) ||
                        (teamB != null && teamB.isNotEmpty)
                    ? '${(teamA != null && teamA.isNotEmpty) ? teamA : "Independent"} vs ${(teamB != null && teamB.isNotEmpty) ? teamB : "Independent"}'
                    : 'Independent • Open';
                final contextLabel = (eventName != null && eventName.isNotEmpty)
                    ? eventName
                    : (venueName != null && venueName.isNotEmpty
                        ? venueName
                        : '${ArmSphereFormatters.formatArmLabel(arm)} • $teamSummary');

                return ForgedSurfaceCard(
                  margin: EdgeInsets.zero,
                  borderRadius: AppTheme.radiusMedium,
                  onTap: () {
                    if (matchId != null) {
                      ctx.push('/matches/$matchId/live', extra: match);
                    }
                  },
                  semanticLabel:
                      'Completed match: $athleteA versus $athleteB, $scoreLabel',
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: StaticSafeNameText(
                              '$athleteA vs $athleteB',
                              maxLines: 2,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (match['isPeerUnverified'] == true ||
                              match['verificationTier']
                                      ?.toString()
                                      .toUpperCase() ==
                                  'PEER_UNVERIFIED' ||
                              match['status']?.toString().toUpperCase() ==
                                  'CONFIRMED_PEER')
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.combatSteelBlue
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: tokens.combatSteelBlue
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                'PEER',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            )
                          else
                            const StatusChip.success(label: 'FINAL'),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              contextLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontBody,
                                color: tokens.textSecondary,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TabularMetricText(
                            scoreLabel,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              color: tokens.semanticEmerald,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildLoadingState() {
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonPlaceholder(height: 170),
          const SizedBox(height: AppTheme.space16),
          const SkeletonPlaceholder(height: 140),
          const SizedBox(height: AppTheme.space16),
          ...List.generate(
            3,
            (_) => const Padding(
              padding: EdgeInsets.only(bottom: AppTheme.space8),
              child: SkeletonPlaceholder(height: 72),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(
    ArmSphereThemeTokens tokens,
    Object error,
    VoidCallback onRetry,
  ) {
    return _FramedDirectorySection(
      title: 'Connection Interrupted',
      icon: Icons.error_outline,
      accentColor: tokens.combatCrimson,
      actionLabel: 'Retry',
      onActionTap: onRetry,
      child: _CompactEmptyBanner(
        icon: Icons.wifi_off_rounded,
        accentColor: tokens.combatCrimson,
        title: 'Failed to load Discover Feed',
        actionLabel: 'Retry',
        onAction: onRetry,
      ),
    );
  }
}

class _DiscoverAttributePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final Color accentColor;
  final VoidCallback onTap;

  const _DiscoverAttributePill({
    super.key,
    required this.icon,
    required this.label,
    required this.isActive,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: isActive
              ? accentColor.withValues(alpha: 0.18)
              : tokens.cardSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isActive ? accentColor : tokens.cardBorder,
            width: isActive ? 1.2 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isActive ? accentColor : tokens.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isActive ? tokens.textPure : tokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetOptionChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  const _SheetOptionChip({
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? accentColor.withValues(alpha: 0.20)
              : tokens.cardSurface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          border: Border.all(
            color: selected ? accentColor : tokens.cardBorder,
            width: selected ? 1.3 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? tokens.textPure : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Framed container card that visually separates each Discover section
/// using dynamic dual-theme tokens and opaque obsidian matte surfaces.
class _FramedDirectorySection extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color accentColor;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onActionTap;
  final Widget? leadingBadge;
  final Widget child;

  const _FramedDirectorySection({
    required this.title,
    required this.icon,
    required this.accentColor,
    this.actionLabel,
    this.actionKey,
    this.onActionTap,
    this.leadingBadge,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tokens.denseCardSurface,
        gradient: tokens.cardGlassGradient,
        borderRadius: BorderRadius.circular(18),
        boxShadow: tokens.cardElevationShadows,
        border: Border.all(color: tokens.cardBorder, width: 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 11),
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(17),
              ),
              border: Border(
                bottom: BorderSide(color: tokens.cardBorder, width: 1.0),
              ),
            ),
            child: Row(
              children: [
                if (leadingBadge != null) ...[
                  leadingBadge!,
                  const SizedBox(width: 8),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: accentColor.withValues(alpha: 0.45),
                        width: 1.0,
                      ),
                    ),
                    child: Icon(icon, size: 15, color: accentColor),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: tokens.textPrimary,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                if (actionLabel != null && onActionTap != null) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    key: actionKey,
                    onTap: onActionTap,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.recessedSurface,
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSmall),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.48),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            actionLabel!,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                              color: accentColor,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 10,
                            color: accentColor,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// Compact empty-state row with single-line heading + optional action pill.
class _CompactEmptyBanner extends StatelessWidget {
  final IconData icon;
  final Color accentColor;
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _CompactEmptyBanner({
    required this.icon,
    required this.accentColor,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.cardBorder, width: 1.0),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: accentColor.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            child: Icon(icon, color: accentColor, size: 16),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.bold,
                fontSize: 12.5,
                color: tokens.textPrimary,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            InkWell(
              onTap: onAction,
              borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: tokens.cardSurface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  border: Border.all(
                    color: accentColor.withValues(alpha: 0.55),
                    width: 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      actionLabel!,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                        color: accentColor,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 9,
                      color: accentColor,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HubItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String route;
  final String bgAsset;
  final Alignment bgAlignment;

  _HubItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.route,
    required this.bgAsset,
    this.bgAlignment = Alignment.center,
  });
}
