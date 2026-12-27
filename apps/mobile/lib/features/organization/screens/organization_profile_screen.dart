import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/event_status_badge.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/hold_to_peek_text.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/organization_crest_avatar.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/providers/auth_provider.dart';
import '../../tournament/screens/tournament_screens.dart';
import '../../tournament/services/tournament_offline_store.dart';
import '../../verification/widgets/verification_status_widgets.dart';

/// Directory of Sanctioning Organizations & Leagues (`/organizations`).
class OrganizationsDirectoryScreen extends ConsumerStatefulWidget {
  const OrganizationsDirectoryScreen({super.key});

  @override
  ConsumerState<OrganizationsDirectoryScreen> createState() =>
      _OrganizationsDirectoryScreenState();
}

class _OrganizationsDirectoryScreenState
    extends ConsumerState<OrganizationsDirectoryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedCountry = 'ALL';

  static const List<String> _countries = [
    'ALL',
    'PK',
    'TR',
    'AE',
    'BG',
    'US',
    'CA',
  ];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final orgsAsync = ref.watch(allOrganizationsProvider);
    final authState = ref.watch(authProvider);
    final activeRole = (authState.activeRole ??
            authState.userProfile?['role']?.toString() ??
            'ATHLETE')
        .trim()
        .toUpperCase();
    final bool isSystemAdmin =
        activeRole == 'SYSTEM_ADMIN' || activeRole == 'SUPER_ADMIN';

    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double listBottomPadding = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 20.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.championshipBelt,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      appBar: MythicAppBar(
        title: 'Organizations',
        subtitle: 'Sanctioned Federations & Leagues',
        leading: const CrystalBackButton(),
        actions: [
          if (isSystemAdmin)
            IconButton(
              tooltip: 'Register Organization',
              icon: Icon(
                Icons.add_circle_outline_rounded,
                color: tokens.primaryAccent,
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                context.push('/organizations/create');
              },
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: bottomDockGap,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 12, 16, listBottomPadding),
          children: [
          // Read-Only Federation Directory Banner
          ForgedSurfaceCard(
            borderColor: tokens.primaryAccent.withValues(alpha: 0.35),
            edgeAccentColor: tokens.primaryAccent,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: tokens.primaryAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Icon(
                    Icons.verified_user_rounded,
                    color: tokens.primaryAccent,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SANCTIONED FEDERATIONS DIRECTORY',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: tokens.primaryAccent,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Verified ArmSphere sanctioning organizations. Tournament operations and official referee certifications are managed through the Organization Portal.',
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 12,
                          color: tokens.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Search & Country Filter
          ForgedSurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            borderRadius: 14,
            showTopHairline: false,
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: tokens.textPure, fontSize: 14),
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                icon: Icon(Icons.search, color: tokens.textMuted, size: 18),
                hintText: 'Search federation, league, city, or president...',
                hintStyle: TextStyle(color: tokens.textMuted, fontSize: 13),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _countries.map((c) {
                final active = _selectedCountry == c;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedCountry = c);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? tokens.primaryAccent.withValues(alpha: 0.16)
                            : tokens.cardSurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: active
                              ? tokens.primaryAccent
                              : tokens.cardBorder,
                          width: active ? 1.3 : 1.0,
                        ),
                      ),
                      child: Text(
                        c == 'ALL' ? 'ALL REGIONS' : c,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: active
                              ? tokens.primaryAccentLight
                              : tokens.textSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 18),

          orgsAsync.when(
            loading: () => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: CircularProgressIndicator(color: tokens.primaryAccent),
              ),
            ),
            error: (e, _) => Center(
              child: Text(
                'Could not load organizations: $e',
                style: TextStyle(color: tokens.textSecondary),
              ),
            ),
            data: (orgs) {
              final query = _searchCtrl.text.trim().toLowerCase();
              final filtered = orgs.where((org) {
                if (_selectedCountry != 'ALL' &&
                    (org['country']?.toString().toUpperCase() ?? '') !=
                        _selectedCountry) {
                  return false;
                }
                if (query.isNotEmpty) {
                  final name = (org['name'] ?? '').toString().toLowerCase();
                  final city = (org['city'] ?? '').toString().toLowerCase();
                  final president = (org['presidentName'] ??
                          org['promoterName'] ??
                          '')
                      .toString()
                      .toLowerCase();
                  return name.contains(query) ||
                      city.contains(query) ||
                      president.contains(query);
                }
                return true;
              }).toList();

              if (filtered.isEmpty) {
                return ForgedSurfaceCard(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 44,
                        color: tokens.primaryAccent,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'No Organizations Registered Yet',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: tokens.textPure,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Be the first to register your armwrestling federation or promotion to sanction tournaments and manage championship divisions.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tokens.textSecondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.primaryAccent,
                          foregroundColor: tokens.canvas,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          HapticFeedback.mediumImpact();
                          context.push('/organizations/create');
                        },
                        icon: const Icon(
                          Icons.add_circle_outline_rounded,
                          size: 18,
                        ),
                        label: const Text(
                          'REGISTER FIRST ORGANIZATION',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              return Column(
                children: [
                  for (int i = 0; i < filtered.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    _OrganizationDirectoryCard(org: filtered[i], index: i),
                  ],
                ],
              );
            },
          ),
          ],
        ),
      ),
    );
  }
}

class _OrganizationDirectoryCard extends StatelessWidget {
  final Map<String, dynamic> org;
  final int index;

  const _OrganizationDirectoryCard({required this.org, required this.index});

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final id = (org['id'] ?? org['slug'] ?? '').toString();
    final name = ArmSphereFormatters.formatOrganizationName(
      org['name']?.toString(),
      fallback: 'Sanctioning Organization',
    );
    final city = (org['city'] ?? '').toString();
    final country = (org['country'] ?? '').toString();
    final president = (org['presidentName'] ??
            org['promoterName'] ??
            'Sanctioning Official')
        .toString();
    final status = (org['status'] ?? 'VERIFIED').toString().toUpperCase();
    final isVerified = status == 'VERIFIED' || status == 'APPROVED';
    final activeEvents = (org['activeEventsCount'] as num?)?.toInt() ?? 0;
    final belts = (org['sanctionedBeltsCount'] as num?)?.toInt() ??
        (org['titleBeltsCount'] as num?)?.toInt() ??
        0;

    return ForgedSurfaceCard(
      onTap: () {
        HapticFeedback.selectionClick();
        context.push('/organizations/$id');
      },
      borderColor: isVerified
          ? tokens.primaryAccent.withValues(alpha: 0.42)
          : tokens.cardBorder,
      edgeAccentColor: isVerified ? tokens.primaryAccent : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OrganizationCrestAvatar(
                logoUrl: org['logoUrl']?.toString(),
                organizationName: name,
                abbreviation: (org['abbreviation'] ?? org['shortCode'])?.toString(),
                size: 52,
                borderColor: tokens.primaryAccent.withValues(alpha: 0.65),
                borderWidth: 1.4,
                enableFullScreenViewer: true,
              ),
              const SizedBox(width: 12),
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
                              fontSize: 15.5,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                        if (isVerified) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.verified_rounded,
                            color: tokens.primaryAccent,
                            size: 18,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (city.isNotEmpty) city,
                        if (country.isNotEmpty) country,
                        'President: $president',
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
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatusChip(
                label: isVerified ? 'VERIFIED AUTHORITY' : status,
                color: isVerified ? tokens.primaryAccent : tokens.combatSteelBlue,
                icon: isVerified ? Icons.verified_user_rounded : Icons.schedule,
              ),
              StatusChip(
                label: '$activeEvents ACTIVE EVENTS',
                color: tokens.semanticEmerald,
                icon: Icons.emoji_events_outlined,
              ),
              StatusChip(
                label: '$belts TITLE BELTS',
                color: tokens.combatSteelBlue,
                icon: Icons.workspace_premium_outlined,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Public Organization Dossier Screen (`/organizations/:organizationId`).
///
/// Implements the 4-Tab Championship Sanctioning Dossier:
/// - Tab 1: Upcoming & Live Events
/// - Tab 2: Tournament Archives & Hall of Fame
/// - Tab 3: Sanctioned Championship Belts
/// - Tab 4: Certified Referees & Officials
class OrganizationProfileScreen extends ConsumerStatefulWidget {
  final String organizationId;

  const OrganizationProfileScreen({
    super.key,
    required this.organizationId,
  });

  @override
  ConsumerState<OrganizationProfileScreen> createState() =>
      _OrganizationProfileScreenState();
}

class _OrganizationProfileScreenState
    extends ConsumerState<OrganizationProfileScreen> {
  int _selectedTab = 0;

  static const List<String> _tabs = [
    'Events',
    'Hall of Fame',
    'Title Belts',
    'Referees',
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final orgAsync = ref.watch(organizationDetailProvider(widget.organizationId));
    final eventsAsync =
        ref.watch(organizationEventsProvider(widget.organizationId));
    final championsAsync =
        ref.watch(organizationChampionsProvider(widget.organizationId));
    final refereesAsync =
        ref.watch(organizationOfficialsProvider(widget.organizationId));

    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double listBottomPadding = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 20.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);

    final loadedOrg = orgAsync.valueOrNull;
    final headerOrgName = loadedOrg != null
        ? ArmSphereFormatters.formatOrganizationName(
            loadedOrg['name']?.toString(),
            fallback: 'Sanctioning Organization',
          )
        : 'Organization';
    final headerCity = (loadedOrg?['city'] ?? '').toString().trim();
    final headerCountry = (loadedOrg?['country'] ?? '').toString().trim();
    final headerSanctioning = loadedOrg != null
        ? ArmSphereFormatters.formatOrganizationName(
            loadedOrg['sanctioningBody']?.toString(),
            fallback: 'Sanctioning Body',
          )
        : '';
    final headerFoundedParsed = loadedOrg?['foundationDate'] != null
        ? DateTime.tryParse(loadedOrg!['foundationDate'].toString())?.year
        : null;
    final headerFoundedYear = (loadedOrg?['foundedYear']?.toString() ??
            headerFoundedParsed?.toString() ??
            '')
        .trim();
    final headerStatus =
        (loadedOrg?['status'] ?? 'VERIFIED').toString().toUpperCase();
    final headerIsVerified =
        loadedOrg != null && (headerStatus == 'VERIFIED' || headerStatus == 'APPROVED');
    final headerSubtitleParts = <String>[
      if (headerCity.isNotEmpty || headerCountry.isNotEmpty)
        [if (headerCity.isNotEmpty) headerCity, if (headerCountry.isNotEmpty) headerCountry]
            .join(', '),
      if (headerSanctioning.isNotEmpty) headerSanctioning,
      if (headerFoundedYear.isNotEmpty) 'Est. $headerFoundedYear',
    ];

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.championshipBelt,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      body: Column(
        children: [
          // Sleek compact Organization Identity Top Bar (reclaims ~35% hero height)
          Container(
            key: const ValueKey<String>('org_compact_identity_bar'),
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
            decoration: BoxDecoration(
              color: tokens.modalSurface.withValues(alpha: 0.72),
              border: Border(
                bottom: BorderSide(color: tokens.cardBorder, width: 1.0),
              ),
            ),
            child: Row(
              children: [
                const CrystalBackButton(),
                const SizedBox(width: 6),
                if (loadedOrg != null) ...[
                  OrganizationCrestAvatar(
                    key: const ValueKey('org_dossier_hero_crest'),
                    logoUrl: loadedOrg['logoUrl']?.toString(),
                    organizationName: headerOrgName,
                    abbreviation:
                        (loadedOrg['abbreviation'] ?? loadedOrg['shortCode'])
                            ?.toString(),
                    size: 40,
                    borderColor: tokens.primaryAccent,
                    borderWidth: 1.4,
                    showGlow: false,
                    enableFullScreenViewer: true,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: HoldToPeekText(
                              headerOrgName,
                              label: 'Organization',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color: tokens.textPure,
                              ),
                            ),
                          ),
                          if (headerIsVerified) ...[
                            const SizedBox(width: 5),
                            Icon(
                              Icons.verified_rounded,
                              color: tokens.primaryAccent,
                              size: 16,
                            ),
                          ],
                        ],
                      ),
                      if (headerSubtitleParts.isNotEmpty) ...[
                        const SizedBox(height: 1.5),
                        HoldToPeekText(
                          headerSubtitleParts.join(' • '),
                          label: 'Sanctioning Details',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Register Organization',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.add_circle_outline_rounded,
                    color: tokens.primaryAccent,
                    size: 21,
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    context.push('/organizations/create');
                  },
                ),
                const CrystalHomeButton(),
              ],
            ),
          ),
          Expanded(
            child: CrystalVaporDissolve(
              bottomMargin: bottomDockGap,
              child: orgAsync.when(
                loading: () => Center(
                  child: CircularProgressIndicator(color: tokens.primaryAccent),
                ),
                error: (err, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Could not load organization dossier: $err',
                      style: TextStyle(color: tokens.textSecondary),
                    ),
                  ),
                ),
                data: (org) {
                  final presidentName = (org['presidentName'] ??
                          org['promoterName'] ??
                          'Sanctioning Official')
                      .toString();
                  final description =
                      (org['bio'] ?? org['description'] ?? '').toString().trim();
                  final socialHandle =
                      (org['socialHandle'] ?? '').toString().trim();
                  final rawSocialLinks = org['socialLinks'];
                  final socialLinks = <MapEntry<String, String>>[];
                  if (rawSocialLinks is Map) {
                    const orderedKeys = <String>[
                      'tiktok',
                      'youtube',
                      'instagram',
                      'facebook',
                      'x',
                      'whatsapp',
                      'website',
                    ];
                    for (final key in orderedKeys) {
                      final url = rawSocialLinks[key]?.toString().trim() ?? '';
                      if (url.startsWith('https://')) {
                        socialLinks.add(MapEntry(key, url));
                      }
                    }
                  }
                  final status =
                      (org['status'] ?? 'VERIFIED').toString().toUpperCase();
                  final isVerified =
                      status == 'VERIFIED' || status == 'APPROVED';

                  return ListView(
                    padding: EdgeInsets.fromLTRB(16, 10, 16, listBottomPadding),
                    children: [
                      // 1. Sleek Single Metadata Line + Optional Verified Social Badges
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.recessedSurface.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: tokens.cardBorder,
                            width: 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.verified_user_rounded,
                                  size: 13.5,
                                  color: isVerified
                                      ? tokens.primaryAccent
                                      : tokens.combatSteelBlue,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: HoldToPeekText(
                                    [
                                      'President: $presidentName',
                                      isVerified
                                          ? 'Verified Authority'
                                          : 'Pending Verification',
                                      if (socialLinks.isEmpty &&
                                          socialHandle.isNotEmpty)
                                        socialHandle,
                                    ].join(' • '),
                                    label: 'Leadership',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (description.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: tokens.textMuted,
                                  height: 1.35,
                                ),
                              ),
                            ],
                            if (socialLinks.isNotEmpty) ...[
                              const SizedBox(height: 9),
                              Wrap(
                                key: const ValueKey('org_public_social_badges'),
                                spacing: 7,
                                runSpacing: 7,
                                children: [
                                  for (final entry in socialLinks)
                                    InkWell(
                                      key: ValueKey(
                                        'org_social_badge_${entry.key}',
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () async {
                                        final uri = Uri.tryParse(entry.value);
                                        if (uri == null ||
                                            uri.scheme != 'https') {
                                          return;
                                        }
                                        HapticFeedback.selectionClick();
                                        await launchUrl(
                                          uri,
                                          mode: LaunchMode.externalApplication,
                                        );
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.cardSurface
                                              .withValues(alpha: 0.85),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                            color: tokens.primaryAccent
                                                .withValues(alpha: 0.42),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              switch (entry.key) {
                                                'tiktok' =>
                                                  Icons.music_note_rounded,
                                                'youtube' => Icons
                                                    .play_circle_outline_rounded,
                                                'instagram' =>
                                                  Icons.camera_alt_outlined,
                                                'facebook' =>
                                                  Icons.thumb_up_outlined,
                                                'x' =>
                                                  Icons.alternate_email_rounded,
                                                'whatsapp' =>
                                                  Icons.chat_outlined,
                                                _ => Icons.language_rounded,
                                              },
                                              size: 13,
                                              color: tokens.primaryAccentLight,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              switch (entry.key) {
                                                'tiktok' => 'TikTok',
                                                'youtube' => 'YouTube',
                                                'instagram' => 'Instagram',
                                                'facebook' => 'Facebook',
                                                'x' => 'X',
                                                'whatsapp' => 'WhatsApp',
                                                _ => 'Website',
                                              },
                                              style: TextStyle(
                                                fontFamily:
                                                    AppTheme.fontDisplay,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: tokens.textPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 2. Unclipped 4-Tab Selector
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: List.generate(_tabs.length, (idx) {
                            final active = _selectedTab == idx;
                            return Padding(
                              padding: EdgeInsets.only(
                                right: idx == _tabs.length - 1 ? 0 : 8,
                              ),
                              child: GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _selectedTab = idx);
                                },
                                child: AnimatedContainer(
                                  duration: ReducedMotion.duration(
                                    context,
                                    const Duration(milliseconds: 180),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? tokens.primaryAccent
                                            .withValues(alpha: 0.16)
                                        : tokens.cardSurface,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: active
                                          ? tokens.primaryAccent
                                          : tokens.cardBorder,
                                      width: active ? 1.3 : 1.0,
                                    ),
                                  ),
                                  child: Text(
                                    _tabs[idx],
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.25,
                                      color: active
                                          ? tokens.primaryAccentLight
                                          : tokens.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 3. Tab Content
                      if (_selectedTab == 0)
                        _buildUpcomingEventsTab(context, eventsAsync, org)
                      else if (_selectedTab == 1)
                        _buildArchivesTab(context, eventsAsync)
                      else if (_selectedTab == 2)
                        _buildChampionshipBeltsTab(context, championsAsync)
                      else
                        _buildRefereesTab(context, refereesAsync, org),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpcomingEventsTab(
    BuildContext context,
    AsyncValue<List<Map<String, dynamic>>> eventsAsync,
    Map<String, dynamic> org,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final hive = ref.watch(hiveStorageProvider);
    final orgName = (org['name'] ?? '').toString();

    List<Map<String, dynamic>> resolveReleasedEvents(
      List<Map<String, dynamic>> rawEvents,
    ) {
      final merged = TournamentOfflineStore.getReleasedTournamentsForOrganization(
        hive: hive,
        organizationId: widget.organizationId,
        organizationName: orgName,
        serverEvents: rawEvents,
      );
      return merged.where((e) {
        if (!TournamentOfflineStore.isReleasedTournament(e)) return false;
        final s = (e['status'] ?? 'UPCOMING').toString().toUpperCase();
        return s != 'COMPLETED' &&
            s != 'CANCELLED' &&
            s != 'DRAFT' &&
            s != 'UNRELEASED';
      }).toList();
    }

    final fallbackUpcoming =
        resolveReleasedEvents(eventsAsync.valueOrNull ?? const []);

    return eventsAsync.when(
      loading: () => fallbackUpcoming.isNotEmpty
          ? _buildReleasedUpcomingCards(context, fallbackUpcoming)
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: CircularProgressIndicator(color: tokens.primaryAccent),
              ),
            ),
      error: (e, _) => fallbackUpcoming.isNotEmpty
          ? _buildReleasedUpcomingCards(context, fallbackUpcoming)
          : Text(
              'Could not load organization events: $e',
              style: TextStyle(color: tokens.textSecondary),
            ),
      data: (events) {
        final upcoming = resolveReleasedEvents(events);

        if (upcoming.isEmpty) {
          final auth = ref.watch(authProvider);
          final activeRole =
              (auth.activeRole ?? auth.userProfile?['role'] ?? '')
                  .toString()
                  .toUpperCase();
          final canCreateEvent = AdminPermissions.isOperatorRole(activeRole);
          return ForgedSurfaceCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Icon(
                  Icons.emoji_events_outlined,
                  color: tokens.primaryAccent,
                  size: 40,
                ),
                const SizedBox(height: 12),
                Text(
                  'No sanctioned events scheduled yet — Stay tuned',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: tokens.textPure,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Official tournament dates, weigh-in schedules, and registration brackets will appear here as soon as they are released.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.textSecondary,
                    height: 1.4,
                  ),
                ),
                if (canCreateEvent) ...[
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent,
                      foregroundColor: tokens.canvas,
                    ),
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      context.push('/tournament/operator');
                    },
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                    label: const Text(
                      'CREATE SANCTIONED EVENT',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        }

        return _buildReleasedUpcomingCards(context, upcoming);
      },
    );
  }

  Widget _buildReleasedUpcomingCards(
    BuildContext context,
    List<Map<String, dynamic>> upcoming,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final hive = ref.watch(hiveStorageProvider);
    final auth = ref.watch(authProvider);
    final profile = auth.userProfile ?? const <String, dynamic>{};
    final nestedUser = profile['user'];
    final currentUserId = (profile['id'] ??
            profile['userId'] ??
            (nestedUser is Map ? nestedUser['id'] : null) ??
            'ath-pk-local')
        .toString();
    // Backend registrations key on the athlete id, which may differ from the
    // auth user id; pass both so existing entries resolve to Manage Entry.
    final currentAthleteId = (profile['athleteId'] ??
            (nestedUser is Map ? nestedUser['athleteId'] : null) ??
            currentUserId)
        .toString();
    final currentQr = TournamentOfflineStore.buildSettingsIdentityQr(profile);
    final myRegsAsync = ref.watch(myRegistrationsProvider);
    final myRegs = myRegsAsync.valueOrNull ?? const <Map<String, dynamic>>[];

    return Column(
      children: upcoming.map((evt) {
        final evtId = evt['id']?.toString() ?? 'tourney_1';
        final name = evt['name']?.toString() ?? 'Sanctioned Championship';
        final status = (evt['status'] ?? 'UPCOMING').toString().toUpperCase();
        final isLive =
            status == 'ONGOING' || status == 'LIVE' || status == 'IN_PROGRESS';
        final bool canRegister = canRegisterForEvent(evt);
        final venue = ArmSphereFormatters.formatPublicLocation(
          venueName: (evt['venue'] ?? evt['venueName'])?.toString(),
          city: evt['city']?.toString(),
          province: evt['province']?.toString(),
          fallback: 'Venue Announced Soon',
        );
        final appliedList = (evt['appliedAthletes'] is List)
            ? (evt['appliedAthletes'] as List)
            : const [];
        final registered = appliedList.isNotEmpty
            ? appliedList.length
            : ((evt['registeredCount'] as num?)?.toInt() ?? 0);
        final capacity = (evt['capacity'] as num?)?.toInt() ?? 64;
        final feePkr = (evt['entryFeePkr'] as num?)?.toInt() ??
            (((evt['registrationFeeCents'] as num?)?.toInt() ?? 0) ~/ 100);
        final feeLabel = feePkr <= 0 ? 'FREE ENTRY' : 'PKR $feePkr';
        final existingRegistration =
            TournamentOfflineStore.findAthleteRegistrationForTournament(
          hive: hive,
          tournamentId: evtId,
          tournament: evt,
          athleteId: currentAthleteId,
          userId: currentUserId,
          profileQrCode: currentQr,
          myRegistrations: myRegs,
        );

        Future<void> openDetails() async {
          HapticFeedback.selectionClick();
          await context.push('/tournament/$evtId');
          if (mounted) {
            setState(() {});
          }
        }

        Future<void> openApplyOrManage() async {
          HapticFeedback.mediumImpact();
          final allowed = await ensureOfficialEventVerified(
            context: context,
            ref: ref,
            returnRoute: '/tournament/$evtId/register',
          );
          if (!allowed || !context.mounted) return;
          await context.push(
            '/tournament/$evtId/register',
            extra: evt,
          );
          ref.invalidate(eventDetailProvider(evtId));
          ref.invalidate(myRegistrationsProvider);
          ref.invalidate(tournamentProvider);
          if (mounted) {
            setState(() {});
          }
        }

        final bool allowPrimaryAction =
            existingRegistration != null || canRegister;
        final String primaryLabel = existingRegistration != null
            ? 'Manage Entry'
            : (canRegister ? 'Apply' : 'Closed');

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ForgedSurfaceCard(
            borderColor: isLive
                ? tokens.combatCrimson.withValues(alpha: 0.6)
                : tokens.primaryAccent.withValues(alpha: 0.4),
            edgeAccentColor:
                isLive ? tokens.combatCrimson : tokens.primaryAccent,
            onTap: openDetails,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    EventStatusBadge(
                      status: status,
                      registrationOpen: evt['registrationOpen'] as bool?,
                      compact: true,
                    ),
                    StatusChip(
                      label: feeLabel,
                      color: tokens.semanticEmerald,
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.groups_outlined,
                          size: 14,
                          color: tokens.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        TabularMetricText(
                          '$registered/$capacity Pullers',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                StaticSafeNameText(
                  name,
                  maxLines: 2,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: tokens.textPure,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  venue,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final bool stackVertically = constraints.maxWidth < 340 ||
                        MediaQuery.textScalerOf(context).scale(14) > 17.5;

                    final Widget detailsBtn = OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.textPure,
                        side: BorderSide(color: tokens.cardBorder),
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: openDetails,
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: Text(
                        'Details',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.textPure,
                        ),
                      ),
                    );

                    final Widget applyBtn = OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: allowPrimaryAction
                            ? tokens.primaryAccent.withValues(alpha: 0.16)
                            : tokens.cardSurface,
                        foregroundColor: allowPrimaryAction
                            ? tokens.textPure
                            : tokens.textMuted,
                        side: BorderSide(
                          color: allowPrimaryAction
                              ? tokens.primaryAccent
                              : tokens.cardBorder,
                          width: 1.2,
                        ),
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: allowPrimaryAction ? openApplyOrManage : null,
                      icon: Icon(
                        existingRegistration != null
                            ? Icons.edit_note_rounded
                            : (canRegister
                                ? Icons.how_to_reg_rounded
                                : Icons.lock_clock_outlined),
                        size: 16,
                        color: allowPrimaryAction
                            ? tokens.primaryAccentLight
                            : tokens.textMuted,
                      ),
                      label: Text(
                        primaryLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          color: allowPrimaryAction
                              ? tokens.textPure
                              : tokens.textMuted,
                        ),
                      ),
                    );

                    if (stackVertically) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          detailsBtn,
                          const SizedBox(height: 8),
                          applyBtn,
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: detailsBtn),
                        const SizedBox(width: 10),
                        Expanded(child: applyBtn),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildArchivesTab(
    BuildContext context,
    AsyncValue<List<Map<String, dynamic>>> eventsAsync,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    return eventsAsync.when(
      loading: () => Center(
        child: CircularProgressIndicator(color: tokens.primaryAccent),
      ),
      error: (e, _) => Text(
        'Error: $e',
        style: TextStyle(color: tokens.textSecondary),
      ),
      data: (events) {
        final completed = events.where((e) {
          return (e['status'] ?? '').toString().toUpperCase() == 'COMPLETED' ||
              e['podium'] is List;
        }).toList();

        if (completed.isEmpty) {
          return ForgedSurfaceCard(
            padding: const EdgeInsets.all(24),
            child: Text(
              'No archived tournaments recorded yet.',
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.textSecondary),
            ),
          );
        }

        return Column(
          children: completed.map((evt) {
            final evtId = evt['id']?.toString() ?? 'tourney_1';
            final name = evt['name']?.toString() ?? 'Archived Championship';
            final podiums = (evt['podium'] as List?) ?? const [];
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ForgedSurfaceCard(
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.push('/tournament/$evtId');
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.emoji_events_rounded,
                          color: tokens.primaryAccent,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: StaticSafeNameText(
                            name,
                            maxLines: 2,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusChip(
                          label: 'OFFICIAL ARCHIVE',
                          color: tokens.semanticEmerald,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    for (final p in podiums)
                      if (p is Map)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: tokens.canvas.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: tokens.cardBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (p['division'] ?? 'Open Division')
                                    .toString()
                                    .toUpperCase(),
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.primaryAccent,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '1st Gold: ${p['gold']}  •  2nd Silver: ${p['silver']}  •  3rd Bronze: ${p['bronze']}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            context.push('/tournament/$evtId');
                          },
                          icon: Icon(
                            Icons.account_tree_rounded,
                            size: 15,
                            color: tokens.primaryAccent,
                          ),
                          label: Text(
                            'VIEW COMPLETED BRACKET & PODIUM',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                              color: tokens.primaryAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildChampionshipBeltsTab(
    BuildContext context,
    AsyncValue<List<Map<String, dynamic>>> championsAsync,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    return championsAsync.when(
      loading: () => Center(
        child: CircularProgressIndicator(color: tokens.primaryAccent),
      ),
      error: (e, _) => Text(
        'Error: $e',
        style: TextStyle(color: tokens.textSecondary),
      ),
      data: (belts) {
        if (belts.isEmpty) {
          return ForgedSurfaceCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Icon(
                  Icons.workspace_premium_outlined,
                  color: tokens.primaryAccent,
                  size: 38,
                ),
                const SizedBox(height: 10),
                Text(
                  'No Championship Belts Awarded Yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: tokens.textPure,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Official sanctioned title belts and champion lineages will appear here once awarded by this authority.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          );
        }
        return Column(
          children: belts.map((belt) {
            final titleName =
                (belt['titleName'] ?? 'Championship Belt').toString();
            final holder = (belt['holderName'] ?? 'Vacant').toString();
            final elo =
                belt['holderElo'] != null ? belt['holderElo'].toString() : '—';
            final defenses = (belt['defenses'] as num?)?.toInt() ?? 0;
            final lineage = (belt['lineage'] as List?) ?? const [];

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ForgedSurfaceCard(
                borderColor: tokens.primaryAccent.withValues(alpha: 0.5),
                edgeAccentColor: tokens.primaryAccent,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.workspace_premium_rounded,
                          color: tokens.primaryAccent,
                          size: 24,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: StaticSafeNameText(
                            titleName,
                            maxLines: 2,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.canvas.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: tokens.cardBorder),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'REIGNING TITLEHOLDER',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.primaryAccent,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                StaticSafeNameText(
                                  holder,
                                  maxLines: 2,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    color: tokens.textPure,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusChip(
                            label: '$elo ELO • $defenses DEFENSES',
                            color: tokens.semanticEmerald,
                          ),
                        ],
                      ),
                    ),
                    if (lineage.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'BELT LINEAGE',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.textMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final entry in lineage)
                        if (entry is Map)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              '• ${entry['champion']} (${entry['event']} — ${entry['date']})',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildRefereesTab(
    BuildContext context,
    AsyncValue<List<Map<String, dynamic>>> refereesAsync,
    Map<String, dynamic> org,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final orgName = ArmSphereFormatters.formatOrganizationName(
      org['name']?.toString(),
      fallback: 'Registered Organization',
    );

    return refereesAsync.when(
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: CircularProgressIndicator(color: tokens.primaryAccent),
        ),
      ),
      error: (err, _) => ForgedSurfaceCard(
        padding: const EdgeInsets.all(18),
        child: Text(
          'Could not load certified officials: $err',
          style: TextStyle(fontSize: 12.5, color: tokens.textSecondary),
        ),
      ),
      data: (list) {
        if (list.isEmpty) {
          return ForgedSurfaceCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                Icon(
                  Icons.workspace_premium_outlined,
                  size: 32,
                  color: tokens.primaryAccent,
                ),
                const SizedBox(height: 10),
                Text(
                  'No organization-issued certifications yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: tokens.textPure,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Officials certified by this organization through the Organization Portal will appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          children: list.map((referee) {
            final name = (referee['fullName'] ??
                    referee['displayName'] ??
                    'Certified Official')
                .toString();
            final level = (referee['certificationLevel'] ??
                    referee['level'] ??
                    'Certified Referee')
                .toString();
            final issuer = ArmSphereFormatters.formatOrganizationName(
              (referee['issuingOrganizationName'] ?? orgName).toString(),
              fallback: orgName,
            );
            final issuedRaw = referee['issuedAt']?.toString();
            final issuedDate = (issuedRaw != null &&
                    issuedRaw.isNotEmpty &&
                    issuedRaw != 'null')
                ? issuedRaw.split('T').first
                : null;
            final status =
                (referee['status'] ?? 'ACTIVE').toString().toUpperCase();

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ForgedSurfaceCard(
                child: Row(
                  children: [
                    Icon(
                      Icons.verified_rounded,
                      color: tokens.primaryAccent,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          StaticSafeNameText(
                            name,
                            maxLines: 2,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            level,
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Issued by: $issuer',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.primaryAccent,
                            ),
                          ),
                          if (issuedDate != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Issued $issuedDate',
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusChip(
                      label: status,
                      color: status == 'ACTIVE'
                          ? tokens.semanticEmerald
                          : tokens.combatCrimson,
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

