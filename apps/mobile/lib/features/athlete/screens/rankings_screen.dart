import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/cache/mythic_swr_cache.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/rankings_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_swr_banner.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/widgets/crystal_horizontal_chip_strip.dart';

class RankingsScreen extends ConsumerStatefulWidget {
  const RankingsScreen({super.key});

  @override
  ConsumerState<RankingsScreen> createState() => _RankingsScreenState();
}

class _RankingsScreenState extends ConsumerState<RankingsScreen> {
  static const _provinces = <String>[
    'Punjab',
    'Sindh',
    'Khyber Pakhtunkhwa',
    'Balochistan',
    'Gilgit-Baltistan',
    'Azad Kashmir',
    'Islamabad Capital Territory',
  ];

  static const _weightClasses = <String>[
    'ALL',
    '65kg',
    '75kg',
    '85kg',
    '95kg',
    '105kg',
    '105kg+',
  ];

  final _searchController = TextEditingController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(rankingsSearchQueryProvider);
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    setState(() {});
    _debounce = Timer(const Duration(milliseconds: 300), () {
      ref.read(rankingsSearchQueryProvider.notifier).state = value.trim();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Color _rankColor(int rank, ArmSphereThemeTokens tokens) {
    switch (rank) {
      case 1:
        return tokens.primaryAccent; // Gold
      case 2:
        return const Color(0xFFCBD5E1); // Silver
      case 3:
        return const Color(0xFFD97706); // Bronze
      default:
        return tokens.textMuted;
    }
  }

  String _resolveCanonicalWeightClass(Map<String, dynamic> r) {
    final rawWc = (r['weightClass'] ?? r['division'] ?? '').toString().trim();
    if (rawWc.isNotEmpty &&
        rawWc.toUpperCase() != 'OPEN' &&
        rawWc.toUpperCase() != 'SENIOR' &&
        rawWc.toUpperCase() != 'JUNIOR' &&
        rawWc.toUpperCase() != 'FEMALE') {
      final compact = rawWc.toLowerCase().replaceAll(RegExp(r'\s+'), '');
      if (compact.contains('105+') ||
          compact.contains('+105') ||
          compact.contains('>105')) {
        return '105kg+';
      }
      final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(compact);
      if (match != null) {
        final val = double.tryParse(match.group(1)!) ?? 0;
        if (val > 0) {
          if (val <= 65) return '65kg';
          if (val <= 75) return '75kg';
          if (val <= 85) return '85kg';
          if (val <= 95) return '95kg';
          if (val <= 105) return '105kg';
          return '105kg+';
        }
      }
      return rawWc;
    }

    final rawWeight = r['weight'] ?? r['weightKg'];
    final numWeight = rawWeight is num
        ? rawWeight.toDouble()
        : double.tryParse(rawWeight?.toString() ?? '');
    if (numWeight != null && numWeight > 0) {
      if (numWeight <= 65) return '65kg';
      if (numWeight <= 75) return '75kg';
      if (numWeight <= 85) return '85kg';
      if (numWeight <= 95) return '95kg';
      if (numWeight <= 105) return '105kg';
      return '105kg+';
    }
    return rawWc.isNotEmpty ? rawWc : 'OPEN';
  }

  bool _matchesWeightClass(
      Map<String, dynamic> r, String selectedWeightClass) {
    final filter = selectedWeightClass.trim().toLowerCase();
    if (filter.isEmpty || filter == 'all') return true;
    final resolved = _resolveCanonicalWeightClass(r).toLowerCase();
    return resolved == filter;
  }

  int _resolveArmElo(Map<String, dynamic> r, String arm) {
    final isLeft = arm.toUpperCase() == 'LEFT';
    final raw = isLeft
        ? (r['leftArmElo'] ?? r['eloRating'] ?? r['points'])
        : (r['rightArmElo'] ?? r['eloRating'] ?? r['points']);
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '') ?? 0;
  }

  Widget _buildPodiumBadge(
    BuildContext context,
    ArmSphereThemeTokens tokens, {
    required int podiumSlot,
    required Map<String, dynamic>? athlete,
    required String arm,
  }) {
    final color = _rankColor(podiumSlot, tokens);
    final name = athlete?['displayName']?.toString() ?? 'Vacant #$podiumSlot';
    final elo = (athlete?['eloRating'] as num?)?.toInt() ?? 0;
    final athleteId = (athlete?['athleteId'] ?? athlete?['id'])?.toString() ?? '';
    final avatarUrl = (athlete?['avatarUrl'] ?? athlete?['profilePhoto'])?.toString();
    final isFirst = podiumSlot == 1;

    return Expanded(
      child: GestureDetector(
        onTap: athleteId.isEmpty
            ? null
            : () {
                HapticFeedback.lightImpact();
                context.push('/athlete/$athleteId');
              },
        child: SpecularCatchlightPass(
          enabled: isFirst && athlete != null,
          borderRadius: BorderRadius.circular(14),
          child: Container(
          margin: EdgeInsets.only(top: isFirst ? 0 : 12),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: BoxDecoration(
            color: isFirst ? null : tokens.cardSurface.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: color.withValues(alpha: isFirst ? 0.72 : 0.45),
              width: isFirst ? 1.5 : 1.0,
            ),
            gradient: isFirst
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      color.withValues(alpha: 0.14),
                      tokens.cardSurface.withValues(alpha: 0.90),
                    ],
                  )
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.emoji_events_rounded,
                    size: isFirst ? 14 : 12,
                    color: color,
                  ),
                  const SizedBox(width: 4),
                  TabularMetricText(
                    '#$podiumSlot',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w900,
                      fontSize: isFirst ? 12 : 11,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              MythicFighterAvatar(
                imageUrl: avatarUrl,
                initial: name,
                size: isFirst ? 44 : 36,
                ringState: athlete != null
                    ? resolveAvatarRingState(profileMap: athlete)
                    : ArmSphereAvatarRingState.unverifiedAthlete,
                semanticLabel: 'Podium #$podiumSlot Avatar for $name',
                enableFullScreenViewer: true,
                fullScreenTitle: name,
              ),
              const SizedBox(height: 6),
              StaticSafeNameText(
                name,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w700,
                  fontSize: isFirst ? 12 : 11,
                  color: tokens.textPrimary,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 4),
              TabularMetricText(
                elo > 0 ? '$elo ELO' : arm,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  color: color,
                ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildSearchAndFiltersBar(
    BuildContext context,
    ArmSphereThemeTokens tokens, {
    required String arm,
    required String rankingScope,
    required String province,
    required String selectedWeightClass,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _searchController,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            hintText: 'Search athletes by ring or real name...',
            prefixIcon: Icon(Icons.search, color: tokens.textSecondary),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.clear, color: tokens.textSecondary),
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      _searchController.clear();
                      _debounce?.cancel();
                      ref.read(rankingsSearchQueryProvider.notifier).state = '';
                      setState(() {});
                    },
                  )
                : null,
            isDense: true,
          ),
        ),
        const SizedBox(height: AppTheme.space10),
        Row(
          children: [
            Expanded(
              // Segments size intrinsically, so at large text scales the
              // control alone exceeds a 360dp pane; scale it down instead
              // of overflowing.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'RIGHT', label: Text('Right Arm')),
                    ButtonSegment(value: 'LEFT', label: Text('Left Arm')),
                  ],
                selected: {arm},
                onSelectionChanged: (selection) {
                  HapticFeedback.lightImpact();
                  ref.read(rankingsArmProvider.notifier).state = selection.first;
                },
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: tokens.cardSurface.withValues(alpha: 0.72),
                  selectedBackgroundColor:
                      tokens.primaryAccent.withValues(alpha: 0.16),
                  selectedForegroundColor: tokens.primaryAccentLight,
                  foregroundColor: tokens.textSecondary,
                  side: BorderSide(color: tokens.cardBorder),
                  textStyle: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTheme.space8),
        Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SegmentedButton<String>(
                  key: const ValueKey('rankings_scope_segmented'),
                  segments: const [
                    ButtonSegment(
                      value: 'official',
                      label: Text('Official Verified'),
                    ),
                    ButtonSegment(
                      value: 'all',
                      label: Text('All (Incl. Casual)'),
                    ),
                  ],
                  selected: {rankingScope == 'all' ? 'all' : 'official'},
                  onSelectionChanged: (selection) {
                    HapticFeedback.lightImpact();
                    ref.read(rankingsScopeProvider.notifier).state =
                        selection.first;
                  },
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: tokens.cardSurface.withValues(alpha: 0.72),
                    selectedBackgroundColor:
                        tokens.combatSteelBlue.withValues(alpha: 0.20),
                    selectedForegroundColor: tokens.textPure,
                    foregroundColor: tokens.textSecondary,
                    side: BorderSide(color: tokens.cardBorder),
                    textStyle: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTheme.space10),
        // Weight Class Filter Strip
        CrystalHorizontalChipStrip(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          spacing: AppTheme.space8,
          children: _weightClasses.map((wc) {
            final isSelected = selectedWeightClass == wc ||
                (wc == 'ALL' && selectedWeightClass.isEmpty);
            final label = (wc.isEmpty || wc == 'ALL')
                ? 'All Divisions'
                : wc.toUpperCase();
            return ChoiceChip(
              label: Text(
                label,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: isSelected
                      ? tokens.primaryAccentLight
                      : tokens.textSecondary,
                ),
              ),
              selected: isSelected,
              selectedColor: tokens.primaryAccent.withValues(alpha: 0.16),
              backgroundColor: tokens.cardSurface.withValues(alpha: 0.65),
              surfaceTintColor: Colors.transparent,
              shadowColor: Colors.transparent,
              elevation: 0,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                side: BorderSide(
                  color: isSelected
                      ? tokens.primaryAccent.withValues(alpha: 0.6)
                      : tokens.cardBorder,
                  width: isSelected ? 1.2 : 1.0,
                ),
              ),
              onSelected: (_) {
                HapticFeedback.selectionClick();
                ref.read(rankingsWeightClassProvider.notifier).state = wc;
              },
            );
          }).toList(),
        ),
        const SizedBox(height: AppTheme.space8),
        Wrap(
          spacing: AppTheme.space8,
          runSpacing: AppTheme.space8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            InkWell(
              onTap: () => _openProvincePickerSheet(context, province),
              borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTheme.space12,
                  vertical: AppTheme.space8,
                ),
                decoration: BoxDecoration(
                  color: tokens.cardSurface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  border: Border.all(
                    color: province.isNotEmpty
                        ? tokens.primaryAccent.withValues(alpha: 0.55)
                        : tokens.cardBorder,
                    width: 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 14,
                      color: province.isNotEmpty
                          ? tokens.primaryAccent
                          : tokens.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      province.isEmpty ? 'All Provinces' : province,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: province.isNotEmpty
                            ? tokens.primaryAccentLight
                            : tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: province.isNotEmpty
                          ? tokens.primaryAccent
                          : tokens.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
            if (province.isNotEmpty)
              InputChip(
                label: Text(
                  province,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                ),
                onDeleted: () {
                  HapticFeedback.lightImpact();
                  ref.read(rankingsProvinceProvider.notifier).state = '';
                },
                backgroundColor: tokens.cardSurface,
                surfaceTintColor: Colors.transparent,
                shadowColor: Colors.transparent,
                elevation: 0,
                deleteIconColor: tokens.combatCrimson,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  side: BorderSide(
                    color: tokens.combatCrimson.withValues(alpha: 0.5),
                    width: 1.0,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _openProvincePickerSheet(
    BuildContext context,
    String activeProvince,
  ) async {
    HapticFeedback.selectionClick();
    final outerTokens = ArmSphereThemeTokens.of(context);
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: outerTokens.modalSurface,
      barrierColor: AppTheme.overlayG6Barrier,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: outerTokens.cardBorder, width: 1),
      ),
      builder: (sheetCtx) {
        final tokens = ArmSphereThemeTokens.of(sheetCtx);
        final options = <String>['', ..._provinces];
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tokens.textMuted.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 3.5,
                      height: 16,
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'FILTER BY PROVINCE',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: tokens.primaryAccent,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: options.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final option = options[index];
                      final isSelected = option == activeProvince;
                      final label =
                          option.isEmpty ? 'All Provinces' : option;
                      return Material(
                        color: isSelected
                            ? tokens.primaryAccent.withValues(alpha: 0.12)
                            : tokens.cardSurface,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            HapticFeedback.lightImpact();
                            Navigator.of(sheetCtx).pop(option);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? tokens.primaryAccent
                                    : tokens.cardBorder,
                                width: isSelected ? 1.2 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 14,
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: isSelected
                                          ? tokens.primaryAccentLight
                                          : tokens.textPrimary,
                                    ),
                                  ),
                                ),
                                Icon(
                                  isSelected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_off_rounded,
                                  size: 19,
                                  color: isSelected
                                      ? tokens.primaryAccent
                                      : tokens.textMuted,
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
      },
    );
    if (selected != null) {
      ref.read(rankingsProvinceProvider.notifier).state = selected;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final rankingsAsync = ref.watch(rankingsProvider);
    final leaderboardSwrMeta = ref.watch(leaderboardSwrMetaProvider);
    final arm = ref.watch(rankingsArmProvider);
    final rankingScope = ref.watch(rankingsScopeProvider);
    final province = ref.watch(rankingsProvinceProvider);
    final selectedWeightClass = ref.watch(rankingsWeightClassProvider);
    final myProfileId =
        ref.watch(athleteProfileProvider).valueOrNull?['id']?.toString();

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.leaderboardPodium,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ArmSphereImage(
              assetPath: ArmSphereAssets.sealFed,
              width: 24,
              height: 24,
              semanticLabel: 'Official Federation Seal',
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'Leaderboard & Rankings',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    color: tokens.textPure,
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Tale of the Tape (Compare)',
            icon: Icon(Icons.compare_arrows_rounded, color: tokens.primaryAccent),
            onPressed: () {
              HapticFeedback.selectionClick();
              final list = rankingsAsync.valueOrNull ?? const [];
              final id1 = list.isNotEmpty
                  ? (list[0]['athleteId'] ?? list[0]['id'])?.toString()
                  : myProfileId;
              final id2 = list.length > 1
                  ? (list[1]['athleteId'] ?? list[1]['id'])?.toString()
                  : null;
              if (id1 != null && id1.isNotEmpty && id2 != null && id2.isNotEmpty && id1 != id2) {
                context.push('/matches/head-to-head?athleteId1=$id1&athleteId2=$id2');
              } else if (id1 != null && id1.isNotEmpty) {
                context.push('/matches/head-to-head?athleteId1=$id1');
              } else {
                context.push('/matches/head-to-head');
              }
            },
          ),
          const CrystalHomeButton(),
        ],
      ),
      body: RefreshIndicator(
        color: tokens.primaryAccent,
        backgroundColor: tokens.cardSurface,
        onRefresh: () => ref.read(rankingsProvider.notifier).refresh(),
        child: () {
          final rawRankings = rankingsAsync.valueOrNull;
          if (rawRankings == null) {
            if (rankingsAsync.hasError) {
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.space16,
                  AppTheme.space16,
                  AppTheme.space16,
                  MainShellScope.bottomClearance(context, additionalPadding: 44),
                ),
                children: [
                  Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 44,
                          color: tokens.combatCrimson,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Error loading rankings: ${rankingsAsync.error}',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: tokens.combatCrimson),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            ref.invalidate(rankingsProvider);
                          },
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }
            return const CrystalScreenLoadingView(
              itemCount: 5,
              cardHeight: 78,
            );
          }

          final filtered = rawRankings
              .where((r) => _matchesWeightClass(r, selectedWeightClass))
              .map((r) {
            final copy = Map<String, dynamic>.from(r);
            copy['eloRating'] = _resolveArmElo(r, arm);
            final resolvedWc = _resolveCanonicalWeightClass(r);
            if (resolvedWc.isNotEmpty) {
              copy['weightClass'] = resolvedWc;
            }
            return copy;
          }).toList()
            ..sort((a, b) => ((b['eloRating'] as int?) ?? 0)
                .compareTo((a['eloRating'] as int?) ?? 0));

          final rankings = List<Map<String, dynamic>>.generate(
            filtered.length,
            (i) => {
              ...filtered[i],
              'rank': i + 1,
            },
          );

          final rank1 = rankings.isNotEmpty ? rankings[0] : null;
          final rank2 = rankings.length > 1 ? rankings[1] : null;
          final rank3 = rankings.length > 2 ? rankings[2] : null;
          final myStanding = (myProfileId != null && myProfileId.isNotEmpty)
              ? rankings.cast<Map<String, dynamic>?>().firstWhere(
                    (r) =>
                        (r?['athleteId'] ?? r?['id'])?.toString() == myProfileId,
                    orElse: () => null,
                  )
              : null;

          return Stack(
            children: [
              ListView(
                key: const PageStorageKey<String>('rankings_list_view'),
                padding: EdgeInsets.fromLTRB(
                  AppTheme.space16,
                  AppTheme.space16,
                  AppTheme.space16,
                  MainShellScope.bottomClearance(context, additionalPadding: 44),
                ),
                children: [
                  MythicSwrStatusBanner(
                    meta: leaderboardSwrMeta,
                    refreshingLabel:
                        'Refreshing ${rankingScope == 'all' ? 'Overall' : 'Official'} ${arm == 'LEFT' ? 'Left Arm' : 'Right Arm'} rankings…',
                    errorLabel: 'Showing cached rankings · Refresh failed',
                    onRetry: () =>
                        ref.read(rankingsProvider.notifier).refresh(),
                  ),
                  if (myStanding != null) ...[
                    ElevatedActionCard(
                      key: const ValueKey('rankings_your_standing_card'),
                      borderColor: tokens.primaryAccent.withValues(alpha: 0.65),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        context.push('/athlete/$myProfileId');
                      },
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color:
                                    tokens.primaryAccent.withValues(alpha: 0.6),
                              ),
                            ),
                            child: TabularMetricText(
                              '#${myStanding['rank']}',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                                color: tokens.primaryAccentLight,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'YOUR STANDING',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.9,
                                    color: tokens.primaryAccent,
                                  ),
                                ),
                                StaticSafeNameText(
                                  myStanding['displayName']?.toString() ??
                                      'Athlete',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPure,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          TabularMetricText(
                            '${myStanding['eloRating']} ELO',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: tokens.primaryAccentLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppTheme.space12),
                  ],
                  // Top-3 Medalist Badges aligned beneath the #2 (left), #1 (center), and #3 (right) podium tiers
                  if (rankings.isNotEmpty) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildPodiumBadge(
                          context,
                          tokens,
                          podiumSlot: 2,
                          athlete: rank2,
                          arm: arm,
                        ),
                        const SizedBox(width: 8),
                        _buildPodiumBadge(
                          context,
                          tokens,
                          podiumSlot: 1,
                          athlete: rank1,
                          arm: arm,
                        ),
                        const SizedBox(width: 8),
                        _buildPodiumBadge(
                          context,
                          tokens,
                          podiumSlot: 3,
                          athlete: rank3,
                          arm: arm,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.space14),
                  ],

                  // Search Bar, Arm Toggle, Scope Toggle, Weight-Class & Province Filters
                  _buildSearchAndFiltersBar(
                    context,
                    tokens,
                    arm: arm,
                    rankingScope: rankingScope,
                    province: province,
                    selectedWeightClass: selectedWeightClass,
                  ),
                  const SizedBox(height: AppTheme.space12),

                  if (rankings.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(
                              Icons.emoji_events_outlined,
                              size: 48,
                              color: tokens.textMuted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No ranked athletes match these filters',
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ...List.generate(rankings.length, (index) {
                      final athlete = rankings[index];
                      final rank = athlete['rank'] as int? ?? (index + 1);
                      final name =
                          athlete['displayName'] as String? ?? 'Unknown Athlete';
                      final eloRating = athlete['eloRating'] as int? ?? 0;
                      final provinceValue = athlete['province'] as String?;
                      final weightClass = athlete['weightClass'] as String?;
                      final athleteId =
                          (athlete['athleteId'] ?? athlete['id'])?.toString() ?? '';
                      final isMe = myProfileId != null &&
                          myProfileId.isNotEmpty &&
                          athleteId == myProfileId;
                      final color = _rankColor(rank, tokens);

                      return Padding(
                        padding: EdgeInsets.only(
                          bottom: index == rankings.length - 1
                              ? 0
                              : AppTheme.space10,
                        ),
                        child: RepaintBoundary(
                          child: ComposedEntranceItem(
                            index: index,
                            enabled: index < 6,
                            staggerStep: const Duration(milliseconds: 30),
                            duration: const Duration(milliseconds: 220),
                            offsetY: 6.0,
                            child: ElevatedActionCard(
                            borderColor: isMe
                                ? tokens.primaryAccent.withValues(alpha: 0.72)
                                : null,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              if (athleteId.isNotEmpty) {
                                context.push('/athlete/$athleteId');
                              }
                            },
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppTheme.space14,
                              vertical: AppTheme.space12,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: rank <= 3
                                        ? color.withValues(alpha: 0.10)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      color: color.withValues(
                                        alpha: rank <= 3 ? 0.65 : 0.30,
                                      ),
                                      width: rank <= 3 ? 1.2 : 1.0,
                                    ),
                                  ),
                                  child: Center(
                                    child: TabularMetricText(
                                      '$rank',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: color,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                MythicFighterAvatar(
                                  imageUrl: (athlete['avatarUrl'] ??
                                          athlete['profilePhoto'])
                                      ?.toString(),
                                  initial: name,
                                  size: 38,
                                  cacheWidth: 80,
                                  cacheHeight: 80,
                                  ringState:
                                      resolveAvatarRingState(profileMap: athlete),
                                  semanticLabel: 'Athlete Avatar for $name',
                                  enableFullScreenViewer: true,
                                  fullScreenTitle: name,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 3,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: StaticSafeNameText(
                                              name,
                                              maxLines: 2,
                                              style: TextStyle(
                                                fontFamily: AppTheme.fontDisplay,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14.5,
                                                color: tokens.textPrimary,
                                                height: 1.2,
                                              ),
                                            ),
                                          ),
                                          if (isMe) ...[
                                            const SizedBox(width: 6),
                                            // The "YOU" badge is intrinsically
                                            // sized, so at large text scales it
                                            // alone can exceed the name column;
                                            // scale it down instead of
                                            // overflowing.
                                            Flexible(
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 1.5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: tokens.primaryAccent
                                                    .withValues(alpha: 0.16),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                border: Border.all(
                                                  color: tokens.primaryAccent
                                                      .withValues(alpha: 0.55),
                                                ),
                                              ),
                                              child: Text(
                                                'YOU',
                                                style: TextStyle(
                                                  fontFamily:
                                                      AppTheme.fontDisplay,
                                                  fontSize: 8.5,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: 0.5,
                                                  color: tokens.primaryAccent,
                                                ),
                                              ),
                                            ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: AppTheme.space4),
                                      Text(
                                        [
                                          if (weightClass != null &&
                                              weightClass.isNotEmpty &&
                                              weightClass != 'OPEN')
                                            weightClass,
                                          if (provinceValue != null &&
                                              provinceValue.isNotEmpty)
                                            provinceValue,
                                        ].join(' • '),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: tokens.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    TabularMetricText(
                                      '$eloRating',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: tokens.primaryAccent,
                                      ),
                                    ),
                                    Text(
                                      '$arm ELO',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.textMuted,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ],
                                ),
                                if (athleteId.isNotEmpty) ...[
                                  const SizedBox(width: AppTheme.space8),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Compare with $name',
                                    icon: Icon(
                                      Icons.compare_arrows_rounded,
                                      size: 18,
                                      color: tokens.textMuted,
                                    ),
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      String? rivalId = (myProfileId != null &&
                                              myProfileId.isNotEmpty &&
                                              myProfileId != athleteId)
                                          ? myProfileId
                                          : null;
                                      if (rivalId == null) {
                                        for (final other in rankings) {
                                          final candidate = (other['athleteId'] ?? other['id'])?.toString();
                                          if (candidate != null &&
                                              candidate.isNotEmpty &&
                                              candidate != athleteId) {
                                            rivalId = candidate;
                                            break;
                                          }
                                        }
                                      }
                                      final query = (rivalId != null && rivalId.isNotEmpty)
                                          ? 'athleteId1=$athleteId&athleteId2=$rivalId'
                                          : 'athleteId1=$athleteId';
                                      context.push(
                                          '/matches/head-to-head?$query');
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                          ),
                        ),
                      );
                    }),
                ],
              ),
              if (rankingsAsync.isLoading || rankingsAsync.isRefreshing)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    color: tokens.primaryAccent,
                    backgroundColor: Colors.transparent,
                  ),
                ),
            ],
          );
        }(),
      ),
    );
  }
}
