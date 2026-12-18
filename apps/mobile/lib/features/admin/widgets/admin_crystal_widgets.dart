// lib/features/admin/widgets/admin_crystal_widgets.dart
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_horizontal_chip_strip.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';

/// Top Authority Header for the 5 Native Admin Tabs.
///
/// Displays the workspace title, subtitle, active federation role badge,
/// optional Provincial Director jurisdiction pill, and a refresh trigger.
/// Per user directive: no mode-switching toggle is placed in the header
/// (switching between Athlete and Admin happens exclusively in Settings).
class AdminAuthorityHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final String activeRole;
  final String? jurisdiction;
  final VoidCallback? onRefresh;
  final Widget? trailingAction;

  const AdminAuthorityHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.activeRole,
    this.jurisdiction,
    this.onRefresh,
    this.trailingAction,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final isProvincial = activeRole.toUpperCase() == 'PROVINCIAL_DIRECTOR';
    final badgeText = AdminPermissions.shortRoleBadge(activeRole);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 42,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: tokens.recessedSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.45),
                    width: 1.0,
                  ),
                  boxShadow: const [],
                ),
                child: Icon(
                  AdminPermissions.roleIcon(activeRole),
                  color: tokens.primaryAccent,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 18.0,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPure,
                          letterSpacing: -0.3,
                          shadows: tokens.adaptiveTextShadows,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primaryAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.55),
                            width: 1.0,
                          ),
                        ),
                        child: Text(
                          badgeText,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: tokens.primaryAccentLight,
                            shadows: tokens.adaptiveTextShadows,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (trailingAction != null) ...[
                const SizedBox(width: 6),
                trailingAction!,
              ],
              if (onRefresh != null) ...[
                const SizedBox(width: 6),
                CrystalIconPillButton(
                  icon: Icons.refresh_rounded,
                  iconColor: tokens.primaryAccent,
                  tooltip: 'Synchronize Data',
                  onPressed: () {
                    CrystalModalSheet.unfocusActiveInput(context);
                    onRefresh!();
                  },
                ),
              ],
            ],
          ),
        ),
        if (isProvincial &&
            jurisdiction != null &&
            jurisdiction!.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          AdminJurisdictionBanner(jurisdiction: jurisdiction!),
        ],
        const SizedBox(height: 6),
        Container(
          height: 1.0,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                tokens.cardBorder.withValues(alpha: 0.0),
                tokens.cardBorder,
                tokens.cardBorder.withValues(alpha: 0.0),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Gold Crystal Jurisdiction Badge shown when a Provincial Director is active.
class AdminJurisdictionBanner extends StatelessWidget {
  final String jurisdiction;

  const AdminJurisdictionBanner({
    super.key,
    required this.jurisdiction,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      key: const ValueKey<String>('admin_locked_jurisdiction_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: tokens.recessedSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: tokens.primaryAccent.withValues(alpha: 0.45),
          width: 1.0,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.place_rounded,
            size: 15,
            color: tokens.primaryAccent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'JURISDICTION: ${jurisdiction.toUpperCase()}',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: tokens.primaryAccentLight,
                letterSpacing: 0.3,
                shadows: tokens.adaptiveTextShadows,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Descriptor for a segment inside [AdminSegmentedDeck].
class AdminSegmentItem {
  final String label;
  final IconData icon;
  final int? count;

  const AdminSegmentItem({
    required this.label,
    required this.icon,
    this.count,
  });
}

/// Crystal Glass Segmented Control for switching sub-modules inside an Admin tab.
///
/// Automatically unfocuses active text inputs when tapped and provides tactile
/// selection feedback.
class AdminSegmentedDeck extends StatelessWidget {
  final List<AdminSegmentItem> segments;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const AdminSegmentedDeck({
    super.key,
    required this.segments,
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.recessedSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.cardBorder, width: 1.0),
      ),
      child: Row(
        children: [
          for (int i = 0; i < segments.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: _buildSegment(context, tokens, i, segments[i]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSegment(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    int index,
    AdminSegmentItem item,
  ) {
    final bool isSelected = index == selectedIndex;
    final bool isDense = segments.length >= 4;
    final String compositeLabel = item.count != null
        ? '${item.label} ${item.count}'
        : item.label;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        CrystalModalSheet.unfocusActiveInput(context);
        if (index != selectedIndex) {
          HapticFeedback.selectionClick();
          onChanged(index);
        }
      },
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        constraints: const BoxConstraints(minHeight: 42),
        padding: EdgeInsets.symmetric(
          horizontal: isDense ? 4 : 6,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? tokens.primaryAccent.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? tokens.primaryAccent.withValues(alpha: 0.58)
                : tokens.cardBorder,
            width: isSelected ? 1.2 : 1.0,
          ),
          boxShadow: const [],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: isDense
              ? Text(
                  compositeLabel,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12.0,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    color: isSelected ? tokens.textPure : tokens.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    shadows: tokens.adaptiveTextShadows,
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      item.icon,
                      size: 15,
                      color: isSelected
                          ? tokens.primaryAccent
                          : tokens.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      item.label,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12.0,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                        color: isSelected ? tokens.textPure : tokens.textSecondary,
                        shadows: tokens.adaptiveTextShadows,
                      ),
                    ),
                    if (item.count != null) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isSelected
                                ? tokens.primaryAccent.withValues(alpha: 0.58)
                                : tokens.cardBorder,
                            width: 1.0,
                          ),
                        ),
                        child: Text(
                          '${item.count}',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10.0,
                            fontWeight: FontWeight.w700,
                            color: isSelected
                                ? tokens.textPure
                                : tokens.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            shadows: tokens.adaptiveTextShadows,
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

/// Search & Filter Chip Toolbar for Native Admin Lists.
class AdminCrystalSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final List<String> filterOptions;
  final String selectedFilter;
  final ValueChanged<String>? onFilterSelected;
  final String Function(String)? filterLabelBuilder;

  const AdminCrystalSearchBar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    required this.onClear,
    this.filterOptions = const [],
    this.selectedFilter = '',
    this.onFilterSelected,
    this.filterLabelBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          onChanged: onChanged,
          onTapOutside: (_) =>
              CrystalModalSheet.unfocusActiveInput(context),
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 13.5,
            shadows: tokens.adaptiveTextShadows,
          ),
          decoration: InputDecoration(
            hintText: hintText,
            hintStyle: TextStyle(
              color: tokens.textMuted,
              fontSize: 13,
              shadows: tokens.adaptiveTextShadows,
            ),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 19,
              color: tokens.primaryAccent,
            ),
            suffixIcon: controller.text.isNotEmpty
                ? IconButton(
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: tokens.textSecondary,
                    ),
                    onPressed: () {
                      CrystalModalSheet.unfocusActiveInput(context);
                      onClear();
                    },
                  )
                : null,
            filled: true,
            fillColor: tokens.recessedSurface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: tokens.cardBorder, width: 1.0),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: tokens.primaryAccent,
                width: 1.3,
              ),
            ),
          ),
        ),
        if (filterOptions.isNotEmpty && onFilterSelected != null) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final double screenWidth = MediaQuery.sizeOf(context).width;
                final double bleedWidth = (constraints.maxWidth.isFinite &&
                        screenWidth > constraints.maxWidth)
                    ? screenWidth
                    : constraints.maxWidth;
                return OverflowBox(
                  alignment: Alignment.center,
                  minWidth: bleedWidth,
                  maxWidth: bleedWidth,
                  minHeight: 36,
                  maxHeight: 36,
                  child: CrystalHorizontalChipStrip(
                    height: 36,
                    spacing: 8,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final option in filterOptions)
                        _buildFilterChip(context, option),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  static String _defaultFilterLabel(String value) {
    switch (value) {
      case '':
      case 'ALL':
        return 'ALL';
      case 'UNDER_REVIEW':
        return 'IN REVIEW';
      case 'RESOLVED_UPHELD':
        return 'UPHELD';
      case 'RESOLVED_OVERTURNED':
        return 'OVERTURNED';
      case 'IN_PROGRESS':
        return 'IN PROGRESS';
      case 'ATHLETE_REVIEW':
        return 'ATHLETE REVIEW';
      case 'MATCH_OVERRIDE':
        return 'MATCH OVERRIDE';
      case 'DISPUTE_RESOLVED':
        return 'DISPUTE';
      case 'ROLE_GRANTED':
        return 'ROLE GRANT';
      case 'ATHLETE_SUSPENDED':
        return 'SUSPENSION';
      default:
        return value.replaceAll('_', ' ');
    }
  }

  Widget _buildFilterChip(BuildContext context, String value) {
    final tokens = ArmSphereThemeTokens.of(context);
    final bool isSelected = selectedFilter == value;
    final String label = filterLabelBuilder != null
        ? filterLabelBuilder!(value)
        : _defaultFilterLabel(value);

    return GestureDetector(
      onTap: () {
        CrystalModalSheet.unfocusActiveInput(context);
        HapticFeedback.selectionClick();
        onFilterSelected!(value);
      },
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? tokens.primaryAccent.withValues(alpha: 0.16)
              : tokens.recessedSurface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? tokens.primaryAccent.withValues(alpha: 0.55)
                : tokens.cardBorder,
            width: isSelected ? 1.2 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 10.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? tokens.primaryAccentLight : tokens.textSecondary,
            letterSpacing: 0.35,
            shadows: tokens.adaptiveTextShadows,
          ),
        ),
      ),
    );
  }
}

/// Tabular KPI / Backlog Card for the Executive Command Deck.
class AdminKpiCrystalCard extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final VoidCallback? onTap;

  const AdminKpiCrystalCard({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return TactilePressWrapper(
      onTap: onTap,
      child: ForgedSurfaceCard(
        padding: const EdgeInsets.all(14),
        borderColor: accentColor.withValues(alpha: 0.45),
        edgeAccentColor: accentColor.withValues(alpha: 0.65),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label.toUpperCase(),
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.35,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: tokens.recessedSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: accentColor.withValues(alpha: 0.55),
                      width: 1.0,
                    ),
                  ),
                  child: Icon(icon, size: 14, color: accentColor),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: tokens.textPure,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: accentColor,
                    ),
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 11,
                    color: accentColor.withValues(alpha: 0.8),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
