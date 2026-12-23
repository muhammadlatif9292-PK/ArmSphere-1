import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/config/map_config.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/providers/social_provider.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/armsphere_location_picker.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/sticky_form_scaffold.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';

/// Deep ~84% opaque dark obsidian charcoal interior scrim (`G1` contrast standard)
/// preventing the red stage table frame from bleeding through numbers, titles, or badges.
const Color _kTeamCardObsidianScrim = Color(0xD60D1017);
const Color _kTeamHeaderObsidianScrim = Color(0xDC0F1219);
const Color _kTeamSubtleBorder = Color(0x33FFFFFF);
const Color _kTeamGoldOutline = Color(0x73D4AF5A);
const Color _kTeamGoldFill = Color(0x22D4AF5A);

String? _cleanDisplayString(dynamic raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  final lower = text.toLowerCase();
  if (lower == 'null' || lower == 'unknown' || lower == 'none' || lower == 'n/a') {
    return null;
  }
  return text;
}

String _formatTeamSubtitle(Map<String, dynamic> team) {
  final clubObj = team['club'];
  final clubName = _cleanDisplayString(team['affiliatedClub']) ??
      _cleanDisplayString(team['clubName']) ??
      (clubObj is Map ? _cleanDisplayString(clubObj['name']) : null);
  final city = _cleanDisplayString(team['city']) ??
      _cleanDisplayString(team['clubCity']) ??
      (clubObj is Map ? _cleanDisplayString(clubObj['city']) : null);

  final affiliation = clubName ?? 'Independent';
  if (city != null && !affiliation.toLowerCase().contains(city.toLowerCase())) {
    return '$city • $affiliation';
  }
  return affiliation;
}

int _extractInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value != null) {
    final parsed = int.tryParse(value.toString());
    if (parsed != null) return parsed;
  }
  return fallback;
}

/// Parses an integer count only when explicitly present in source data.
/// Returns `null` when absent so UI never fabricates roster counts.
int? extractOptionalTeamInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value != null) {
    return int.tryParse(value.toString().trim());
  }
  return null;
}

/// Resolves a team's real member count if provided by `memberCount` or `members`.
/// Returns `null` when neither field is present rather than inventing a count.
int? resolveRealTeamMemberCount(Map<String, dynamic> team) {
  final explicitCount = extractOptionalTeamInt(team['memberCount']);
  if (explicitCount != null && explicitCount >= 0) {
    return explicitCount;
  }
  if (team['members'] is List) {
    return (team['members'] as List).length;
  }
  return null;
}

String _formatMemberCountLabel(int count) {
  return count == 1 ? '1 Athlete' : '$count Athletes';
}

/// Formats a team's W/L record ONLY when real record fields exist in the payload.
/// Returns `null` if wins/losses/draws are absent so 0W - 0L is never invented.
String? formatRealTeamRecordLabel(
  Map<String, dynamic> team, {
  bool includePrefix = false,
}) {
  final rawWins = team['wins'] ?? team['clubWarWins'];
  final rawLosses = team['losses'] ?? team['clubWarLosses'];
  final rawDraws = team['draws'] ?? team['clubWarDraws'];
  if (rawWins == null && rawLosses == null && rawDraws == null) {
    return null;
  }
  final wins = _extractInt(rawWins);
  final losses = _extractInt(rawLosses);
  final draws = _extractInt(rawDraws);
  final core =
      draws > 0 ? '${wins}W – ${losses}L – ${draws}D' : '${wins}W – ${losses}L';
  return includePrefix ? 'Team Record: $core' : core;
}

String _formatAthleteWeightAndElo(Map<String, dynamic> member) {
  final parts = <String>[];

  final weightKgRaw = member['weightKg'] ?? member['weight'];
  final weightClassRaw = _cleanDisplayString(member['weightClass']);
  if (weightKgRaw is num && weightKgRaw > 0) {
    final numVal = weightKgRaw.toDouble();
    final formatted = (numVal == numVal.roundToDouble())
        ? '${numVal.toInt()} kg'
        : '${numVal.toStringAsFixed(1)} kg';
    parts.add(formatted);
  } else if (weightClassRaw != null) {
    final normalized = weightClassRaw.toLowerCase().endsWith('kg')
        ? weightClassRaw.replaceAll(RegExp(r'\s+'), '')
        : '$weightClassRaw kg';
    parts.add(normalized.replaceAll('kg', ' kg'));
  }

  final eloRightRaw = member['eloRight'] ?? member['rightArmElo'];
  final eloLeftRaw = member['eloLeft'] ?? member['leftArmElo'];
  final eloRight = (eloRightRaw is num && eloRightRaw > 0) ? eloRightRaw.toInt() : null;
  final eloLeft = (eloLeftRaw is num && eloLeftRaw > 0) ? eloLeftRaw.toInt() : null;

  if (eloRight != null && eloLeft != null) {
    parts.add('R $eloRight • L $eloLeft');
  } else if (eloRight != null) {
    parts.add('ELO $eloRight');
  } else if (eloLeft != null) {
    parts.add('ELO $eloLeft');
  }

  final city = _cleanDisplayString(member['city']) ?? _cleanDisplayString(member['province']);
  if (parts.isEmpty && city != null) {
    parts.add(city);
  }

  return parts.isEmpty ? 'Registered Puller' : parts.join('  •  ');
}

/// Teams Hub Screen (`My Teams` | `Explore Teams` discovery).
class TeamsListScreen extends ConsumerStatefulWidget {
  const TeamsListScreen({super.key});

  @override
  ConsumerState<TeamsListScreen> createState() => _TeamsListScreenState();
}

class _TeamsListScreenState extends ConsumerState<TeamsListScreen> {
  int _selectedTabIndex = 0; // 0 = My Teams, 1 = Explore Teams
  final TextEditingController _exploreSearchController = TextEditingController();
  Timer? _searchDebounce;
  String _exploreQuery = '';

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _exploreSearchController.dispose();
    super.dispose();
  }

  void _onExploreSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      setState(() {
        _exploreQuery = value.trim();
      });
    });
  }

  void _clearExploreSearch() {
    _searchDebounce?.cancel();
    _exploreSearchController.clear();
    setState(() {
      _exploreQuery = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final myTeamsAsync = ref.watch(myTeamsProvider);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stageTeams9x16,
      enableEmberVignette: true,
      resizeToAvoidBottomInset: true,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(),
        title: 'Teams',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: CrystalHeaderActionPill(
                key: const ValueKey('teams_list_create_button'),
                label: '+ Create',
                icon: Icons.add_rounded,
                onTap: () => context.push('/teams/create'),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.space16,
                AppTheme.space8,
                AppTheme.space16,
                AppTheme.space12,
              ),
              child: _TeamsSegmentedSwitcher(
                selectedIndex: _selectedTabIndex,
                onChanged: (index) {
                  if (_selectedTabIndex == index) return;
                  HapticFeedback.selectionClick();
                  FocusScope.of(context).unfocus();
                  setState(() => _selectedTabIndex = index);
                },
              ),
            ),
            Expanded(
              child: _selectedTabIndex == 0
                  ? _buildMyTeamsView(context, myTeamsAsync)
                  : _buildExploreTeamsView(context, myTeamsAsync),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMyTeamsView(
    BuildContext context,
    AsyncValue<List<Map<String, dynamic>>> myTeamsAsync,
  ) {
    return myTeamsAsync.when(
      loading: () => ListView.separated(
        padding: const EdgeInsets.all(AppTheme.space16),
        itemCount: 3,
        separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space12),
        itemBuilder: (_, __) => const SkeletonPlaceholder(
          height: 96,
          borderRadius: AppTheme.radiusMedium,
        ),
      ),
      error: (error, _) => AppErrorView(
        error: error,
        title: 'Could not load teams',
        onRetry: () => ref.invalidate(myTeamsProvider),
        onSecondaryAction: () => context.go('/'),
        secondaryActionLabel: 'Return to Home',
      ),
      data: (teams) {
        if (teams.isEmpty) {
          return AppEmptyState(
            icon: Icons.groups_outlined,
            title: 'No teams joined',
            subtitle:
                'You are not on a team roster yet. Create your own team or explore active clubs across ArmSphere.',
            ctaLabel: 'Create a team',
            onCtaTap: () {
              HapticFeedback.lightImpact();
              context.push('/teams/create');
            },
          );
        }

        final captainCount = teams
            .where((t) => (t['role']?.toString().toUpperCase()) == 'CAPTAIN')
            .length;
        final memberOnlyCount = teams.length - captainCount;

        return RefreshIndicator(
          color: AppTheme.goldPrimary,
          backgroundColor: AppTheme.overlayG6Surface,
          onRefresh: () async => ref.invalidate(myTeamsProvider),
          child: ListView(
            key: const PageStorageKey<String>('teams_list_view'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              AppTheme.space16,
              AppTheme.space4,
              AppTheme.space16,
              MainShellScope.bottomClearance(context, additionalPadding: 44),
            ),
            children: [
              // High-contrast G1 scrimmed 3-column summary strip
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTheme.space12,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: _kTeamCardObsidianScrim,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _kTeamSubtleBorder, width: 1.0),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _OverviewMetric(
                      label: 'TEAMS',
                      count: teams.length,
                      color: AppTheme.textPure,
                    ),
                    Container(width: 1, height: 30, color: const Color(0x26FFFFFF)),
                    _OverviewMetric(
                      label: 'CAPTAIN',
                      count: captainCount,
                      color: AppTheme.goldPrimary,
                    ),
                    Container(width: 1, height: 30, color: const Color(0x26FFFFFF)),
                    _OverviewMetric(
                      label: 'MEMBER',
                      count: memberOnlyCount,
                      color: AppTheme.textSecondary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTheme.space16),

              ...teams.map((t) {
                final role = (t['role']?.toString() ?? 'MEMBER').toUpperCase();
                final isCaptain = role == 'CAPTAIN';
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppTheme.space12),
                  child: RepaintBoundary(
                    child: _TeamDirectoryCard(
                      team: t,
                      roleBadgeLabel: isCaptain ? 'CAPTAIN' : 'MEMBER',
                      isGoldRoleBadge: isCaptain,
                      onTap: () => context.push('/teams/${t['id']}'),
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Widget _buildExploreTeamsView(
    BuildContext context,
    AsyncValue<List<Map<String, dynamic>>> myTeamsAsync,
  ) {
    final exploreAsync = ref.watch(exploreTeamsProvider(_exploreQuery));
    final myTeamRoles = <String, String>{};
    final myTeamsList = myTeamsAsync.valueOrNull ?? const [];
    for (final t in myTeamsList) {
      final id = t['id']?.toString();
      if (id != null && id.isNotEmpty) {
        myTeamRoles[id] = (t['role']?.toString() ?? 'MEMBER').toUpperCase();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTheme.space16,
            0,
            AppTheme.space16,
            AppTheme.space12,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: _kTeamCardObsidianScrim,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _kTeamSubtleBorder, width: 1.0),
            ),
            child: TextField(
              key: const ValueKey('explore_teams_search_input'),
              controller: _exploreSearchController,
              onChanged: _onExploreSearchChanged,
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 13.5,
              ),
              decoration: InputDecoration(
                hintText: 'Search teams by name or city...',
                hintStyle: const TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 13,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 19,
                  color: AppTheme.goldPrimary,
                ),
                suffixIcon: _exploreQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: AppTheme.textSecondary,
                        ),
                        onPressed: _clearExploreSearch,
                      )
                    : null,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppTheme.goldPrimary, width: 1.2),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 13,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: exploreAsync.when(
            loading: () => ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: AppTheme.space16),
              itemCount: 4,
              separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space12),
              itemBuilder: (_, __) => const SkeletonPlaceholder(
                height: 96,
                borderRadius: AppTheme.radiusMedium,
              ),
            ),
            error: (error, _) => AppErrorView(
              error: error,
              title: 'Could not load teams directory',
              onRetry: () => ref.invalidate(exploreTeamsProvider(_exploreQuery)),
            ),
            data: (teams) {
              if (teams.isEmpty) {
                return AppEmptyState(
                  icon: Icons.travel_explore_rounded,
                  title: _exploreQuery.isEmpty ? 'No teams registered yet' : 'No matching teams',
                  subtitle: _exploreQuery.isEmpty
                      ? 'Be the first to establish an official team roster in your city.'
                      : 'No teams matched "$_exploreQuery". Try searching a different club name or city.',
                  ctaLabel: _exploreQuery.isEmpty ? 'Create a team' : 'Clear search',
                  onCtaTap: () {
                    HapticFeedback.lightImpact();
                    if (_exploreQuery.isEmpty) {
                      context.push('/teams/create');
                    } else {
                      _clearExploreSearch();
                    }
                  },
                );
              }

              return RefreshIndicator(
                color: AppTheme.goldPrimary,
                backgroundColor: AppTheme.overlayG6Surface,
                onRefresh: () async => ref.invalidate(exploreTeamsProvider(_exploreQuery)),
                child: ListView.builder(
                  key: const PageStorageKey<String>('explore_teams_list_view'),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    AppTheme.space16,
                    AppTheme.space4,
                    AppTheme.space16,
                    MainShellScope.bottomClearance(context, additionalPadding: 44),
                  ),
                  itemCount: teams.length,
                  itemBuilder: (context, index) {
                    final team = teams[index];
                    final teamId = team['id']?.toString() ?? '';
                    final myRole = myTeamRoles[teamId];
                    final isCaptain = team['isCaptain'] == true || myRole == 'CAPTAIN';
                    final isMember = isCaptain || team['isMember'] == true || myRole != null;

                    String? badgeLabel;
                    if (isCaptain) {
                      badgeLabel = 'CAPTAIN';
                    } else if (isMember) {
                      badgeLabel = 'MEMBER';
                    }

                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppTheme.space12),
                      child: RepaintBoundary(
                        child: _TeamDirectoryCard(
                          team: team,
                          roleBadgeLabel: badgeLabel,
                          isGoldRoleBadge: isCaptain,
                          onTap: () => context.push('/teams/$teamId'),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TeamsSegmentedSwitcher extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const _TeamsSegmentedSwitcher({
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _kTeamCardObsidianScrim,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kTeamSubtleBorder, width: 1.0),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SegmentButton(
              key: const ValueKey('teams_tab_my_teams'),
              label: 'My Teams',
              icon: Icons.shield_outlined,
              isSelected: selectedIndex == 0,
              onTap: () => onChanged(0),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _SegmentButton(
              key: const ValueKey('teams_tab_explore_teams'),
              label: 'Explore Teams',
              icon: Icons.explore_outlined,
              isSelected: selectedIndex == 1,
              onTap: () => onChanged(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _SegmentButton({
    super.key,
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0x26D4AF5A) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? _kTeamGoldOutline : Colors.transparent,
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? AppTheme.goldPrimary : AppTheme.textMuted,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? AppTheme.textPure : AppTheme.textSecondary,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TeamDirectoryCard extends StatelessWidget {
  final Map<String, dynamic> team;
  final String? roleBadgeLabel;
  final bool isGoldRoleBadge;
  final VoidCallback onTap;

  const _TeamDirectoryCard({
    required this.team,
    required this.roleBadgeLabel,
    required this.isGoldRoleBadge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final teamName = _cleanDisplayString(team['name']) ?? 'Unnamed Team';
    final subtitle = _formatTeamSubtitle(team);
    final memberCount = resolveRealTeamMemberCount(team);
    final recordText = formatRealTeamRecordLabel(team);
    final avatarUrl =
        _cleanDisplayString(team['avatarUrl']) ?? _cleanDisplayString(team['logoUrl']);

    return ForgedSurfaceCard(
      personality: CardPersonality.arenaTile,
      borderColor: isGoldRoleBadge
          ? tokens.primaryAccent.withValues(alpha: 0.45)
          : tokens.cardBorder,
      edgeAccentColor: isGoldRoleBadge ? tokens.primaryAccent : null,
      padding: const EdgeInsets.all(AppTheme.space16),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isGoldRoleBadge
                    ? tokens.primaryAccent.withValues(alpha: 0.55)
                    : tokens.cardBorder,
                width: isGoldRoleBadge ? 1.2 : 1.0,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: ArmSphereImage(
              imageUrl: avatarUrl,
              assetPath: ArmSphereAssets.teamCrestDefault,
              width: 50,
              height: 50,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: AppTheme.space12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: StaticSafeNameText(
                        teamName,
                        maxLines: 2,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: tokens.textPure,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (roleBadgeLabel != null) ...[
                      const SizedBox(width: 8),
                      _AthleteRolePill(
                        label: roleBadgeLabel!,
                        isGold: isGoldRoleBadge,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 13,
                      color: tokens.primaryAccentLight,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (memberCount != null || recordText != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (memberCount != null)
                        _SubtleStatTag(
                          icon: Icons.groups_outlined,
                          label: _formatMemberCountLabel(memberCount),
                        ),
                      if (recordText != null)
                        _SubtleStatTag(
                          icon: Icons.emoji_events_outlined,
                          label: recordText,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: tokens.textMuted,
          ),
        ],
      ),
    );
  }
}

class _AthleteRolePill extends StatelessWidget {
  final String label;
  final bool isGold;

  const _AthleteRolePill({
    required this.label,
    required this.isGold,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isGold
            ? tokens.primaryAccent.withValues(alpha: 0.14)
            : tokens.cardSurface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isGold
              ? tokens.primaryAccent.withValues(alpha: 0.55)
              : tokens.cardBorder,
          width: 1.0,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isGold) ...[
            Icon(
              Icons.workspace_premium_rounded,
              size: 11,
              color: tokens.primaryAccent,
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: isGold ? tokens.primaryAccentLight : tokens.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SubtleStatTag extends StatelessWidget {
  final IconData icon;
  final String label;

  const _SubtleStatTag({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0x26FFFFFF), width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: AppTheme.textMuted),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _OverviewMetric extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _OverviewMetric({
    required this.label,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          count.toString(),
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 19,
            fontWeight: FontWeight.bold,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
            color: AppTheme.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// Team Dossier Screen — real team data from GET /social/teams/:teamId.
/// Supports Captain management, Member view, and clean read-only Visitor/Rival view.
class TeamDetailScreen extends ConsumerStatefulWidget {
  final String teamId;

  const TeamDetailScreen({super.key, required this.teamId});

  @override
  ConsumerState<TeamDetailScreen> createState() => _TeamDetailScreenState();
}

class _TeamDetailScreenState extends ConsumerState<TeamDetailScreen> {
  bool _busy = false;

  bool _isCaptain(Map<String, dynamic> team, String? myAthleteId) {
    if (team['isCaptain'] == true) return true;
    if (myAthleteId == null) return false;
    final members = team['members'];
    if (members is! List) return false;
    return members.any((m) =>
        m is Map &&
        m['athleteId']?.toString() == myAthleteId &&
        m['role']?.toString().toUpperCase() == 'CAPTAIN');
  }

  bool _isMember(Map<String, dynamic> team, String? myAthleteId) {
    if (team['isMember'] == true || team['isCaptain'] == true) return true;
    if (myAthleteId == null) return false;
    final members = team['members'];
    if (members is! List) return false;
    return members.any((m) =>
        m is Map && m['athleteId']?.toString() == myAthleteId);
  }

  Future<void> _run(
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted && successMessage != null) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(successMessage),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(content: Text(e.detail), backgroundColor: AppTheme.error),
        );
      }
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmRemove(Map<String, dynamic> member) async {
    final name = _cleanDisplayString(member['displayName']) ??
        _cleanDisplayString(member['fullName']) ??
        'this athlete';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.overlayG6Surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          side: const BorderSide(color: AppTheme.overlayG6Border, width: 1.0),
        ),
        title: const Text(
          'Remove Member',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPrimary,
          ),
        ),
        content: Text(
          'Remove $name from the team roster?',
          style: const TextStyle(color: AppTheme.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0x26EF4444),
              foregroundColor: AppTheme.textPure,
              side: const BorderSide(color: AppTheme.crimson, width: 1.2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Remove',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(
      () => ref
          .read(teamProvider(widget.teamId).notifier)
          .removeMember(member['athleteId'].toString()),
      successMessage: '$name removed from roster',
    );
  }

  Future<void> _confirmToggleRole(Map<String, dynamic> member) async {
    final name = _cleanDisplayString(member['displayName']) ??
        _cleanDisplayString(member['fullName']) ??
        'this athlete';
    final isCurrentlyCaptain = member['role']?.toString().toUpperCase() == 'CAPTAIN';
    final nextRole = isCurrentlyCaptain ? 'MEMBER' : 'CAPTAIN';
    final actionTitle = isCurrentlyCaptain ? 'Demote from Captain' : 'Promote to Captain';

    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.overlayG6Surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          side: const BorderSide(color: AppTheme.overlayG6Border, width: 1.0),
        ),
        title: Text(
          actionTitle,
          style: const TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPrimary,
          ),
        ),
        content: Text(
          isCurrentlyCaptain
              ? 'Change $name from Team Captain to Team Member?'
              : 'Promote $name to Team Captain with equal roster management privileges?',
          style: const TextStyle(color: AppTheme.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0xCC18150E),
              foregroundColor: AppTheme.textPure,
              side: const BorderSide(color: _kTeamGoldOutline, width: 1.2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              actionTitle,
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(
      () => ref
          .read(teamProvider(widget.teamId).notifier)
          .updateMemberRole(member['athleteId'].toString(), nextRole),
      successMessage: '$name updated to ${nextRole == 'CAPTAIN' ? 'Captain' : 'Member'}',
    );
  }

  Future<void> _confirmLeaveTeam(Map<String, dynamic> team) async {
    final teamName = _cleanDisplayString(team['name']) ?? 'this team';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.overlayG6Surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          side: const BorderSide(color: AppTheme.overlayG6Border, width: 1.0),
        ),
        title: const Text(
          'Leave Team',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPrimary,
          ),
        ),
        content: Text(
          'Are you sure you want to leave $teamName?',
          style: const TextStyle(color: AppTheme.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0x26EF4444),
              foregroundColor: AppTheme.textPure,
              side: const BorderSide(color: AppTheme.crimson, width: 1.2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Leave Team',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(
      () async {
        await ref.read(teamProvider(widget.teamId).notifier).leaveTeam();
        if (mounted) context.pop();
      },
      successMessage: 'Left $teamName',
    );
  }

  Future<void> _confirmDeleteTeam(Map<String, dynamic> team) async {
    final teamName = _cleanDisplayString(team['name']) ?? 'this team';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.overlayG6Surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          side: const BorderSide(color: AppTheme.overlayG6Border, width: 1.0),
        ),
        title: const Text(
          'Disband Team',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.bold,
            color: AppTheme.crimson,
          ),
        ),
        content: Text(
          'Permanently disband $teamName and remove all roster memberships? This action cannot be undone.',
          style: const TextStyle(color: AppTheme.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0x26EF4444),
              foregroundColor: AppTheme.textPure,
              side: const BorderSide(color: AppTheme.crimson, width: 1.2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Disband Team',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(
      () async {
        await ref.read(teamProvider(widget.teamId).notifier).deleteTeam();
        if (mounted) context.pop();
      },
      successMessage: '$teamName disbanded',
    );
  }

  void _openAddMemberSheet(String teamId) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (_) => _AddMemberSheet(teamId: teamId),
    );
  }

  void _openEditTeamSheet(Map<String, dynamic> team) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (_) => _EditTeamSheet(team: team),
    );
  }

  void _openSendSparringInviteSheet(Map<String, dynamic> team) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (_) => _SendSparringInviteSheet(senderTeam: team),
    );
  }

  void _openRefereeRequestsSheet(Map<String, dynamic> team) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (_) => _TeamRefereeRequestsSheet(team: team),
    );
  }

  @override
  Widget build(BuildContext context) {
    final teamAsync = ref.watch(teamProvider(widget.teamId));
    final myProfileAsync = ref.watch(athleteProfileProvider);
    final sparringInvitesAsync = ref.watch(sparringInvitesProvider(widget.teamId));

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stageTeams9x16,
      enableEmberVignette: true,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(fallbackRoute: '/teams'),
        title: 'Team Dossier',
        actions: [
          teamAsync.maybeWhen(
            data: (team) {
              final myAthleteId = myProfileAsync.valueOrNull?['id']?.toString();
              final canManage = _isCaptain(team, myAthleteId);
              final isMember = _isMember(team, myAthleteId);
              if (!canManage && !isMember) return const SizedBox.shrink();
              return PopupMenuButton<String>(
                key: const ValueKey('team_actions_menu'),
                tooltip: 'Team Options',
                icon: const Icon(Icons.more_vert_rounded, color: AppTheme.textPrimary),
                color: AppTheme.overlayG6Surface,
                elevation: 10,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppTheme.overlayG6Border, width: 1.0),
                ),
                onSelected: (val) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    if (val == 'edit') _openEditTeamSheet(team);
                    if (val == 'referee_requests') _openRefereeRequestsSheet(team);
                    if (val == 'leave') _confirmLeaveTeam(team);
                    if (val == 'delete') _confirmDeleteTeam(team);
                  });
                },
                itemBuilder: (context) => [
                  if (canManage) ...[
                    const PopupMenuItem<String>(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 18, color: AppTheme.goldPrimary),
                          SizedBox(width: 10),
                          Text(
                            'Edit Team',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(height: 1),
                    const PopupMenuItem<String>(
                      value: 'referee_requests',
                      child: Row(
                        children: [
                          Icon(Icons.verified_user_outlined, size: 18, color: AppTheme.goldPrimary),
                          SizedBox(width: 10),
                          Text(
                            'Referee Requests',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (canManage && isMember)
                    const PopupMenuDivider(height: 1),
                  if (isMember)
                    const PopupMenuItem<String>(
                      value: 'leave',
                      child: Row(
                        children: [
                          Icon(Icons.exit_to_app_rounded, size: 18, color: AppTheme.crimson),
                          SizedBox(width: 10),
                          Text(
                            'Leave Team',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.crimson,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (canManage) ...[
                    const PopupMenuDivider(height: 1),
                    const PopupMenuItem<String>(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline_rounded, size: 18, color: AppTheme.crimson),
                          SizedBox(width: 10),
                          Text(
                            'Disband Team',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.crimson,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: teamAsync.when(
        loading: () => ListView(
          padding: const EdgeInsets.all(AppTheme.space16),
          children: const [
            SkeletonPlaceholder(height: 148, borderRadius: AppTheme.radiusMedium),
            SizedBox(height: AppTheme.space16),
            SkeletonPlaceholder(height: 68, borderRadius: AppTheme.radiusMedium),
            SizedBox(height: AppTheme.space8),
            SkeletonPlaceholder(height: 68, borderRadius: AppTheme.radiusMedium),
          ],
        ),
        error: (error, _) => AppErrorView(
          error: error,
          title: 'Could not load team',
          onRetry: () => ref.invalidate(teamProvider(widget.teamId)),
          onSecondaryAction: () => context.pop(),
          secondaryActionLabel: 'Back to Teams',
        ),
        data: (team) {
          final members = (team['members'] as List?) ?? const [];
          final myAthleteId = myProfileAsync.valueOrNull?['id']?.toString();
          final canManage = _isCaptain(team, myAthleteId);
          final isMember = _isMember(team, myAthleteId);
          final teamName = _cleanDisplayString(team['name']) ?? 'Team';
          final description = _cleanDisplayString(team['description']);
          final subtitle = _formatTeamSubtitle(team);
          final avatarUrl =
              _cleanDisplayString(team['avatarUrl']) ?? _cleanDisplayString(team['logoUrl']);
          final memberCount = resolveRealTeamMemberCount(team);
          final recordLabel = formatRealTeamRecordLabel(team, includePrefix: true);

              return RefreshIndicator(
                color: AppTheme.goldPrimary,
                backgroundColor: AppTheme.overlayG6Surface,
                onRefresh: () async {
                  ref.invalidate(teamProvider(widget.teamId));
                  ref.invalidate(teamChallengesProvider(widget.teamId));
                  ref.invalidate(sparringInvitesProvider(widget.teamId));
                },
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    AppTheme.space16,
                    AppTheme.space12,
                    AppTheme.space16,
                    MainShellScope.bottomClearance(context, additionalPadding: 44),
                  ),
                  children: [
                    // 1. Elevated Team Dossier Header Card (~84% obsidian charcoal scrim)
                    ElevatedActionCard(
                      backgroundColor: _kTeamHeaderObsidianScrim,
                      borderColor: canManage ? const Color(0x59D4AF5A) : _kTeamSubtleBorder,
                      padding: const EdgeInsets.all(AppTheme.space16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GripLockCrestAnimation(
                                triggerKey: (canManage || isMember) ? 1 : 0,
                                child: Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF090C12),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: canManage ? _kTeamGoldOutline : _kTeamSubtleBorder,
                                      width: 1.2,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: ArmSphereImage(
                                    imageUrl: avatarUrl,
                                    assetPath: ArmSphereAssets.teamCrestDefault,
                                    width: 56,
                                    height: 56,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppTheme.space12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            teamName,
                                            style: const TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 20,
                                              fontWeight: FontWeight.bold,
                                              color: AppTheme.textPure,
                                              height: 1.2,
                                            ),
                                          ),
                                        ),
                                        if (canManage || isMember) ...[
                                          const SizedBox(width: 8),
                                          _AthleteRolePill(
                                            label: canManage ? 'CAPTAIN' : 'MEMBER',
                                            isGold: canManage,
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.place_outlined,
                                          size: 14,
                                          color: AppTheme.goldPrimary,
                                        ),
                                        const SizedBox(width: 5),
                                        Expanded(
                                          child: Text(
                                            subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (description != null) ...[
                            const SizedBox(height: AppTheme.space12),
                            Text(
                              description,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.45,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                          if (memberCount != null || recordLabel != null) ...[
                            const SizedBox(height: AppTheme.space12),
                            const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
                            const SizedBox(height: AppTheme.space12),
                            Wrap(
                              spacing: AppTheme.space8,
                              runSpacing: AppTheme.space8,
                              children: [
                                if (memberCount != null)
                                  _SubtleStatTag(
                                    icon: Icons.groups_outlined,
                                    label: _formatMemberCountLabel(memberCount),
                                  ),
                                if (recordLabel != null)
                                  _SubtleStatTag(
                                    icon: Icons.emoji_events_outlined,
                                    label: recordLabel,
                                  ),
                              ],
                            ),
                          ],
                          // Action Slot for Block 3 Club Wars challenge actions (Entry Point A & B)
                          _TeamHeaderActionSlot(
                            teamId: widget.teamId,
                            team: team,
                            canManage: canManage,
                            isMember: isMember,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppTheme.space20),

                    // 2. Roster Section Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'ATHLETE ROSTER',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.0,
                                color: AppTheme.goldLight,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: _kTeamGoldFill,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: _kTeamGoldOutline, width: 1.0),
                              ),
                              child: Text(
                                members.length.toString(),
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.goldLight,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (canManage)
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: _busy
                                ? null
                                : () => _openAddMemberSheet(team['id'].toString()),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                              decoration: BoxDecoration(
                                color: _kTeamCardObsidianScrim,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: _kTeamGoldOutline, width: 1.0),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.person_add_alt_1_rounded,
                                    size: 14,
                                    color: AppTheme.goldPrimary,
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    '+ Add Athlete',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPure,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.space12),

                    // 3. Actionable Athlete Roster Cards
                    if (members.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(AppTheme.space24),
                        decoration: BoxDecoration(
                          color: _kTeamCardObsidianScrim,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: _kTeamSubtleBorder, width: 1.0),
                        ),
                        child: const Center(
                          child: Text(
                            'No active athletes on this roster yet.',
                            style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                          ),
                        ),
                      )
                    else
                      ...members.map((m) {
                        if (m is! Map) return const SizedBox.shrink();
                        final member = Map<String, dynamic>.from(m);
                        final athleteId = member['athleteId']?.toString() ?? '';
                        final isMe = myAthleteId != null && athleteId == myAthleteId;
                        final isMemberCaptain =
                            member['role']?.toString().toUpperCase() == 'CAPTAIN';
                        final athleteName = _cleanDisplayString(member['displayName']) ??
                            _cleanDisplayString(member['fullName']) ??
                            'Athlete';
                        final photoUrl = _cleanDisplayString(member['profilePhoto']) ??
                            _cleanDisplayString(member['avatarUrl']);
                        final statsLine = _formatAthleteWeightAndElo(member);

                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppTheme.space8),
                          child: RepaintBoundary(
                            child: ElevatedActionCard(
                              backgroundColor: _kTeamCardObsidianScrim,
                              borderColor: isMemberCaptain
                                  ? const Color(0x4DD4AF5A)
                                  : _kTeamSubtleBorder,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              onTap: athleteId.isNotEmpty
                                  ? () => context.push('/athletes/$athleteId')
                                  : null,
                              child: Row(
                                children: [
                                  // Avatar with Role Ring
                                  Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: isMemberCaptain
                                            ? _kTeamGoldOutline
                                            : _kTeamSubtleBorder,
                                        width: isMemberCaptain ? 1.5 : 1.0,
                                      ),
                                    ),
                                    child: CircleAvatar(
                                      radius: 20,
                                      backgroundColor: const Color(0xFF141822),
                                      backgroundImage:
                                          photoUrl != null ? NetworkImage(photoUrl) : null,
                                      child: photoUrl == null
                                          ? Text(
                                              athleteName.isNotEmpty
                                                  ? athleteName[0].toUpperCase()
                                                  : '?',
                                              style: TextStyle(
                                                fontFamily: AppTheme.fontDisplay,
                                                fontWeight: FontWeight.bold,
                                                color: isMemberCaptain
                                                    ? AppTheme.goldPrimary
                                                    : AppTheme.textPrimary,
                                              ),
                                            )
                                          : null,
                                    ),
                                  ),
                                  const SizedBox(width: AppTheme.space12),
                                  // Athlete Name, Single Role Indicator & Real Weight/ELO Line
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                athleteName,
                                                style: const TextStyle(
                                                  fontFamily: AppTheme.fontDisplay,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14.5,
                                                  color: AppTheme.textPure,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (isMe) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 5,
                                                  vertical: 1.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(0x1AFFFFFF),
                                                  borderRadius: BorderRadius.circular(4),
                                                  border: Border.all(
                                                    color: _kTeamSubtleBorder,
                                                    width: 1.0,
                                                  ),
                                                ),
                                                child: const Text(
                                                  'YOU',
                                                  style: TextStyle(
                                                    fontFamily: AppTheme.fontDisplay,
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.bold,
                                                    color: AppTheme.textSecondary,
                                                  ),
                                                ),
                                              ),
                                            ],
                                            const SizedBox(width: 6),
                                            if (isMemberCaptain)
                                              const _AthleteRolePill(
                                                label: 'CAPTAIN',
                                                isGold: true,
                                              )
                                            else
                                              const Text(
                                                'Member',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w500,
                                                  color: AppTheme.textMuted,
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          statsLine,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.textSecondary,
                                            fontFeatures: [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (canManage && !isMe)
                                    PopupMenuButton<String>(
                                      tooltip: 'Athlete Options',
                                      icon: const Icon(
                                        Icons.more_vert_rounded,
                                        color: AppTheme.textSecondary,
                                        size: 20,
                                      ),
                                      color: AppTheme.overlayG6Surface,
                                      elevation: 10,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        side: const BorderSide(
                                          color: AppTheme.overlayG6Border,
                                          width: 1.0,
                                        ),
                                      ),
                                      onSelected: _busy
                                          ? null
                                          : (action) {
                                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                                if (!mounted) return;
                                                if (action == 'toggle_role') {
                                                  _confirmToggleRole(member);
                                                } else if (action == 'remove') {
                                                  _confirmRemove(member);
                                                }
                                              });
                                            },
                                      itemBuilder: (context) => [
                                        PopupMenuItem<String>(
                                          value: 'toggle_role',
                                          child: Row(
                                            children: [
                                              Icon(
                                                isMemberCaptain
                                                    ? Icons.shield_outlined
                                                    : Icons.shield_rounded,
                                                size: 17,
                                                color: AppTheme.goldPrimary,
                                              ),
                                              const SizedBox(width: 10),
                                              Text(
                                                isMemberCaptain
                                                    ? 'Demote from Captain'
                                                    : 'Promote to Captain',
                                                style: const TextStyle(
                                                  fontFamily: AppTheme.fontDisplay,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppTheme.textPrimary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const PopupMenuDivider(height: 1),
                                        const PopupMenuItem<String>(
                                          value: 'remove',
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.person_remove_outlined,
                                                size: 17,
                                                color: AppTheme.crimson,
                                              ),
                                              SizedBox(width: 10),
                                              Text(
                                                'Remove Member',
                                                style: TextStyle(
                                                  fontFamily: AppTheme.fontDisplay,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppTheme.crimson,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    )
                                  else
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: AppTheme.textMuted,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),

                    // 4. Team Challenges (Club Wars) Section — visible to captains, members, and visitors
                    const SizedBox(height: AppTheme.space20),
                    _InterTeamChallengesSection(
                      teamId: widget.teamId,
                      team: team,
                      canManage: canManage,
                      busy: _busy,
                      sparringInvitesAsync: sparringInvitesAsync,
                      onOpenInviteSheet: () => _openSendSparringInviteSheet(team),
                      onRunAction: _run,
                    ),
                  ],
                ),
              );
            },
          ),
    );
  }
}

/// Clean modular action slot inside Team Dossier Header for Block 3 Club Wars:
/// - Entry Point A: Captain viewing own team -> "Challenge a Team"
/// - Entry Point B: Captain of another team viewing a rival team -> "Challenge [Team Name]"
class _TeamHeaderActionSlot extends ConsumerWidget {
  final String teamId;
  final Map<String, dynamic> team;
  final bool canManage;
  final bool isMember;

  const _TeamHeaderActionSlot({
    required this.teamId,
    required this.team,
    required this.canManage,
    required this.isMember,
  });

  void _openRivalChallenge(
    BuildContext context,
    List<Map<String, dynamic>> captainTeams,
  ) {
    HapticFeedback.lightImpact();
    if (captainTeams.length == 1) {
      final myCaptainTeamId = captainTeams.first['id']?.toString() ?? '';
      if (myCaptainTeamId.isEmpty) return;
      context.push(
        '/teams/$myCaptainTeamId/challenge/create',
        extra: <String, dynamic>{
          'opponentTeamId': teamId,
          'opponentTeam': team,
        },
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (_) => _SelectChallengerTeamSheet(
        captainTeams: captainTeams,
        opponentTeamId: teamId,
        opponentTeam: team,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final teamName = _cleanDisplayString(team['name']) ?? 'Team';

    if (canManage) {
      return Padding(
        padding: const EdgeInsets.only(top: AppTheme.space12),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const ValueKey('dossier_header_challenge_a_team_btn'),
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0xCC18150E),
              foregroundColor: AppTheme.textPure,
              side: const BorderSide(color: _kTeamGoldOutline, width: 1.2),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () {
              HapticFeedback.lightImpact();
              context.push('/teams/$teamId/challenge/create');
            },
            icon: const Icon(
              Icons.shield_outlined,
              size: 17,
              color: AppTheme.goldPrimary,
            ),
            label: const Text(
              'Challenge a Team',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPure,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ),
      );
    }

    if (!isMember) {
      final myTeamsAsync = ref.watch(myTeamsProvider);
      final myTeams = myTeamsAsync.valueOrNull ?? const [];
      final captainTeams = myTeams.where((t) {
        final tId = t['id']?.toString() ?? '';
        final role = (t['role']?.toString() ?? '').toUpperCase();
        return tId.isNotEmpty && tId != teamId && role == 'CAPTAIN';
      }).toList();

      if (captainTeams.isNotEmpty) {
        return Padding(
          padding: const EdgeInsets.only(top: AppTheme.space12),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey('dossier_header_challenge_rival_btn'),
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xCC18150E),
                foregroundColor: AppTheme.textPure,
                side: const BorderSide(color: _kTeamGoldOutline, width: 1.2),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => _openRivalChallenge(context, captainTeams),
              icon: const Icon(
                Icons.shield_outlined,
                size: 17,
                color: AppTheme.goldPrimary,
              ),
              label: Text(
                'Challenge $teamName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPure,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ),
        );
      }
    }

    return const SizedBox.shrink();
  }
}

/// Compact opaque G6 modal sheet shown when a multi-team Captain taps "Challenge [Team Name]"
/// on a rival team's Dossier.
class _SelectChallengerTeamSheet extends StatelessWidget {
  final List<Map<String, dynamic>> captainTeams;
  final String opponentTeamId;
  final Map<String, dynamic> opponentTeam;

  const _SelectChallengerTeamSheet({
    required this.captainTeams,
    required this.opponentTeamId,
    required this.opponentTeam,
  });

  @override
  Widget build(BuildContext context) {
    final opponentName = _cleanDisplayString(opponentTeam['name']) ?? 'Opponent Team';
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.overlayG6Surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: AppTheme.overlayG6Border, width: 1.2),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        AppTheme.space16,
        AppTheme.space12,
        AppTheme.space16,
        MediaQuery.of(context).padding.bottom + AppTheme.space20,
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
                color: const Color(0x3DFFFFFF),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: AppTheme.space16),
          const Text(
            'Select Your Team to Issue Challenge',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPure,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Choose which team you are representing against $opponentName.',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: AppTheme.space16),
          ...captainTeams.map((cTeam) {
            final cTeamId = cTeam['id']?.toString() ?? '';
            final cTeamName = _cleanDisplayString(cTeam['name']) ?? 'Team';
            final cAvatar =
                _cleanDisplayString(cTeam['avatarUrl']) ?? _cleanDisplayString(cTeam['logoUrl']);
            final cSubtitle = _formatTeamSubtitle(cTeam);
            return Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.space8),
              child: ElevatedActionCard(
                backgroundColor: _kTeamCardObsidianScrim,
                borderColor: _kTeamGoldOutline,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () {
                  Navigator.of(context).pop();
                  context.push(
                    '/teams/$cTeamId/challenge/create',
                    extra: <String, dynamic>{
                      'opponentTeamId': opponentTeamId,
                      'opponentTeam': opponentTeam,
                    },
                  );
                },
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFF090C12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _kTeamGoldOutline, width: 1.0),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: ArmSphereImage(
                        imageUrl: cAvatar,
                        assetPath: ArmSphereAssets.teamCrestDefault,
                        width: 40,
                        height: 40,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cTeamName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPure,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            cSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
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
            );
          }),
        ],
      ),
    );
  }
}

/// Upgraded TEAM CHALLENGES (CLUB WARS) section replacing the old basic sparring invites placeholder.
class _InterTeamChallengesSection extends ConsumerWidget {
  final String teamId;
  final Map<String, dynamic> team;
  final bool canManage;
  final bool busy;
  final AsyncValue<List<Map<String, dynamic>>> sparringInvitesAsync;
  final VoidCallback onOpenInviteSheet;
  final Future<void> Function(Future<void> Function() action, {String? successMessage}) onRunAction;

  const _InterTeamChallengesSection({
    required this.teamId,
    required this.team,
    required this.canManage,
    required this.busy,
    required this.sparringInvitesAsync,
    required this.onOpenInviteSheet,
    required this.onRunAction,
  });

  static int _statusSortBucket(String rawStatus) {
    final s = rawStatus.toUpperCase();
    // 1. Action Needed / Incoming Invites
    if (s == 'PENDING_MATCHUP' ||
        s == 'PENDING_MIRROR' ||
        s == 'COUNTER_PROPOSED' ||
        s == 'SCHEDULE_PROPOSED' ||
        s == 'SCORECARD_PENDING') {
      return 0;
    }
    // 2. Active / Scheduled Wars
    if (s == 'LINEUP_LOCKED' || s == 'SCHEDULED' || s == 'IN_PROGRESS') {
      return 1;
    }
    // 3. Recent Completed / Past Results
    return 2;
  }

  static String _formatStatusPillLabel(Map<String, dynamic> challenge) {
    final status = (challenge['status']?.toString() ?? 'PENDING_MATCHUP').toUpperCase();
    final cScore = _extractInt(challenge['challengerScore']);
    final oScore = _extractInt(challenge['opponentScore']);
    switch (status) {
      case 'PENDING_MIRROR':
      case 'PENDING_MATCHUP':
        return 'Matchup Needed';
      case 'COUNTER_PROPOSED':
        return 'Counter Proposed';
      case 'LINEUP_LOCKED':
        return 'Lineup Locked';
      case 'SCHEDULE_PROPOSED':
        return 'Schedule Proposed';
      case 'SCHEDULED':
        return 'Scheduled';
      case 'IN_PROGRESS':
        return 'Live • $cScore–$oScore';
      case 'SCORECARD_PENDING':
        return 'Confirm Scorecard';
      case 'COMPLETED':
        return 'Completed • $cScore–$oScore';
      case 'DECLINED':
        return 'Declined';
      case 'CANCELLED':
        return 'Cancelled';
      default:
        return status.replaceAll('_', ' ');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final challengesAsync = ref.watch(teamChallengesProvider(teamId));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'TEAM CHALLENGES (CLUB WARS)',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                  color: AppTheme.goldLight,
                ),
              ),
            ),
            if (canManage)
              InkWell(
                key: const ValueKey('section_challenge_a_team_btn'),
                borderRadius: BorderRadius.circular(999),
                onTap: busy
                    ? null
                    : () {
                        HapticFeedback.lightImpact();
                        context.push('/teams/$teamId/challenge/create');
                      },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: _kTeamCardObsidianScrim,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _kTeamGoldOutline, width: 1.0),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 14,
                        color: AppTheme.goldPrimary,
                      ),
                      SizedBox(width: 6),
                      Text(
                        '+ Challenge a Team',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPure,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppTheme.space12),
        challengesAsync.when(
          loading: () => const SkeletonPlaceholder(
            height: 88,
            borderRadius: AppTheme.radiusMedium,
          ),
          error: (err, _) => ElevatedActionCard(
            backgroundColor: _kTeamCardObsidianScrim,
            padding: const EdgeInsets.all(AppTheme.space12),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 16, color: AppTheme.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppErrorFormatter.format(err),
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(teamChallengesProvider(teamId)),
                  child: const Text('Retry', style: TextStyle(color: AppTheme.goldPrimary)),
                ),
              ],
            ),
          ),
          data: (challenges) {
            if (challenges.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(AppTheme.space16),
                decoration: BoxDecoration(
                  color: _kTeamCardObsidianScrim,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _kTeamSubtleBorder, width: 1.0),
                ),
                child: const Text(
                  'No club wars yet. Challenge a rival team to build a fight card.',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5, height: 1.45),
                ),
              );
            }

            final sorted = List<Map<String, dynamic>>.from(challenges)
              ..sort((a, b) {
                final bucketA = _statusSortBucket(a['status']?.toString() ?? '');
                final bucketB = _statusSortBucket(b['status']?.toString() ?? '');
                if (bucketA != bucketB) return bucketA.compareTo(bucketB);
                final dateA = a['updatedAt']?.toString() ?? a['createdAt']?.toString() ?? '';
                final dateB = b['updatedAt']?.toString() ?? b['createdAt']?.toString() ?? '';
                return dateB.compareTo(dateA);
              });

            return Column(
              children: sorted.map((challenge) {
                final challengeId = challenge['id']?.toString() ?? '';
                final status =
                    (challenge['status']?.toString() ?? 'PENDING_MATCHUP').toUpperCase();
                final mode = (challenge['mode']?.toString() ?? 'FRIENDLY').toUpperCase();
                final isOfficial = mode == 'OFFICIAL_RATED';

                final challengerTeamMap = challenge['challengerTeam'] is Map
                    ? Map<String, dynamic>.from(challenge['challengerTeam'] as Map)
                    : null;
                final opponentTeamMap = challenge['opponentTeam'] is Map
                    ? Map<String, dynamic>.from(challenge['opponentTeam'] as Map)
                    : null;

                final challengerName = _cleanDisplayString(challenge['challengerTeamName']) ??
                    _cleanDisplayString(challengerTeamMap?['name']) ??
                    'Challenger Team';
                final opponentName = _cleanDisplayString(challenge['opponentTeamName']) ??
                    _cleanDisplayString(opponentTeamMap?['name']) ??
                    'Opponent Team';

                final boutsList = challenge['bouts'] is List ? (challenge['bouts'] as List) : null;
                final boutCount = boutsList != null
                    ? boutsList.length
                    : _extractInt(
                        challenge['boutCount'] ?? challenge['totalBouts'],
                        fallback: 0,
                      );
                final boutCountText = boutCount == 1 ? '1 Bout' : '$boutCount Bouts';
                final modeText = isOfficial ? 'Official Rated' : 'Friendly War';
                final statusLabel = _formatStatusPillLabel(challenge);

                final isActionNeeded = _statusSortBucket(status) == 0;
                final isNegative = status == 'DECLINED' || status == 'CANCELLED';

                return Padding(
                  padding: const EdgeInsets.only(bottom: AppTheme.space8),
                  child: RepaintBoundary(
                    child: ElevatedActionCard(
                      backgroundColor: _kTeamCardObsidianScrim,
                      borderColor: isActionNeeded ? _kTeamGoldOutline : _kTeamSubtleBorder,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onTap: challengeId.isNotEmpty
                          ? () => context.push('/team-challenges/$challengeId')
                          : null,
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: isOfficial ? _kTeamGoldFill : const Color(0x14FFFFFF),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isOfficial ? _kTeamGoldOutline : _kTeamSubtleBorder,
                                width: 1.0,
                              ),
                            ),
                            child: Icon(
                              isOfficial ? Icons.verified_outlined : Icons.shield_outlined,
                              size: 18,
                              color: isOfficial ? AppTheme.goldPrimary : AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$challengerName vs. $opponentName',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: AppTheme.textPure,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '$boutCountText • $modeText',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: isNegative
                                  ? const Color(0x22E23B3B)
                                  : (isActionNeeded ? _kTeamGoldFill : const Color(0x18FFFFFF)),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isNegative
                                    ? const Color(0x66E23B3B)
                                    : (isActionNeeded ? _kTeamGoldOutline : _kTeamSubtleBorder),
                                width: 1.0,
                              ),
                            ),
                            child: Text(
                              statusLabel,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: isNegative
                                    ? AppTheme.crimson
                                    : (isActionNeeded
                                        ? AppTheme.goldLight
                                        : AppTheme.textSecondary),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: AppTheme.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}

/// Opaque G6 bottom sheet to edit team metadata (name, city/location, bio/motto).
class _EditTeamSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> team;

  const _EditTeamSheet({required this.team});

  @override
  ConsumerState<_EditTeamSheet> createState() => _EditTeamSheetState();
}

class _EditTeamSheetState extends ConsumerState<_EditTeamSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _cityController;
  late final TextEditingController _descriptionController;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: _cleanDisplayString(widget.team['name']) ?? '',
    );
    _cityController = TextEditingController(
      text: _cleanDisplayString(widget.team['city']) ?? '',
    );
    _descriptionController = TextEditingController(
      text: _cleanDisplayString(widget.team['description']) ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _cityController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.length < 2 || _busy) return;
    setState(() => _busy = true);
    try {
      final teamId = widget.team['id'].toString();
      await ref.read(teamProvider(teamId).notifier).updateTeam({
        'name': name,
        'city': _cityController.text.trim(),
        'description': _descriptionController.text.trim(),
      });
      if (mounted) {
        HapticFeedback.mediumImpact();
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('Team details updated'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CrystalModalSheet(
      title: 'Edit Team',
      subtitle: 'Update team name, location & bio',
      headerIcon: Icons.shield_outlined,
      useObsidianGoldPrimary: true,
      secondaryActionLabel: 'Cancel',
      primaryActionLabel: 'Save Changes',
      primaryActionIcon: Icons.check_rounded,
      isPrimaryLoading: _busy,
      onPrimaryAction: _busy
          ? null
          : () {
              CrystalModalSheet.unfocusActiveInput(context);
              _save();
            },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _nameController,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Team Name',
              hintText: 'e.g. Grip Crushers',
              prefixIcon: Icons.groups_outlined,
            ),
          ),
          const SizedBox(height: AppTheme.space12),
          TextField(
            controller: _cityController,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'City / Location',
              hintText: 'e.g. Lahore, Charsadda, Karachi',
              prefixIcon: Icons.place_outlined,
            ),
          ),
          const SizedBox(height: AppTheme.space12),
          TextField(
            controller: _descriptionController,
            maxLines: 3,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Team Bio / Motto',
              hintText: 'Training schedule, pulling style, or team motto...',
            ),
          ),
        ],
      ),
    );
  }
}

/// Opaque G6 bottom sheet for a captain to invite another club/team to table practice.
class _SendSparringInviteSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> senderTeam;

  const _SendSparringInviteSheet({required this.senderTeam});

  @override
  ConsumerState<_SendSparringInviteSheet> createState() => _SendSparringInviteSheetState();
}

class _SendSparringInviteSheetState extends ConsumerState<_SendSparringInviteSheet> {
  final _titleController = TextEditingController();
  final _locationController = TextEditingController();
  final _descriptionController = TextEditingController();
  String? _recipientTeamId;
  bool _busy = false;

  @override
  void dispose() {
    _titleController.dispose();
    _locationController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final senderTeamId = widget.senderTeam['id']?.toString() ?? '';
    final recipientTeamId = _recipientTeamId;
    final title = _titleController.text.trim();
    if (recipientTeamId == null || title.length < 3 || _busy) return;

    setState(() => _busy = true);
    try {
      final notes = _descriptionController.text.trim();
      final combinedMessage = notes.isNotEmpty ? '$title — $notes' : title;
      await ref.read(sparringInvitesProvider(senderTeamId).notifier).createInvite({
        'senderTeamId': senderTeamId,
        'recipientTeamId': recipientTeamId,
        'message': combinedMessage,
        if (_locationController.text.trim().isNotEmpty)
          'location': _locationController.text.trim(),
      });
      if (mounted) {
        HapticFeedback.mediumImpact();
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('Sparring invite sent to opponent captain'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final teamsAsync = ref.watch(teamsDirectoryProvider(null));
    final senderTeamId = widget.senderTeam['id']?.toString();

    return CrystalModalSheet(
      title: 'Sparring Invite',
      subtitle: 'Invite another club to table practice',
      headerIcon: Icons.sports_kabaddi_rounded,
      useObsidianGoldPrimary: true,
      secondaryActionLabel: 'Cancel',
      primaryActionLabel: 'Send Invite',
      primaryActionIcon: Icons.send_rounded,
      isPrimaryLoading: _busy,
      onPrimaryAction: _busy
          ? null
          : () {
              CrystalModalSheet.unfocusActiveInput(context);
              _submit();
            },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          teamsAsync.when(
            loading: () => const LinearProgressIndicator(color: AppTheme.goldPrimary),
            error: (err, _) => Text(
              AppErrorFormatter.format(err),
              style: const TextStyle(color: AppTheme.error, fontSize: 12),
            ),
            data: (allTeams) {
              final opponents = allTeams
                  .where((t) => t['id']?.toString() != senderTeamId)
                  .toList();
              return DropdownButtonFormField<String>(
                initialValue: _recipientTeamId,
                dropdownColor: AppTheme.overlayG6Surface,
                onTap: () => CrystalModalSheet.unfocusActiveInput(context),
                style: const TextStyle(color: AppTheme.textPrimary),
                decoration: CrystalModalSheet.inputDecoration(
                  labelText: 'Opponent Team',
                ),
                items: opponents
                    .map((t) => DropdownMenuItem(
                          value: t['id']?.toString(),
                          child: Text(t['name']?.toString() ?? 'Team'),
                        ))
                    .toList(),
                onChanged: (val) {
                  CrystalModalSheet.unfocusActiveInput(context);
                  setState(() => _recipientTeamId = val);
                },
              );
            },
          ),
          const SizedBox(height: AppTheme.space12),
          TextField(
            controller: _titleController,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Session Title',
              hintText: 'e.g. Friday Night Table Practice',
            ),
          ),
          const SizedBox(height: AppTheme.space12),
          TextField(
            controller: _locationController,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Location / Gym',
              hintText: 'e.g. Iron Grip Gym, Lahore',
              prefixIcon: Icons.place_outlined,
            ),
          ),
          const SizedBox(height: AppTheme.space12),
          TextField(
            controller: _descriptionController,
            maxLines: 2,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Notes & Weight Classes',
              hintText: 'Preferred arms, weight brackets, or session time...',
            ),
          ),
        ],
      ),
    );
  }
}

/// Opaque G6 bottom sheet to search athletes and recruit one to the team roster.
class _AddMemberSheet extends ConsumerStatefulWidget {
  final String teamId;

  const _AddMemberSheet({required this.teamId});

  @override
  ConsumerState<_AddMemberSheet> createState() => _AddMemberSheetState();
}

class _AddMemberSheetState extends ConsumerState<_AddMemberSheet> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  Map<String, dynamic>? _selected;
  String _role = 'MEMBER';
  bool _busy = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      ref.read(athleteSearchQueryProvider.notifier).state = value.trim();
    });
  }

  Future<void> _addSelected() async {
    final selected = _selected;
    if (selected == null || _busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(teamProvider(widget.teamId).notifier)
          .addMember(selected['id'].toString(), _role);
      if (mounted) {
        HapticFeedback.mediumImpact();
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('${selected['displayName']} added to the team'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(content: Text(e.detail), backgroundColor: AppTheme.error),
        );
      }
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final resultsAsync = ref.watch(athleteSearchProvider);

    return CrystalModalSheet(
      title: 'Recruit Athlete',
      subtitle: 'Search registered athletes by name',
      headerIcon: Icons.person_add_alt_1_rounded,
      useObsidianGoldPrimary: true,
      secondaryActionLabel: 'Cancel',
      primaryActionLabel: _selected != null ? 'Add to Roster' : null,
      primaryActionIcon: Icons.check_rounded,
      isPrimaryLoading: _busy,
      onPrimaryAction: (_selected != null && !_busy)
          ? () {
              CrystalModalSheet.unfocusActiveInput(context);
              _addSelected();
            }
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchController,
            autofocus: true,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Search Athlete',
              hintText: 'Type athlete name or city...',
              prefixIcon: Icons.search_rounded,
            ),
            onChanged: _onQueryChanged,
          ),
          const SizedBox(height: AppTheme.space12),
          if (_selected != null) ...[
            ElevatedActionCard(
              backgroundColor: _kTeamCardObsidianScrim,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              borderColor: _kTeamGoldOutline,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _cleanDisplayString(_selected!['displayName']) ?? 'Athlete',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPure,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Selected for roster',
                          style: TextStyle(fontSize: 11, color: AppTheme.goldLight),
                        ),
                      ],
                    ),
                  ),
                  _RoleSelectionTogglePill(
                    label: 'MEMBER',
                    isSelected: _role == 'MEMBER',
                    onTap: () {
                      CrystalModalSheet.unfocusActiveInput(context);
                      setState(() => _role = 'MEMBER');
                    },
                  ),
                  const SizedBox(width: 6),
                  _RoleSelectionTogglePill(
                    label: 'CAPTAIN',
                    isSelected: _role == 'CAPTAIN',
                    onTap: () {
                      CrystalModalSheet.unfocusActiveInput(context);
                      setState(() => _role = 'CAPTAIN');
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTheme.space12),
          ],
          SizedBox(
            height: 240,
            child: resultsAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppTheme.goldPrimary),
              ),
              error: (error, _) => Center(
                child: Text(
                  AppErrorFormatter.format(error),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.error),
                ),
              ),
              data: (results) {
                if (results.isEmpty) {
                  return const Center(
                    child: Text(
                      'No matching athletes found.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                  );
                }
                return ListView.separated(
                  shrinkWrap: true,
                  itemCount: results.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final a = results[index];
                    final isChosen = _selected?['id']?.toString() == a['id']?.toString();
                    final name = _cleanDisplayString(a['displayName']) ?? 'Athlete';
                    final photo = _cleanDisplayString(a['profilePhoto']);
                    final subtitleParts = <String>[];
                    final city =
                        _cleanDisplayString(a['city']) ?? _cleanDisplayString(a['province']);
                    final weightClass = _cleanDisplayString(a['weightClass']);
                    if (weightClass != null) subtitleParts.add(weightClass);
                    if (city != null) subtitleParts.add(city);

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        CrystalModalSheet.unfocusActiveInput(context);
                        HapticFeedback.selectionClick();
                        setState(() {
                          _selected = a;
                          _searchController.text = name;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isChosen ? _kTeamGoldFill : const Color(0x12FFFFFF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isChosen ? _kTeamGoldOutline : _kTeamSubtleBorder,
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: AppTheme.elevatedSurface,
                              backgroundImage: photo != null ? NetworkImage(photo) : null,
                              child: photo == null
                                  ? Text(
                                      name.isNotEmpty ? name[0].toUpperCase() : '?',
                                      style: const TextStyle(
                                        color: AppTheme.textPrimary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: const TextStyle(
                                      color: AppTheme.textPure,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  if (subtitleParts.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      subtitleParts.join(' • '),
                                      style: const TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Icon(
                              isChosen ? Icons.check_circle_rounded : Icons.add_circle_outline,
                              color: AppTheme.goldPrimary,
                              size: 20,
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
        ],
      ),
    );
  }
}

class _RoleSelectionTogglePill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _RoleSelectionTogglePill({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0x33D4AF5A) : const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? _kTeamGoldOutline : _kTeamSubtleBorder,
            width: 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: isSelected ? AppTheme.textPure : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Create Team Screen — creates a real team via POST /social/teams.
/// The creator automatically becomes CAPTAIN (backend contract).
class CreateTeamScreen extends ConsumerStatefulWidget {
  const CreateTeamScreen({super.key});

  @override
  ConsumerState<CreateTeamScreen> createState() => _CreateTeamScreenState();
}

class _CreateTeamScreenState extends ConsumerState<CreateTeamScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _cityController = TextEditingController();
  final _descriptionController = TextEditingController();
  DateTime? _foundedAt;
  String? _clubId;
  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _cityController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickFoundedDate() async {
    HapticFeedback.lightImpact();
    final picked = await showDatePicker(
      context: context,
      initialDate: _foundedAt ?? DateTime.now(),
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppTheme.goldPrimary,
              surface: AppTheme.overlayG6Surface,
              onSurface: AppTheme.textPure,
            ),
            dialogTheme: const DialogThemeData(
              backgroundColor: AppTheme.overlayG6Surface,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) setState(() => _foundedAt = picked);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isLoading) return;

    setState(() => _isLoading = true);

    try {
      final payload = <String, dynamic>{
        'name': _nameController.text.trim(),
        if (_cityController.text.trim().isNotEmpty)
          'city': _cityController.text.trim(),
        if (_descriptionController.text.trim().isNotEmpty)
          'description': _descriptionController.text.trim(),
        if (_foundedAt != null) 'foundedAt': _foundedAt!.toIso8601String(),
        if (_clubId != null) 'clubId': _clubId,
      };

      final newTeam =
          await ref.read(teamCreationProvider.notifier).createTeam(payload);

      ref.invalidate(myTeamsProvider);
      ref.invalidate(exploreTeamsProvider);
      ref.invalidate(athleteProfileProvider);

      if (mounted) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('${newTeam['name']} created — you are now Team Captain.'),
            backgroundColor: AppTheme.success,
          ),
        );
        context.replace('/teams/${newTeam['id']}');
      }
    } on ApiException catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _showCreateClubDialog() async {
    final clubNameCtrl = TextEditingController();
    final clubCityCtrl = TextEditingController();
    String selectedProvince = ArmSphereMapConfig.pakistanProvinces.first;
    double? clubLat;
    double? clubLng;
    String? resolvedAddress;
    bool creatingClub = false;
    final dialogFormKey = GlobalKey<FormState>();

    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppTheme.overlayG6Surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                side: const BorderSide(color: AppTheme.overlayG6Border, width: 1.0),
              ),
              title: const Text(
                'Register New Club / Gym',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              content: SingleChildScrollView(
                child: Form(
                  key: dialogFormKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: clubNameCtrl,
                        style: const TextStyle(color: AppTheme.textPrimary),
                        decoration: const InputDecoration(
                          labelText: 'Club / Gym Name *',
                          hintText: 'e.g. Lahore Iron Table Club',
                        ),
                        validator: (v) =>
                            (v == null || v.trim().length < 2) ? 'Enter a club name' : null,
                      ),
                      const SizedBox(height: 12),
                      ArmSphereLocationFieldCard(
                        title: 'Pin Club / Gym Location',
                        subtitle:
                            'Pin your training table location to appear on ArmSphere Radar',
                        latitude: clubLat,
                        longitude: clubLng,
                        resolvedAddress: resolvedAddress,
                        onPickLocation: () async {
                          final picked = await ArmSphereLocationPicker.show(
                            ctx,
                            title: 'Pin Club / Gym Location',
                            initialLatitude: clubLat,
                            initialLongitude: clubLng,
                            initialLabel: resolvedAddress ?? clubCityCtrl.text,
                          );
                          if (picked == null || !ctx.mounted) return;
                          final normProv = ArmSphereMapConfig.normalizeProvince(
                            picked.province,
                            fallbackCity: picked.city,
                          );
                          setDialogState(() {
                            clubLat = picked.latitude;
                            clubLng = picked.longitude;
                            resolvedAddress = picked.formattedAddress;
                            if (picked.city.trim().isNotEmpty) {
                              clubCityCtrl.text = picked.city.trim();
                            }
                            if (ArmSphereMapConfig.pakistanProvinces.contains(normProv)) {
                              selectedProvince = normProv;
                            }
                          });
                        },
                        onClear: () {
                          setDialogState(() {
                            clubLat = null;
                            clubLng = null;
                            resolvedAddress = null;
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: selectedProvince,
                        dropdownColor: AppTheme.overlayG6Surface,
                        style: const TextStyle(color: AppTheme.textPrimary),
                        decoration: const InputDecoration(labelText: 'Province *'),
                        items: ArmSphereMapConfig.pakistanProvinces
                            .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDialogState(() => selectedProvince = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: clubCityCtrl,
                        style: const TextStyle(color: AppTheme.textPrimary),
                        decoration: const InputDecoration(
                          labelText: 'City *',
                          hintText: 'e.g. Lahore',
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'City is required' : null,
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: creatingClub ? null : () => Navigator.of(ctx).pop(),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                ),
                OutlinedButton(
                  onPressed: creatingClub
                      ? null
                      : () async {
                          if (!dialogFormKey.currentState!.validate()) return;
                          setDialogState(() => creatingClub = true);
                          try {
                            final club =
                                await ref.read(athleteRepositoryProvider).createClub(
                                      name: clubNameCtrl.text.trim(),
                                      city: clubCityCtrl.text.trim(),
                                      province: selectedProvince,
                                      latitude: clubLat,
                                      longitude: clubLng,
                                    );
                            if (ctx.mounted) {
                              Navigator.of(ctx).pop(club);
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setDialogState(() => creatingClub = false);
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                CrystalSnackBar(
                                  content: Text(AppErrorFormatter.format(e)),
                                  backgroundColor: AppTheme.error,
                                ),
                              );
                            }
                          }
                        },
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xCC18150E),
                    foregroundColor: AppTheme.textPure,
                    side: const BorderSide(color: _kTeamGoldOutline, width: 1.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: creatingClub
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppTheme.goldPrimary,
                          ),
                        )
                      : const Text(
                          'Register Club',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );

    clubNameCtrl.dispose();
    clubCityCtrl.dispose();

    if (created != null && mounted) {
      ref.invalidate(clubsProvider);
      final newClubId = created['id']?.toString();
      if (newClubId != null && newClubId.isNotEmpty && created['queuedOffline'] != true) {
        setState(() => _clubId = newClubId);
      }
      final createdCity = _cleanDisplayString(created['city']);
      if (createdCity != null && _cityController.text.trim().isEmpty) {
        _cityController.text = createdCity;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            created['queuedOffline'] == true
                ? 'Club saved offline — will sync automatically when back online.'
                : '${created['name'] ?? 'Club'} registered and selected.',
          ),
          backgroundColor: AppTheme.success,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final clubsAsync = ref.watch(clubsProvider);

    return StickyFormScaffold(
      stageDomain: ArmSphereStageDomain.teams,
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: const CrystalBackButton(fallbackRoute: '/teams'),
        title: const Text(
          'Create Team',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPrimary,
          ),
        ),
      ),
      primaryActionLabel: 'Create Team',
      primaryActionIcon: Icons.shield_outlined,
      isLoading: _isLoading,
      onPrimaryAction: _isLoading ? null : _submit,
      formKey: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedActionCard(
            backgroundColor: _kTeamCardObsidianScrim,
            padding: const EdgeInsets.all(AppTheme.space16),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.shield_outlined, color: AppTheme.goldPrimary, size: 18),
                    SizedBox(width: 8),
                    Text(
                      'TEAM DOSSIER SETUP',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                        color: AppTheme.goldLight,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                Text(
                  'Create a team roster for club practices, local pullers, and inter-team challenges. As founder, you start as Team Captain.',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.space16),

          ElevatedActionCard(
            backgroundColor: _kTeamCardObsidianScrim,
            padding: const EdgeInsets.all(AppTheme.space16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nameController,
                  style: const TextStyle(color: AppTheme.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Team Name',
                    labelStyle: const TextStyle(color: AppTheme.textSecondary),
                    hintText: 'e.g. Lahore Iron Grip',
                    hintStyle: const TextStyle(color: AppTheme.textMuted),
                    filled: true,
                    fillColor: const Color(0x12FFFFFF),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      borderSide: const BorderSide(color: _kTeamSubtleBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      borderSide: const BorderSide(color: _kTeamSubtleBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      borderSide: const BorderSide(color: AppTheme.goldPrimary),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().length < 2) {
                      return 'Name must be at least 2 characters';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppTheme.space16),

                TextFormField(
                  controller: _cityController,
                  style: const TextStyle(color: AppTheme.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'City / Location (optional)',
                    labelStyle: const TextStyle(color: AppTheme.textSecondary),
                    hintText: 'e.g. Lahore, Charsadda, Karachi',
                    hintStyle: const TextStyle(color: AppTheme.textMuted),
                    prefixIcon: const Icon(
                      Icons.place_outlined,
                      size: 18,
                      color: AppTheme.textSecondary,
                    ),
                    filled: true,
                    fillColor: const Color(0x12FFFFFF),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      borderSide: const BorderSide(color: _kTeamSubtleBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      borderSide: const BorderSide(color: _kTeamSubtleBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      borderSide: const BorderSide(color: AppTheme.goldPrimary),
                    ),
                  ),
                ),
                const SizedBox(height: AppTheme.space16),

                TextFormField(
                  controller: _descriptionController,
                  maxLines: 3,
                  style: const TextStyle(color: AppTheme.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Team Bio / Motto (optional)',
                    labelStyle: const TextStyle(color: AppTheme.textSecondary),
                    hintText: 'Training philosophy, pulling style, or club goals...',
                    hintStyle: const TextStyle(color: AppTheme.textMuted),
                    filled: true,
                    fillColor: const Color(0x12FFFFFF),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      borderSide: const BorderSide(color: _kTeamSubtleBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      borderSide: const BorderSide(color: _kTeamSubtleBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      borderSide: const BorderSide(color: AppTheme.goldPrimary),
                    ),
                  ),
                ),
                const SizedBox(height: AppTheme.space16),

                clubsAsync.when(
                  loading: () => const LinearProgressIndicator(
                    minHeight: 2,
                    color: AppTheme.goldPrimary,
                  ),
                  error: (error, _) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0x12FFFFFF),
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      border: Border.all(color: _kTeamSubtleBorder, width: 1.0),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline, size: 16, color: AppTheme.textMuted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            AppErrorFormatter.format(error),
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                          ),
                        ),
                        TextButton(
                          onPressed: () => ref.invalidate(clubsProvider),
                          child: const Text(
                            'Retry',
                            style: TextStyle(
                              color: AppTheme.goldPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  data: (clubs) => DropdownButtonFormField<String>(
                    initialValue: _clubId,
                    dropdownColor: AppTheme.overlayG6Surface,
                    style: const TextStyle(color: AppTheme.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Affiliated Club (optional)',
                      labelStyle: const TextStyle(color: AppTheme.textSecondary),
                      filled: true,
                      fillColor: const Color(0x12FFFFFF),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                        borderSide: const BorderSide(color: _kTeamSubtleBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                        borderSide: const BorderSide(color: _kTeamSubtleBorder),
                      ),
                    ),
                    items: clubs
                        .map((c) => DropdownMenuItem(
                              value: c['id']?.toString(),
                              child: Text(c['name']?.toString() ?? 'Club'),
                            ))
                        .toList(),
                    onChanged: (value) => setState(() => _clubId = value),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _showCreateClubDialog,
                    icon: const Icon(
                      Icons.add_location_alt_outlined,
                      size: 16,
                      color: AppTheme.goldPrimary,
                    ),
                    label: const Text(
                      'Register New Club / Gym with Map Pin',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.goldPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppTheme.space12),

                InkWell(
                  onTap: _pickFoundedDate,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                    decoration: BoxDecoration(
                      color: const Color(0x12FFFFFF),
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      border: Border.all(color: _kTeamSubtleBorder, width: 1.0),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'FOUNDED DATE',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.8,
                                color: AppTheme.textMuted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _foundedAt == null
                                  ? 'Select date (optional)'
                                  : _foundedAt!.toIso8601String().split('T').first,
                              style: TextStyle(
                                fontSize: 14,
                                color: _foundedAt == null
                                    ? AppTheme.textMuted
                                    : AppTheme.textPrimary,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                          color: AppTheme.goldPrimary,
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
    );
  }
}

class _TeamRefereeRequestsSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> team;
  const _TeamRefereeRequestsSheet({required this.team});

  @override
  ConsumerState<_TeamRefereeRequestsSheet> createState() =>
      _TeamRefereeRequestsSheetState();
}

class _TeamRefereeRequestsSheetState
    extends ConsumerState<_TeamRefereeRequestsSheet> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _eligibility;
  List<Map<String, dynamic>> _requests = const [];
  List<Map<String, dynamic>> _certifications = const [];
  String? _busyId;

  String get _teamId => (widget.team['id'] ?? '').toString();
  String get _teamName => (widget.team['name'] ?? 'Team').toString();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  Future<void> _loadData() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(socialRepositoryProvider);
      final eligibility = await repo.getTeamCertificationEligibility(_teamId);
      final results = await Future.wait([
        repo.getTeamCertificationRequests(_teamId),
        repo.getTeamCertifications(_teamId),
      ]);
      if (mounted) {
        setState(() {
          _eligibility = eligibility;
          _requests = results[0];
          _certifications = results[1];
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = AppErrorFormatter.format(e);
        });
      }
    }
  }

  Future<String?> _promptReason({
    required String title,
    required String hint,
  }) async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppTheme.overlayG6Surface,
        title: Text(title, style: const TextStyle(color: AppTheme.textPrimary)),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          style: const TextStyle(color: AppTheme.textPrimary),
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.crimson),
            onPressed: () {
              final text = ctrl.text.trim();
              if (text.length < 3) {
                CrystalToast.error(
                  context,
                  'Please provide a concise reason (at least 3 characters).',
                );
                return;
              }
              Navigator.of(dialogCtx).pop(text);
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<void> _reviewRequest(Map<String, dynamic> req, String decision) async {
    final reqId = (req['id'] ?? '').toString();
    String? notes;
    if (decision == 'REJECT') {
      notes = await _promptReason(
        title: 'Decline Referee Request',
        hint: 'Provide a concise reason (min 3 characters)...',
      );
      if (notes == null) return;
    }

    setState(() => _busyId = reqId);
    try {
      await ref.read(socialRepositoryProvider).reviewTeamCertificationRequest(
            _teamId,
            reqId,
            decision: decision,
            reviewNotes: notes,
          );
      if (mounted) {
        CrystalToast.success(
          context,
          decision == 'APPROVE'
              ? 'Referee certification approved under $_teamName.'
              : 'Request declined.',
        );
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        CrystalToast.error(context, AppErrorFormatter.format(e));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _revokeCert(Map<String, dynamic> cert) async {
    final certId = (cert['id'] ?? '').toString();
    final reason = await _promptReason(
      title: 'Revoke Certification',
      hint: 'State concise reason for revoking (min 3 characters)...',
    );
    if (reason == null) return;

    setState(() => _busyId = certId);
    try {
      await ref.read(socialRepositoryProvider).revokeTeamCertification(
            _teamId,
            certId,
            reason: reason,
          );
      if (mounted) {
        CrystalToast.info(context, 'Team certification revoked.');
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        CrystalToast.error(context, AppErrorFormatter.format(e));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eligible = _eligibility?['eligible'] == true;
    final reasons = (_eligibility?['reasons'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.trim().isNotEmpty)
            .toList() ??
        const <String>[];

    return CrystalModalSheet(
      title: 'REFEREE CERTIFICATION',
      subtitle: '$_teamName • Team-Issued Credentials',
      headerIcon: Icons.verified_user_outlined,
      secondaryActionLabel: 'Close',
      child: _loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(color: AppTheme.goldPrimary),
              ),
            )
          : _error != null
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppTheme.crimson, fontSize: 13),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: _loadData,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: eligible
                            ? AppTheme.success.withValues(alpha: 0.12)
                            : AppTheme.crimson.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: eligible
                              ? AppTheme.success.withValues(alpha: 0.45)
                              : AppTheme.crimson.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            eligible
                                ? 'Eligible to Certify Referees'
                                : 'Not Yet Eligible to Certify Referees',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                              color: eligible ? AppTheme.success : AppTheme.crimson,
                            ),
                          ),
                          if (!eligible && reasons.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            ...reasons.map(
                              (r) => Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '• $r',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'INCOMING REQUESTS',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                        color: AppTheme.goldPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_requests.isEmpty)
                      const Text(
                        'No referee requests for this team yet.',
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                      )
                    else
                      ..._requests.map((req) {
                        final reqId = (req['id'] ?? '').toString();
                        final name = (req['applicantName'] ??
                                req['fullName'] ??
                                req['displayName'] ??
                                'Athlete')
                            .toString();
                        final status = (req['status'] ?? 'PENDING').toString().toUpperCase();
                        final isBusy = _busyId == reqId;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _kTeamCardObsidianScrim,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: _kTeamSubtleBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    status,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.goldPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              if (status == 'PENDING') ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: isBusy
                                            ? null
                                            : () => _reviewRequest(req, 'REJECT'),
                                        child: const Text('Decline'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: FilledButton(
                                        onPressed: (isBusy || !eligible)
                                            ? null
                                            : () => _reviewRequest(req, 'APPROVE'),
                                        child: const Text('Approve'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );
                      }),
                    const SizedBox(height: 16),
                    const Text(
                      'TEAM-CERTIFIED REFEREES',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                        color: AppTheme.goldPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_certifications.isEmpty)
                      const Text(
                        'No active team-issued referee certifications yet.',
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                      )
                    else
                      ..._certifications.map((cert) {
                        final certId = (cert['id'] ?? '').toString();
                        final name = (cert['fullName'] ??
                                cert['displayName'] ??
                                'Referee')
                            .toString();
                        final status = (cert['status'] ?? 'ACTIVE').toString().toUpperCase();
                        final isActive = status == 'ACTIVE';
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _kTeamCardObsidianScrim,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: _kTeamSubtleBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      (cert['badgeLabel'] ?? 'Certified by $_teamName').toString(),
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isActive)
                                TextButton(
                                  onPressed: _busyId == certId
                                      ? null
                                      : () => _revokeCert(cert),
                                  child: const Text(
                                    'Revoke',
                                    style: TextStyle(color: AppTheme.crimson),
                                  ),
                                )
                              else
                                Text(
                                  status,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.crimson,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
    );
  }
}
