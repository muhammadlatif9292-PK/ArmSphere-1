import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/event_status_badge.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/hold_to_peek_text.dart';
import '../../../core/cache/mythic_swr_cache.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_swr_banner.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/official_qr_pass_sheet.dart';
import '../../../core/widgets/organization_crest_avatar.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/sticky_bottom_action_bar.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/api/offline_sync.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/visual_preferences_provider.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../../core/security/admin_permissions.dart';
import '../services/tournament_offline_store.dart';
import '../widgets/pkr_payment_widgets.dart';
import '../widgets/tournament_widgets.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../verification/models/verification_models.dart';
import '../../verification/providers/verification_provider.dart';
import '../../verification/widgets/verification_status_widgets.dart';

/// Filter tabs for [TournamentsListScreen] (MYTH-06A).
enum TournamentsFilterTab {
  upcoming,
  myEvents,
  past,
}

/// Shared formatting helpers for event data (used by list, detail and
/// registration screens so every surface renders the same real values).
String formatEventDate(dynamic iso) {
  if (iso == null) return 'TBA';
  final d = DateTime.tryParse(iso.toString());
  if (d == null) return iso.toString();
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String formatEventFee(dynamic registrationFeeCents) {
  final cents = (registrationFeeCents is num)
      ? registrationFeeCents.toInt()
      : int.tryParse('${registrationFeeCents ?? ''}') ?? 0;
  if (cents <= 0) return 'Free entry';
  return 'CAD \$${(cents / 100).toStringAsFixed(cents % 100 == 0 ? 0 : 2)}';
}

Color eventStatusColor(String status) {
  switch (status.toUpperCase()) {
    case 'PUBLISHED':
      return AppTheme.success;
    case 'ONGOING':
      return AppTheme.goldPrimary;
    case 'COMPLETED':
      return AppTheme.textMuted;
    case 'CANCELLED':
      return AppTheme.error;
    default:
      return AppTheme.info;
  }
}

/// Pure classifier determining whether [event] belongs in Past Events.
bool isTournamentPastEvent(Map<String, dynamic> event, {DateTime? now}) {
  final status = (event['status'] ?? '').toString().trim().toUpperCase();
  if (status == 'COMPLETED' ||
      status == 'FINISHED' ||
      status == 'CANCELLED' ||
      status == 'CANCELED' ||
      status == 'CLOSED') {
    return true;
  }
  if (status == 'ONGOING' ||
      status == 'LIVE' ||
      status == 'IN_PROGRESS' ||
      status == 'WEIGH_IN' ||
      status == 'WEIGH_IN_OPEN' ||
      status == 'REGISTRATION_OPEN') {
    return false;
  }
  final referenceNow = (now ?? DateTime.now()).toUtc();
  final endRaw = (event['endDate'] ?? event['startDate'] ?? event['date'])?.toString();
  if (endRaw != null && endRaw.trim().isNotEmpty) {
    final parsed = DateTime.tryParse(endRaw.trim())?.toUtc();
    if (parsed != null && parsed.isBefore(referenceNow.subtract(const Duration(hours: 12)))) {
      return true;
    }
  }
  return false;
}

/// Pure eligibility guard determining whether registration CTA is open for [event].
bool canRegisterForEvent(Map<String, dynamic> event) {
  final status = (event['status'] ?? '').toString().trim().toUpperCase();
  if (status == 'COMPLETED' ||
      status == 'FINISHED' ||
      status == 'CANCELLED' ||
      status == 'CANCELED' ||
      status == 'REGISTRATION_CLOSED' ||
      status == 'ENTRIES_CLOSED' ||
      status == 'CLOSED' ||
      status == 'DRAFT' ||
      status == 'UNRELEASED' ||
      status == 'ONGOING' ||
      status == 'LIVE' ||
      status == 'IN_PROGRESS') {
    return false;
  }
  if (event['registrationOpen'] == false) {
    return false;
  }
  return status == 'REGISTRATION_OPEN' ||
      status == 'OPEN' ||
      status == 'ACCEPTING_ENTRIES' ||
      status == 'PUBLISHED' ||
      status == 'RELEASED' ||
      status == 'UPCOMING' ||
      status == 'SCHEDULED' ||
      event['isReleased'] == true;
}

/// Pure 14-day window + active-registration Weigh-In QR eligibility check (MYTH-06A).
bool isEligibleForWeighInQr(
  Map<String, dynamic> event,
  Map<String, dynamic>? registration, {
  DateTime? now,
}) {
  if (registration == null) return false;

  final regStatus = (registration['status'] ?? '').toString().trim().toUpperCase();
  const inactiveRegStatuses = <String>{
    'CANCELLED',
    'CANCELED',
    'WITHDRAWN',
    'REJECTED',
    'REVOKED',
    'DISQUALIFIED',
  };
  if (inactiveRegStatuses.contains(regStatus)) {
    return false;
  }

  // Truthful PKR payment lock: never mark AWAITING_SUBMISSION,
  // PENDING_VERIFICATION, REJECTED, or PENDING_PAYMENT registrations as weigh-in ready.
  final paymentState = resolveRegistrationPaymentState(
    registration,
    event: event,
  );
  if (!paymentState.isWeighInCleared) {
    return false;
  }

  final eventStatus = (event['status'] ?? '').toString().trim().toUpperCase();
  const closedEventStatuses = <String>{
    'COMPLETED',
    'FINISHED',
    'CANCELLED',
    'CANCELED',
    'CLOSED',
    'DRAFT',
    'UNRELEASED',
  };
  if (closedEventStatuses.contains(eventStatus)) {
    return false;
  }

  if (eventStatus == 'LIVE' ||
      eventStatus == 'ONGOING' ||
      eventStatus == 'IN_PROGRESS' ||
      eventStatus == 'WEIGH_IN' ||
      eventStatus == 'WEIGH_IN_OPEN' ||
      eventStatus == 'CHECK_IN' ||
      eventStatus == 'CHECK_IN_OPEN') {
    return true;
  }

  final startRaw = (event['startDate'] ?? event['date'] ?? event['scheduledAt'])?.toString().trim();
  if (startRaw == null || startRaw.isEmpty) return false;
  final startUtc = DateTime.tryParse(startRaw)?.toUtc();
  if (startUtc == null) return false;

  final referenceNow = (now ?? DateTime.now()).toUtc();
  final endRaw = event['endDate']?.toString().trim();
  final endUtc = (endRaw != null && endRaw.isNotEmpty)
      ? DateTime.tryParse(endRaw)?.toUtc()
      : null;
  if (endUtc != null && referenceNow.isAfter(endUtc.add(const Duration(days: 1)))) {
    return false;
  }

  final diff = startUtc.difference(referenceNow);
  return diff <= const Duration(days: 14) && diff >= const Duration(days: -7);
}

/// Extracts strictly finite, non-zero lat/lng coordinates or returns `null`.
({double lat, double lng})? extractValidEventCoordinates(Map<String, dynamic> event) {
  double? parseCoord(dynamic raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }

  final lat = parseCoord(event['latitude'] ?? event['lat'] ?? event['venueLat']);
  final lng = parseCoord(event['longitude'] ?? event['lng'] ?? event['venueLng']);
  if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
    return null;
  }
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) {
    return null;
  }
  if (lat.abs() < 0.0001 && lng.abs() < 0.0001) {
    return null;
  }
  return (lat: lat, lng: lng);
}

/// Tournaments List Screen — real data from GET /tournaments/events.
class TournamentsListScreen extends ConsumerStatefulWidget {
  const TournamentsListScreen({super.key});

  @override
  ConsumerState<TournamentsListScreen> createState() =>
      _TournamentsListScreenState();
}

class _TournamentsListScreenState extends ConsumerState<TournamentsListScreen> {
  TournamentsFilterTab _selectedTab = TournamentsFilterTab.upcoming;

  String _formatListFee(Map<String, dynamic> event) {
    final feePkr = (event['entryFeePkr'] as num?)?.toInt();
    if (feePkr != null) {
      return feePkr <= 0 ? 'Free entry' : 'PKR $feePkr';
    }
    return formatEventFee(event['registrationFeeCents']);
  }

  String _formatCompactRegSummary(Map<String, dynamic> reg) {
    final w = (reg['registeredWeightLabel'] ??
            reg['weightClass'] ??
            reg['weightCategory'] ??
            reg['division'] ??
            '')
        .toString()
        .trim();
    final armRaw = (reg['registeredArm'] ?? reg['arm'] ?? '').toString().trim();
    final arm = armRaw.isNotEmpty
        ? ArmSphereFormatters.formatArmLabel(armRaw)
        : '';
    final parts = <String>[
      if (w.isNotEmpty) w,
      if (arm.isNotEmpty) arm,
    ];
    return parts.isEmpty ? 'Registered' : 'Registered • ${parts.join(' • ')}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final tournamentsAsync = ref.watch(tournamentProvider);
    final competitionsSwrMeta = ref.watch(competitionsSwrMetaProvider);
    final auth = ref.watch(authProvider);
    final athleteProf = ref.watch(athleteProfileProvider).valueOrNull;
    final myRegs = ref.watch(myRegistrationsProvider).valueOrNull;

    final double bottomDockGap = MainShellScope.dockTopBoundary(context);
    final double scrollBottomPadding =
        MainShellScope.dockedScrollBottomPadding(context);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.championshipBelt,
      enableEmberVignette: true,
      appBar: MythicAppBar(
        leading: CrystalBackButton.maybeForInnerScreen(context),
        title: 'Competitions',
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: tokens.textSecondary),
            tooltip: 'Refresh Tournaments',
            onPressed: () {
              ref.invalidate(myRegistrationsProvider);
              if (tournamentsAsync.hasValue) {
                ref.read(tournamentProvider.notifier).refresh();
              } else {
                ref.invalidate(tournamentProvider);
              }
            },
          ),
          if (!MainShellScope.isInsideShell(context)) const CrystalHomeButton(),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: TabForegroundTransition(
          tabIndex: 2,
          child: CrystalVaporDissolve(
          bottomMargin: bottomDockGap,
          child: tournamentsAsync.when(
            loading: () => const TournamentSkeletonLoadingWidget(),
            error: (error, _) => AppErrorView(
              error: error,
              title: 'Could not load competitions',
              onRetry: () => ref.invalidate(tournamentProvider),
              showSecondaryAction: false,
              onSessionExpired: () =>
                  ref.read(authProvider.notifier).logout(),
            ),
            data: (events) {
              final hive = ref.watch(hiveStorageProvider);
              // Merge released local & server tournaments; strictly exclude unreleased drafts.
              final visible = TournamentOfflineStore
                  .getAllReleasedTournaments(
                    hive: hive,
                    serverEvents: events,
                  )
                  .where(TournamentOfflineStore.isReleasedTournament)
                  .toList();

              if (visible.isEmpty) {
                return RefreshIndicator(
                  color: tokens.primaryAccent,
                  backgroundColor: tokens.modalSurface,
                  onRefresh: () async {
                    ref.invalidate(myRegistrationsProvider);
                    await ref.read(tournamentProvider.notifier).refresh();
                  },
                  child: ListView(
                    key: const PageStorageKey<String>('events_tab_scroll'),
                    controller:
                        MainShellScope.scrollControllerForTab(context, 2),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      16,
                      20,
                      16,
                      scrollBottomPadding,
                    ),
                    children: [
                      MythicSwrStatusBanner(
                        meta: competitionsSwrMeta,
                        onRetry: () =>
                            ref.read(tournamentProvider.notifier).refresh(),
                        refreshingLabel: 'Refreshing competitions…',
                        errorLabel:
                            'Showing cached competitions · Refresh failed',
                      ),
                      const SizedBox(height: 52),
                      AppEmptyState(
                        icon: Icons.emoji_events_outlined,
                        title: 'No competitions published yet',
                        ctaLabel: 'Refresh Events',
                        onCtaTap: () => ref.invalidate(tournamentProvider),
                      ),
                    ],
                  ),
                );
              }

              final Map<String, Map<String, dynamic>?> regsByEventId =
                  <String, Map<String, dynamic>?>{
                for (final t in visible)
                  if ((t['id']?.toString() ?? '').isNotEmpty)
                    t['id'].toString():
                        TournamentOfflineStore.findAthleteRegistrationForTournament(
                      tournament: t,
                      tournamentIdOverride: t['id'].toString(),
                      userProfile: auth.userProfile,
                      athleteProfile: athleteProf,
                      myRegistrations: myRegs,
                      hive: hive,
                    ),
              };

              final upcomingEvents =
                  visible.where((t) => !isTournamentPastEvent(t)).toList();
              final myEvents = visible
                  .where((t) => regsByEventId[t['id']?.toString() ?? ''] != null)
                  .toList();
              final pastEvents =
                  visible.where((t) => isTournamentPastEvent(t)).toList();

              final List<Map<String, dynamic>> filtered = switch (_selectedTab) {
                TournamentsFilterTab.upcoming => upcomingEvents,
                TournamentsFilterTab.myEvents => myEvents,
                TournamentsFilterTab.past => pastEvents,
              };

              return RefreshIndicator(
                color: tokens.primaryAccent,
                backgroundColor: tokens.modalSurface,
                onRefresh: () async {
                  ref.invalidate(myRegistrationsProvider);
                  await ref.read(tournamentProvider.notifier).refresh();
                },
                child: ListView(
                  key: const PageStorageKey<String>('events_tab_scroll'),
                  controller: MainShellScope.scrollControllerForTab(context, 2),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    AppTheme.space12,
                    16,
                    scrollBottomPadding,
                  ),
                  children: [
                    MythicSwrStatusBanner(
                      meta: competitionsSwrMeta,
                      onRetry: () =>
                          ref.read(tournamentProvider.notifier).refresh(),
                      refreshingLabel: 'Refreshing competitions…',
                      errorLabel:
                          'Showing cached competitions · Refresh failed',
                    ),
                    // 3-tab Upcoming / My Events / Past filter bar
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildFilterPill(
                            key: const ValueKey('tournaments_tab_upcoming'),
                            label: 'Upcoming (${upcomingEvents.length})',
                            selected:
                                _selectedTab == TournamentsFilterTab.upcoming,
                            tokens: tokens,
                            onTap: () => setState(
                              () => _selectedTab = TournamentsFilterTab.upcoming,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterPill(
                            key: const ValueKey('tournaments_tab_my_events'),
                            label: 'My Events (${myEvents.length})',
                            selected:
                                _selectedTab == TournamentsFilterTab.myEvents,
                            tokens: tokens,
                            onTap: () => setState(
                              () => _selectedTab = TournamentsFilterTab.myEvents,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterPill(
                            key: const ValueKey('tournaments_tab_past'),
                            label: 'Past (${pastEvents.length})',
                            selected: _selectedTab == TournamentsFilterTab.past,
                            tokens: tokens,
                            onTap: () => setState(
                              () => _selectedTab = TournamentsFilterTab.past,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (filtered.isEmpty)
                      ForgedSurfaceCard(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Icon(
                              _selectedTab == TournamentsFilterTab.myEvents
                                  ? Icons.how_to_reg_outlined
                                  : Icons.emoji_events_outlined,
                              size: 36,
                              color: tokens.primaryAccent,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _selectedTab == TournamentsFilterTab.myEvents
                                  ? 'No Registered Competitions Yet'
                                  : (_selectedTab == TournamentsFilterTab.past
                                      ? 'No Past Competitions Archived'
                                      : 'No Upcoming Competitions'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                color: tokens.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _selectedTab == TournamentsFilterTab.myEvents
                                  ? 'Apply to a sanctioned tournament under Upcoming to track weigh-ins, divisions, and Weigh-In QR access here.'
                                  : 'Check other tabs or pull down to refresh competitions.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: tokens.textSecondary,
                              ),
                            ),
                            if (_selectedTab != TournamentsFilterTab.upcoming &&
                                upcomingEvents.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: tokens.primaryAccent,
                                  side: BorderSide(color: tokens.primaryAccent),
                                ),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  setState(
                                    () => _selectedTab =
                                        TournamentsFilterTab.upcoming,
                                  );
                                },
                                child: const Text('Browse Upcoming Events'),
                              ),
                            ],
                          ],
                        ),
                      )
                    else
                      for (int index = 0; index < filtered.length; index++) ...[
                        if (index > 0) const SizedBox(height: 14),
                        _buildTournamentCard(
                          context: context,
                          tokens: tokens,
                          tournament: filtered[index],
                          registration:
                              regsByEventId[filtered[index]['id']?.toString() ?? ''],
                        ),
                      ],
                  ],
                ),
              );
            },
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildFilterPill({
    required Key key,
    required String label,
    required bool selected,
    required ArmSphereThemeTokens tokens,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: TactilePressWrapper(
        key: key,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? tokens.primaryAccent.withValues(alpha: 0.16)
                : tokens.cardSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? tokens.primaryAccent : tokens.cardBorder,
              width: selected ? 1.25 : 1.0,
            ),
          ),
          child: TabularMetricText(
            label,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? tokens.primaryAccentLight : tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTournamentCard({
    required BuildContext context,
    required ArmSphereThemeTokens tokens,
    required Map<String, dynamic> tournament,
    required Map<String, dynamic>? registration,
  }) {
    final status =
        (tournament['status']?.toString() ?? 'SCHEDULED').toUpperCase();
    final isLive =
        status == 'LIVE' || status == 'ONGOING' || status == 'IN_PROGRESS';
    final location = ArmSphereFormatters.formatPublicLocation(
      venueName: (tournament['venue'] ?? tournament['venueName'])?.toString(),
      city: tournament['city']?.toString(),
      province: tournament['province']?.toString(),
      fallback: 'Location TBA',
    );
    final appliedList = (tournament['appliedAthletes'] is List)
        ? (tournament['appliedAthletes'] as List)
        : const [];
    final registeredCount = (tournament['registeredCount'] as num?)?.toInt() ??
        appliedList.length;
    final capacity = (tournament['capacity'] as num?)?.toInt() ?? 64;

    return ForgedSurfaceCard(
      padding: const EdgeInsets.all(16),
      personality: CardPersonality.media,
      borderColor: registration != null
          ? tokens.primaryAccent.withValues(alpha: 0.58)
          : (isLive
              ? tokens.combatCrimson.withValues(alpha: 0.65)
              : tokens.cardBorder),
      edgeAccentColor: registration != null
          ? tokens.primaryAccent
          : (isLive ? tokens.combatCrimson : null),
      onTap: () {
        HapticFeedback.selectionClick();
        context.push('/tournament/${tournament['id']}');
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runAlignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              EventStatusBadge(
                status: status,
                registrationOpen: tournament['registrationOpen'] as bool?,
                compact: true,
              ),
              if (tournament['startDate'] != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 12,
                      color: tokens.textMuted,
                    ),
                    const SizedBox(width: 4),
                    TabularMetricText(
                      formatEventDate(tournament['startDate']),
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        color: tokens.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          StaticSafeNameText(
            tournament['name']?.toString() ??
                tournament['title']?.toString() ??
                'Untitled competition',
            maxLines: 2,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 14,
                color: tokens.primaryAccent,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: HoldToPeekText(
                  location,
                  label: 'Venue',
                  style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.canvas.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.45),
                    width: 1.0,
                  ),
                ),
                child: TabularMetricText(
                  _formatListFee(tournament),
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tokens.primaryAccent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.groups_outlined, size: 13, color: tokens.textMuted),
                  const SizedBox(width: 4),
                  TabularMetricText(
                    '$registeredCount / $capacity Athletes',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.textMuted,
                    ),
                  ),
                ],
              ),
              if (registration != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tokens.jadeBadgeSurface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: tokens.jadeBadgeBorder,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.verified_rounded,
                        size: 11,
                        color: tokens.semanticEmerald,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _formatCompactRegSummary(registration),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.semanticEmerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tournament Detail Screen — real data from GET /tournaments/events/:id.
/// Upgraded to Canonical Stage 2 Specification:
/// - Collapsing SliverAppBar with 4-stop heroScrim gradient.
/// - Live 1-second countdown ticker badge.
/// - StatusChip normalization.
/// - Integrated ImportantDatesTimelineWidget and RulebookAccordionWidget.
/// - Persistent StickyBottomActionBar with responsive constraints & action switching.
class TournamentDetailScreen extends ConsumerStatefulWidget {
  final String tournamentId;

  const TournamentDetailScreen({super.key, required this.tournamentId});

  @override
  ConsumerState<TournamentDetailScreen> createState() => _TournamentDetailScreenState();
}

class _TournamentDetailScreenState extends ConsumerState<TournamentDetailScreen> {
  Timer? _countdownTimer;
  final ValueNotifier<double> _scrollProgress = ValueNotifier<double>(0.0);
  int _activeAthleteTab = 0; // 0 = Details Tab, 1 = Matchups Tab
  String _selectedCategory = 'ALL';

  // Matchups Read-Only Filter State
  String _selectedMatchupCategoryFilter = 'ALL';
  int _selectedMatchupRoundFilter = 0; // 0 = All Rounds
  Map<String, dynamic>? _localSubmittedApplication;
  String? _lastAuthScope;

  List<String> _resolveDynamicFilterChips(Map<String, dynamic> event) {
    final realDivisions =
        TournamentOfflineStore.extractRealTournamentDivisions(event);
    final chips = <String>['ALL'];
    for (final div in realDivisions) {
      final label = (div['label'] ?? '').trim();
      if (label.isNotEmpty && !chips.contains(label)) {
        chips.add(label);
      }
    }
    return chips;
  }

  Future<void> _openDedicatedApplyScreen(
    BuildContext context,
    Map<String, dynamic> event,
  ) async {
    HapticFeedback.selectionClick();

    // Official-event eligibility check: intercept unverified athletes cleanly,
    // preserve their return target, and route them to Tier 1 / Tier 2 verification.
    final allowed = await ensureOfficialEventVerified(
      context: context,
      ref: ref,
      returnRoute: '/tournament/${widget.tournamentId}/register',
    );
    if (!allowed || !mounted) return;

    final result = await context.push<Map<String, dynamic>>(
      '/tournament/${widget.tournamentId}/register',
      extra: event,
    );
    if (!mounted) return;
    ref.invalidate(eventDetailProvider(widget.tournamentId));
    ref.invalidate(myRegistrationsProvider);
    ref.invalidate(eventRegistrationsProvider(widget.tournamentId));
    ref.invalidate(tournamentProvider);
    setState(() {
      if (result != null) {
        _localSubmittedApplication = result;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    // Live countdown update ticker
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _scrollProgress.dispose();
    super.dispose();
  }

  String _calculateCountdown(dynamic startDateIso) {
    if (startDateIso == null) return '';
    final start = DateTime.tryParse(startDateIso.toString());
    if (start == null) return '';
    final now = DateTime.now();
    final diff = start.difference(now);
    if (diff.isNegative) {
      return 'Event in progress';
    }
    final days = diff.inDays;
    final hours = diff.inHours % 24;
    final minutes = diff.inMinutes % 60;
    final seconds = diff.inSeconds % 60;
    if (days > 0) {
      return '${days}d ${hours}h ${minutes}m left';
    } else if (hours > 0) {
      return '${hours}h ${minutes}m ${seconds}s left';
    } else {
      return '${minutes}m ${seconds}s left';
    }
  }

  @override
  Widget build(BuildContext context) {
    final eventAsync = ref.watch(eventDetailProvider(widget.tournamentId));
    final hive = ref.watch(hiveStorageProvider);
    final offlineFallback = TournamentOfflineStore.getReleasedTournamentById(
      hive: hive,
      tournamentId: widget.tournamentId,
    );

    Widget buildWithResolvedEvent(Map<String, dynamic> rawEvent) {
      final mergedEvent = TournamentOfflineStore.getReleasedTournamentById(
            hive: hive,
            tournamentId: widget.tournamentId,
            serverEvents: [rawEvent],
          ) ??
          rawEvent;
      return _buildTournamentDetailScaffold(context, mergedEvent);
    }

    return eventAsync.when(
      loading: () => offlineFallback != null
          ? buildWithResolvedEvent(offlineFallback)
          : const MythicBackdropScaffold(
              visualSlot: ArmSphereVisualSlot.championshipBelt,
              enableEmberVignette: true,
              body: SafeArea(child: TournamentSkeletonLoadingWidget()),
            ),
      error: (error, _) => offlineFallback != null
          ? buildWithResolvedEvent(offlineFallback)
          : MythicBackdropScaffold(
              visualSlot: ArmSphereVisualSlot.championshipBelt,
              enableEmberVignette: true,
              appBar: const MythicAppBar(
                leading: CrystalBackButton(fallbackRoute: '/tournaments'),
                title: 'Tournament Details',
                actions: [CrystalHomeButton()],
              ),
              body: AppErrorView(
                error: error,
                title: 'Could not load tournament',
                onRetry: () => ref.invalidate(eventDetailProvider(widget.tournamentId)),
                secondaryActionLabel: 'Return to Tournaments',
                onSecondaryAction: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/tournaments');
                  }
                },
              ),
            ),
      data: (event) => buildWithResolvedEvent(event),
    );
  }

  Widget _buildTournamentDetailScaffold(BuildContext context, Map<String, dynamic> event) {
    final tokens = ArmSphereThemeTokens.of(context);
    final status = (event['status']?.toString() ?? 'REGISTRATION_OPEN').toUpperCase();
    final canRegister = canRegisterForEvent(event);
    final bool isCancelled = status == 'CANCELLED' || status == 'CANCELED';
    final bool isLive =
        status == 'ONGOING' || status == 'LIVE' || status == 'IN_PROGRESS';
    final authScope = ref.watch(authSessionScopeProvider);
    if (_lastAuthScope != authScope) {
      _lastAuthScope = authScope;
      _localSubmittedApplication = null;
    }
    final auth = ref.watch(authProvider);
    final hive = ref.watch(hiveStorageProvider);
    final myRegs = ref.watch(myRegistrationsProvider).valueOrNull;
    final athleteProf = ref.watch(athleteProfileProvider).valueOrNull;
    final activeRegistration =
        TournamentOfflineStore.findAthleteRegistrationForTournament(
          tournament: event,
          tournamentIdOverride: widget.tournamentId,
          userProfile: auth.userProfile,
          athleteProfile: athleteProf,
          myRegistrations: myRegs,
          hive: hive,
        ) ??
        _localSubmittedApplication;

    final canOperate = AdminPermissions.canOperateEvent(
      activeRole: auth.activeRole,
      userProfile: auth.userProfile,
      event: event,
    );
    final rawOrgMap =
        event['organization'] is Map ? event['organization'] as Map : null;
    final rawOrgName = (event['organizationName'] ??
            rawOrgMap?['name'] ??
            '')
        .toString()
        .trim();
    final rawOrgAbbr = (event['organizationAbbreviation'] ??
            event['organizationShortCode'] ??
            rawOrgMap?['abbreviation'] ??
            rawOrgMap?['shortCode'] ??
            rawOrgMap?['acronym'] ??
            rawOrgMap?['code'] ??
            '')
        .toString()
        .trim();
    final sanctioningOrgLogoUrl = (event['organizationLogoUrl'] ??
            rawOrgMap?['logoUrl'] ??
            '')
        .toString()
        .trim();
    final sanctioningOrgLabel =
        (rawOrgName.isNotEmpty || rawOrgAbbr.isNotEmpty)
            ? ArmSphereFormatters.formatOrganizationAbbreviation(
                rawOrgName,
                explicitAbbreviation: rawOrgAbbr,
                fallback: 'Verified',
              )
            : 'Verified';
    final location = ArmSphereFormatters.formatCleanAddress([
      event['venueName']?.toString(),
      event['city']?.toString(),
      event['province']?.toString(),
    ]);
    final dates = {
      formatEventDate(event['startDate']),
      formatEventDate(event['endDate']),
    }.join(' → ');

    final countdownText = _calculateCountdown(event['startDate']);
    final weighInQrEligible = isEligibleForWeighInQr(event, activeRegistration);
    final validCoords = extractValidEventCoordinates(event);
    final venueId = (event['venueId'] ?? '').toString().trim();

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.championshipBelt,
      backdropMode: MythicBackdropMode.hero,
      backdropDimming: 0.21,
      extendBodyBehindAppBar: true,
      extendBody: false,
      enableEmberVignette: true,
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.metrics.axis == Axis.vertical) {
                final maxExtent = notification.metrics.maxScrollExtent;
                final next = maxExtent > 0
                    ? (notification.metrics.pixels / maxExtent).clamp(0.0, 1.0)
                    : 0.0;
                if ((next - _scrollProgress.value).abs() > 0.005) {
                  _scrollProgress.value = next;
                }
              }
              return false;
            },
            child: CustomScrollView(
              slivers: [
          SliverAppBar(
            expandedHeight: 260.0,
            pinned: true,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: const CrystalBackButton(fallbackRoute: '/tournaments'),
            actions: [
              IconButton(
                icon: Icon(Icons.share_outlined, color: tokens.textPure, size: 18),
                tooltip: 'Share Tournament',
                onPressed: () {
                  HapticFeedback.lightImpact();
                  Clipboard.setData(
                    ClipboardData(text: 'https://armsphere.app/tournament/${widget.tournamentId}'),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: const Text('Tournament link copied to clipboard'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
              ),
              const SizedBox(width: 4),
            ],
            flexibleSpace: LayoutBuilder(
              builder: (context, constraints) {
                final topPadding = MediaQuery.paddingOf(context).top;
                final collapsedHeight = topPadding + kToolbarHeight;
                final expandedTotalHeight = topPadding + 260.0;
                final currentHeight = constraints.biggest.height;
                final delta = (expandedTotalHeight - collapsedHeight)
                    .clamp(1.0, double.infinity);
                final collapseProgress =
                    ((expandedTotalHeight - currentHeight) / delta)
                        .clamp(0.0, 1.0);
                final heroOpacity =
                    (1.0 - (collapseProgress * 1.45)).clamp(0.0, 1.0);
                final barOpacity =
                    ((collapseProgress - 0.35) / 0.35).clamp(0.0, 1.0);
                final rawTitle = event['name']?.toString().trim() ?? '';
                final eventTitle = rawTitle.isNotEmpty
                    ? rawTitle
                    : 'Untitled Competition';

                final heroHeight = currentHeight > expandedTotalHeight
                    ? currentHeight
                    : expandedTotalHeight;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1. Hero banner smoothly collapses into live dual-theme backdrop
                    if (heroOpacity > 0.01)
                      Positioned.fill(
                        child: ClipRect(
                          child: Opacity(
                            opacity: heroOpacity,
                            child: OverflowBox(
                              alignment: Alignment.bottomCenter,
                              minWidth: constraints.maxWidth,
                              maxWidth: constraints.maxWidth,
                              minHeight: heroHeight,
                              maxHeight: heroHeight,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ArmSphereImage(
                                    imageUrl: event['imageUrl']?.toString(),
                                    assetPath: (event['imageUrl'] == null ||
                                            event['imageUrl'].toString().isEmpty)
                                        ? ArmSphereAssets.tournamentPoster
                                        : null,
                                    fallbackAsset: ArmSphereAssets.tournamentPoster,
                                    fit: BoxFit.cover,
                                    alignment: const Alignment(0.0, -0.20),
                                    semanticLabel: event['name'] != null
                                        ? 'Tournament banner for ${event['name']}'
                                        : 'Tournament banner',
                                  ),
                                  Positioned.fill(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          stops: const [0.0, 0.45, 1.0],
                                          colors: [
                                            const Color(0xFF090705).withValues(alpha: 0.24),
                                            const Color(0xFF090705).withValues(alpha: 0.56),
                                            const Color(0xFF090705).withValues(alpha: 0.92),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 20,
                                    right: 20,
                                    bottom: 16,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            EventStatusBadge(
                                              status: status,
                                              registrationOpen:
                                                  event['registrationOpen'] as bool?,
                                            ),
                                            if (countdownText.isNotEmpty &&
                                                !isTournamentPastEvent(event) &&
                                                !isLive)
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xD90E0A07),
                                                  borderRadius: BorderRadius.circular(
                                                    AppTheme.radiusSmall,
                                                  ),
                                                  border: Border.all(
                                                    color: const Color(0xFFD4AF5A)
                                                        .withValues(alpha: 0.65),
                                                    width: 1.0,
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    const Icon(
                                                      Icons.timer_outlined,
                                                      size: 12,
                                                      color: Color(0xFFF2CE7E),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    TabularMetricText(
                                                      countdownText,
                                                      style: const TextStyle(
                                                        fontFamily: 'Space Grotesk',
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w700,
                                                        color: Color(0xFFF2CE7E),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        StaticSafeNameText(
                                          eventTitle,
                                          maxLines: 2,
                                          style: const TextStyle(
                                            fontFamily: 'Space Grotesk',
                                            fontSize: 22,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                            letterSpacing: -0.4,
                                            shadows: [
                                              Shadow(
                                                color: Colors.black,
                                                blurRadius: 8,
                                                offset: Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (location.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              const Icon(
                                                Icons.location_on,
                                                size: 14,
                                                color: Color(0xFFF2CE7E),
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Text(
                                                  location,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    color: Color(0xFFE7DFD3),
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                    // 2. Opaque header & title when collapsed (zero BackdropFilter inside scrollable)
                    if (barOpacity > 0.01)
                      Positioned.fill(
                        child: ClipRect(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: tokens.appBarSurface
                                  .withValues(alpha: barOpacity),
                              border: Border(
                                bottom: BorderSide(
                                  color: tokens.cardBorder
                                      .withValues(alpha: barOpacity),
                                  width: 1.0,
                                ),
                              ),
                            ),
                            child: SafeArea(
                              bottom: false,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 56,
                                ),
                                child: Align(
                                  alignment: Alignment.center,
                                  child: Opacity(
                                    opacity: barOpacity,
                                    child: Text(
                                      eventTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily: 'Space Grotesk',
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: tokens.textPure,
                                        letterSpacing: -0.2,
                                        shadows: tokens.adaptiveTextShadows,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),

              // Body Content with 2 Clean Athlete-Adapted Tabs (1: Details Tab, 2: Matchups Tab)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Two Clean Dual-Theme Tabs: 1) Event Overview & Purse, 2) Live Brackets & Podium
                      Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: tokens.denseCardSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.40),
                          ),
                          boxShadow: tokens.cardElevationShadows,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                key: const ValueKey('athlete_tournament_details_tab_btn'),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _activeAthleteTab = 0);
                                },
                                child: AnimatedContainer(
                                  duration: ReducedMotion.duration(
                                    context,
                                    const Duration(milliseconds: 180),
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  decoration: BoxDecoration(
                                    color: _activeAthleteTab == 0
                                        ? tokens.primaryAccent.withValues(alpha: 0.14)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: _activeAthleteTab == 0
                                          ? tokens.primaryAccent
                                          : Colors.transparent,
                                      width: 1.3,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.emoji_events_outlined,
                                        size: 15,
                                        color: _activeAthleteTab == 0
                                            ? tokens.primaryAccent
                                            : tokens.textSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          'Event Overview & Purse',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 11.5,
                                            color: _activeAthleteTab == 0
                                                ? tokens.primaryAccent
                                                : tokens.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: GestureDetector(
                                key: const ValueKey('athlete_tournament_matchups_tab_btn'),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _activeAthleteTab = 1);
                                },
                                child: AnimatedContainer(
                                  duration: ReducedMotion.duration(
                                    context,
                                    const Duration(milliseconds: 180),
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  decoration: BoxDecoration(
                                    color: _activeAthleteTab == 1
                                        ? tokens.primaryAccent.withValues(alpha: 0.16)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: _activeAthleteTab == 1
                                          ? tokens.primaryAccent
                                          : Colors.transparent,
                                      width: 1.3,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.account_tree_rounded,
                                        size: 15,
                                        color: _activeAthleteTab == 1
                                            ? tokens.primaryAccent
                                            : tokens.textSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          'Live Brackets & Podium',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 11.5,
                                            color: _activeAthleteTab == 1
                                                ? tokens.primaryAccent
                                                : tokens.textSecondary,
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
                      const SizedBox(height: 16),

                      if (_activeAthleteTab == 1) ...[
                        _buildAthleteReadOnlyMatchupsAndPodiumTab(context, event),
                        const SizedBox(height: 36),
                      ] else ...[
                        // 2. Weight & Division Tactical Filter Tray (Cat N)
                        _buildCategoryFilterTray(event),
                        const SizedBox(height: 16),

                        // 1. Overview Metrics Strip (2x2 ForgedSurfaceCard: Schedule, Entry Fee, Capacity, Sanctioning)
                        ForgedSurfaceCard(
                          dense: true,
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: _metricColumn(
                                      icon: Icons.calendar_today_outlined,
                                      label: 'Schedule & Dates',
                                      value: dates.isEmpty ? 'TBA' : dates,
                                    ),
                                  ),
                                  Container(height: 36, width: 1, color: tokens.cardBorder),
                                  Expanded(
                                    child: _metricColumn(
                                      icon: Icons.payments_outlined,
                                      label: event['entryFeePkr'] != null ? 'Entry Fee (PKR)' : 'Entry Fee',
                                      value: _formatPkrEntryFee(event),
                                      isHighlighted: true,
                                    ),
                                  ),
                                ],
                              ),
                              Divider(height: 24, thickness: 1, color: tokens.cardBorder),
                              Row(
                                children: [
                                  Expanded(
                                    child: _metricColumn(
                                      icon: Icons.groups_outlined,
                                      label: 'Capacity',
                                      value: '${event['registeredCount'] ?? ((event['appliedAthletes'] is List && (event['appliedAthletes'] as List).isNotEmpty) ? (event['appliedAthletes'] as List).length : 0)} / ${event['capacity'] ?? '64'} Athletes',
                                    ),
                                  ),
                                  Container(height: 36, width: 1, color: tokens.cardBorder),
                                  Expanded(
                                    child: _metricColumn(
                                      icon: Icons.verified_outlined,
                                      label: 'Sanctioning',
                                      value: sanctioningOrgLabel,
                                      orgLogoUrl: sanctioningOrgLogoUrl.isNotEmpty
                                          ? sanctioningOrgLogoUrl
                                          : null,
                                      orgName: rawOrgName.isNotEmpty ? rawOrgName : null,
                                      orgAbbreviation: rawOrgAbbr.isNotEmpty
                                          ? rawOrgAbbr
                                          : sanctioningOrgLabel,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Gated Weigh-In QR Quick Card (active within 14 days / live when registered)
                        if (activeRegistration != null) ...[
                          SpecularCatchlightPass(
                            enabled: weighInQrEligible,
                            borderRadius: BorderRadius.circular(18),
                            duration: const Duration(milliseconds: 560),
                            delay: const Duration(milliseconds: 180),
                            child: ForgedSurfaceCard(
                              key: ValueKey(
                                weighInQrEligible
                                    ? 'event_detail_weigh_in_qr_card'
                                    : 'event_detail_weigh_in_qr_locked_card',
                              ),
                              padding: const EdgeInsets.all(14),
                            borderColor: weighInQrEligible
                                ? tokens.primaryAccent.withValues(alpha: 0.55)
                                : tokens.cardBorder,
                            edgeAccentColor: weighInQrEligible
                                ? tokens.primaryAccent
                                : tokens.semanticAmber,
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(9),
                                  decoration: BoxDecoration(
                                    color: weighInQrEligible
                                        ? tokens.jadeBadgeSurface
                                        : tokens.semanticAmber
                                            .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: weighInQrEligible
                                          ? tokens.jadeBadgeBorder
                                          : tokens.semanticAmber
                                              .withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.qr_code_2_rounded,
                                    size: 22,
                                    color: weighInQrEligible
                                        ? tokens.semanticEmerald
                                        : tokens.semanticAmber,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        weighInQrEligible
                                            ? 'WEIGH-IN QR PASS READY'
                                            : 'WEIGH-IN QR WINDOW',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.6,
                                          color: weighInQrEligible
                                              ? tokens.semanticEmerald
                                              : tokens.semanticAmber,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        weighInQrEligible
                                            ? (_formatActiveRegistrationSummary(activeRegistration) ?? 'Active competitor entry')
                                            : (isTournamentPastEvent(event)
                                                ? 'Event completed — active weigh-in QR window closed.'
                                                : 'Weigh-In QR opens 14 days before event start.'),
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
                                if (weighInQrEligible) ...[
                                  const SizedBox(width: 8),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: tokens.semanticEmerald,
                                      foregroundColor: Colors.black,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      OfficialQrPassSheet.show(
                                        context: context,
                                        ref: ref,
                                        preferredEventId: widget.tournamentId,
                                        preferredRegistrationId:
                                            (activeRegistration['id'] ??
                                                    activeRegistration['registrationId'])
                                                ?.toString(),
                                      );
                                    },
                                    child: const Text(
                                      'WEIGH-IN QR',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // 3. Multi-Table Live Arena Status Grid (SIG-1)
                        _buildLiveArenaTables(context),
                        const SizedBox(height: 16),

                        // Athlete Weight Categories (Left/Right Arm) & Awards/Prizes Summary Card
                        _buildAthleteCategoriesAndAwardsCard(context, event),
                        const SizedBox(height: 16),

                        // 4. Event Description Card (if available)
                        if ((event['description']?.toString() ?? '').isNotEmpty) ...[
                          ForgedSurfaceCard(
                            dense: true,
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.info_outline, size: 16, color: tokens.primaryAccent),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Event Overview',
                                      style: TextStyle(
                                        fontFamily: 'Space Grotesk',
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  event['description'].toString(),
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.6,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],


                        // 3. Organizer / Operations Console Access (strictly gated by Invariant 1 & 2)
                        if (canOperate) ...[
                          ElevatedActionCard(
                            borderColor: tokens.primaryAccent.withValues(alpha: 0.45),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              context.push('/tournament/${widget.tournamentId}/operations');
                            },
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: tokens.recessedSurface,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                                      width: 1.0,
                                    ),
                                  ),
                                  child: Icon(Icons.admin_panel_settings_outlined, color: tokens.primaryAccent, size: 22),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Event Operations Console',
                                        style: TextStyle(
                                          fontFamily: 'Space Grotesk',
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: tokens.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Weigh-ins, bracket seeds & scorekeeping',
                                        style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(Icons.chevron_right, color: tokens.textMuted, size: 20),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // Championship Awards Ceremony Card (Canary 10)
                        if (status == 'COMPLETED') ...[
                          ElevatedActionCard(
                            borderColor: tokens.primaryAccent,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              context.push('/tournament/${widget.tournamentId}/awards');
                            },
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: tokens.recessedSurface,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                                      width: 1.0,
                                    ),
                                  ),
                                  child: Icon(Icons.workspace_premium_rounded, color: tokens.primaryAccent, size: 24),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Championship Awards & Podium',
                                        style: TextStyle(
                                          fontFamily: 'Space Grotesk',
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: tokens.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Official gold, silver & bronze medalist ceremony',
                                        style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(Icons.chevron_right, color: tokens.primaryAccent, size: 20),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // 4. Important Dates Timeline Widget
                        ImportantDatesTimelineWidget(tournament: event),
                        const SizedBox(height: 16),

                        // 5. Rulebook Accordion Widget
                        RulebookAccordionWidget(tournament: event),
                        const SizedBox(height: 16),

                        // 6. Venue & Location Details (sanitized + coordinate-gated Radar CTA)
                        if (location.isNotEmpty) ...[
                          ForgedSurfaceCard(
                            key: const ValueKey('event_detail_venue_card'),
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.stadium_outlined, size: 16, color: tokens.primaryAccent),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        'Venue & Arena Information',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'Space Grotesk',
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: tokens.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  ArmSphereFormatters.formatPublicLocation(
                                    venueName: (event['venue'] ?? event['venueName'])?.toString(),
                                    fallback: 'Sanctioned Competition Facility',
                                  ),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  location,
                                  style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                                ),
                                if (event['venueAddress'] != null &&
                                    ArmSphereFormatters.formatCleanAddress([
                                      event['venueAddress'].toString(),
                                    ]).isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    ArmSphereFormatters.formatCleanAddress([
                                      event['venueAddress'].toString(),
                                    ]),
                                    style: TextStyle(fontSize: 11, color: tokens.textMuted),
                                  ),
                                ],
                                if (validCoords != null || venueId.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      if (validCoords != null)
                                        OutlinedButton.icon(
                                          key: const ValueKey('event_detail_open_radar_btn'),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: tokens.primaryAccent,
                                            side: BorderSide(
                                              color: tokens.primaryAccent.withValues(alpha: 0.65),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 8,
                                            ),
                                          ),
                                          onPressed: () {
                                            HapticFeedback.selectionClick();
                                            context.go('/radar');
                                          },
                                          icon: const Icon(Icons.radar_rounded, size: 15),
                                          label: const Text(
                                            'Open on Radar',
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      if (venueId.isNotEmpty)
                                        OutlinedButton.icon(
                                          key: const ValueKey('event_detail_view_venue_btn'),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: tokens.textPrimary,
                                            side: BorderSide(color: tokens.cardBorder),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 8,
                                            ),
                                          ),
                                          onPressed: () {
                                            HapticFeedback.selectionClick();
                                            context.push('/venues/$venueId');
                                          },
                                          icon: const Icon(Icons.storefront_outlined, size: 15),
                                          label: const Text(
                                            'View Venue',
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // Comfortable breathing room above grounded non-overlapping StickyBottomActionBar
                        const SizedBox(height: 36),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          right: 6,
          top: 120,
          child: ValueListenableBuilder<double>(
            valueListenable: _scrollProgress,
            builder: (_, progress, __) => PinLineScrollRail(
              progress: progress,
              milestones: 5,
            ),
          ),
        ),
      ],
    ),
      bottomNavigationBar: StickyBottomActionBar(
        disclaimerText: activeRegistration == null
            ? null
            : (weighInQrEligible
                ? 'Update division, arm, or entry details before lock'
                : _formatActiveRegistrationSummary(activeRegistration)),
        primaryActionLabel: canRegister
            ? (activeRegistration != null
                ? 'Update Division'
                : 'Apply to Compete')
            : (isLive
                ? 'Track Live Matches'
                : (status == 'COMPLETED'
                    ? 'View Awards & Ceremony'
                    : (isCancelled
                        ? 'Event Cancelled'
                        : 'Registration Closed'))),
        primaryActionIcon: isCancelled
            ? Icons.cancel_outlined
            : (!canRegister && !isLive && status != 'COMPLETED')
                ? Icons.lock_clock_outlined
                : (activeRegistration != null && canRegister
                    ? Icons.edit_note_rounded
                    : Icons.bolt_rounded),
        onPrimaryAction: (!canRegister && !isLive && status != 'COMPLETED')
            ? null
            : () {
                HapticFeedback.selectionClick();
                if (!canRegister && status == 'COMPLETED') {
                  context.push('/tournament/${widget.tournamentId}/awards');
                  return;
                }
                if (!canRegister && isLive) {
                  setState(() => _activeAthleteTab = 1);
                  return;
                }
                _openDedicatedApplyScreen(context, event);
              },
      ),
    );
  }

  String _formatPkrEntryFee(Map<String, dynamic> event) {
    final feePkr = (event['entryFeePkr'] as num?)?.toInt();
    if (feePkr != null) {
      return feePkr <= 0 ? 'FREE (0 PKR)' : 'PKR $feePkr';
    }
    return formatEventFee(event['registrationFeeCents']);
  }

  String? _formatActiveRegistrationSummary(
    Map<String, dynamic>? activeRegistration,
  ) {
    if (activeRegistration == null) return null;
    final divLabel = (activeRegistration['divisionLabel'] ??
            activeRegistration['categoryLabel'] ??
            '')
        .toString()
        .trim();
    if (divLabel.isNotEmpty) return 'Registered • $divLabel';
    final wLabel = (activeRegistration['registeredWeightLabel'] ??
            activeRegistration['weightCategory'] ??
            activeRegistration['weightClass'] ??
            '')
        .toString()
        .trim();
    final armRaw = (activeRegistration['registeredArm'] ??
            activeRegistration['arm'] ??
            'RIGHT')
        .toString()
        .trim();
    final formattedArm = ArmSphereFormatters.formatArmLabel(armRaw);
    if (wLabel.isNotEmpty) return 'Registered • $wLabel • $formattedArm';
    return 'Registered • $formattedArm';
  }

  String _formatPkrNumber(int amount) {
    final s = amount.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final remaining = s.length - i;
      if (i > 0 && remaining % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return 'PKR $buf';
  }

  String _compactMedalFallback(int place) {
    switch (place) {
      case 1:
        return 'Gold Medal';
      case 2:
        return 'Silver Medal';
      default:
        return 'Bronze Medal';
    }
  }

  String _sanitizeAwardTitle(String raw, int place) {
    final clean = raw.trim();
    if (clean.isEmpty) return _compactMedalFallback(place);
    final lower = clean.toLowerCase();
    if (lower == 'cash prize' || lower == 'cash') {
      return _compactMedalFallback(place);
    }
    if (lower.contains('gold championship medal') ||
        lower.contains('gold medal & champion trophy')) {
      return 'Gold Medal';
    }
    return clean;
  }

  String _resolveTierPrizeLabel(
    Map<String, dynamic> awardsConfig, {
    required int place,
    required String fallbackKey,
    required String defaultPrize,
  }) {
    final direct = (awardsConfig[fallbackKey] ?? '').toString().trim();
    if (direct.isNotEmpty) {
      return direct.replaceAll('Gold Championship Medal', 'Gold Medal');
    }
    final tiers = awardsConfig['tiers'];
    if (tiers is List) {
      for (final item in tiers) {
        if (item is! Map) continue;
        final itemPlace =
            ((item['position'] ?? item['place']) as num?)?.toInt();
        if (itemPlace == place) {
          final cashPkr =
              ((item['cashAmountPkr'] ?? item['cashPrizePkr']) as num?)
                      ?.toInt() ??
                  0;
          final rawReward =
              (item['awardTitle'] ?? item['customReward'] ?? '').toString();
          final rewardLabel = _sanitizeAwardTitle(rawReward, place);
          final parts = <String>[
            if (cashPkr > 0) _formatPkrNumber(cashPkr),
            if (rewardLabel.isNotEmpty) rewardLabel,
          ];
          if (parts.isNotEmpty) return parts.join(' +\n');
        }
      }
    }
    return defaultPrize;
  }

  Widget _buildAthleteCategoriesAndAwardsCard(
    BuildContext context,
    Map<String, dynamic> event,
  ) {
    final realDivisions =
        TournamentOfflineStore.extractRealTournamentDivisions(event);
    final availableChipLabels = _resolveDynamicFilterChips(event);
    final activeFilter = availableChipLabels.contains(_selectedCategory)
        ? _selectedCategory
        : 'ALL';
    final visibleDivisions = activeFilter == 'ALL'
        ? realDivisions
        : realDivisions
            .where((d) => (d['label'] ?? '').toString() == activeFilter)
            .toList();

    final awardsConfig = (event['awardsConfig'] is Map)
        ? Map<String, dynamic>.from(event['awardsConfig'] as Map)
        : (event['step1Config'] is Map &&
                (event['step1Config'] as Map)['awardsConfig'] is Map)
            ? Map<String, dynamic>.from(
                (event['step1Config'] as Map)['awardsConfig'] as Map,
              )
            : <String, dynamic>{};

    final firstPrize = _resolveTierPrizeLabel(
      awardsConfig,
      place: 1,
      fallbackKey: 'firstPlacePrize',
      defaultPrize: 'Gold Medal',
    );
    final secondPrize = _resolveTierPrizeLabel(
      awardsConfig,
      place: 2,
      fallbackKey: 'secondPlacePrize',
      defaultPrize: 'Silver Medal',
    );
    final thirdPrize = _resolveTierPrizeLabel(
      awardsConfig,
      place: 3,
      fallbackKey: 'thirdPlacePrize',
      defaultPrize: 'Bronze Medal',
    );

    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: tokens.denseCardSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.primaryAccent.withValues(alpha: 0.45),
        ),
        boxShadow: tokens.cardElevationShadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.emoji_events_rounded,
                  size: 16, color: tokens.primaryAccent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'DIVISIONS & CHAMPIONSHIP PURSE (PKR)',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                    color: tokens.primaryAccent,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (visibleDivisions.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final div in visibleDivisions)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: tokens.primaryAccent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      (div['label'] ?? '').toString(),
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
              ],
            )
          else
            Text(
              'Official divisions configured by tournament host.',
              style: TextStyle(
                fontSize: 12,
                color: tokens.textSecondary,
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildPursePod(
                  medal: '1ST GOLD',
                  prize: firstPrize,
                  color: tokens.primaryAccent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildPursePod(
                  medal: '2ND SILVER',
                  prize: secondPrize,
                  color: tokens.isLight
                      ? const Color(0xFF64748B)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildPursePod(
                  medal: '3RD BRONZE',
                  prize: thirdPrize,
                  color: tokens.isLight
                      ? const Color(0xFF9A5B20)
                      : const Color(0xFFCD7F32),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPursePod({
    required String medal,
    required String prize,
    required Color color,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: tokens.recessedSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            medal,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            prize,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }


  Widget _buildAthleteReadOnlyMatchupsAndPodiumTab(
    BuildContext context,
    Map<String, dynamic> event,
  ) {
    final matchups = (event['matchups'] is List)
        ? (event['matchups'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final categories = <String>{
      'ALL',
      for (final m in matchups)
        if ((m['categoryLabel'] ?? '').toString().trim().isNotEmpty)
          (m['categoryLabel'] ?? '').toString(),
    }.toList();

    final rounds = <int>{
      0,
      for (final m in matchups) (m['roundNumber'] as num?)?.toInt() ?? 1,
    }.toList()
      ..sort();

    final filtered = matchups.where((m) {
      if (_selectedMatchupCategoryFilter != 'ALL' &&
          (m['categoryLabel'] ?? '').toString() !=
              _selectedMatchupCategoryFilter) {
        return false;
      }
      if (_selectedMatchupRoundFilter > 0 &&
          ((m['roundNumber'] as num?)?.toInt() ?? 1) !=
              _selectedMatchupRoundFilter) {
        return false;
      }
      return true;
    }).toList();

    final completedFinals = matchups.where((m) {
      final s = (m['status'] ?? '').toString().toUpperCase();
      return (s == 'DONE' || s == 'COMPLETED') &&
          (m['winnerName'] ?? '').toString().isNotEmpty;
    }).toList();

    final tokens = ArmSphereThemeTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Prestigious Live Podium Standings Card (Read-Only Broadcast View)
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: tokens.denseCardSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: tokens.primaryAccent.withValues(alpha: 0.65),
              width: 1.2,
            ),
            boxShadow: tokens.cardElevationShadows,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.emoji_events_rounded,
                      color: tokens.primaryAccent, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'LIVE PODIUM & CHAMPIONSHIP WINNERS',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                        color: tokens.primaryAccent,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  StatusChip(
                    label: 'BROADCAST VIEW',
                    color: tokens.semanticEmerald,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (completedFinals.isEmpty)
                Text(
                  '1st Gold, 2nd Silver & 3rd Bronze podium winners appear automatically as division finals complete.',
                  style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                )
              else
                for (int i = 0; i < completedFinals.take(3).length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.primaryAccent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: tokens.primaryAccent),
                          ),
                          child: Text(
                            i == 0
                                ? '1ST GOLD'
                                : i == 1
                                    ? '2ND SILVER'
                                    : '3RD BRONZE',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                              color: tokens.primaryAccent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${completedFinals[i]['categoryLabel'] ?? 'Division'} • ${completedFinals[i]['winnerName']}',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: tokens.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Category & Round Filter Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final cat in categories)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: _selectedMatchupCategoryFilter == cat,
                    selectedColor: tokens.primaryAccent.withValues(alpha: 0.22),
                    backgroundColor: tokens.denseCardSurface,
                    label: Text(
                      cat,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: _selectedMatchupCategoryFilter == cat
                            ? tokens.primaryAccent
                            : tokens.textPrimary,
                      ),
                    ),
                    onSelected: (_) =>
                        setState(() => _selectedMatchupCategoryFilter = cat),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final r in rounds)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: _selectedMatchupRoundFilter == r,
                    selectedColor: tokens.primaryAccent.withValues(alpha: 0.20),
                    backgroundColor: tokens.denseCardSurface,
                    label: Text(
                      r == 0 ? 'All Rounds' : 'Round $r',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: _selectedMatchupRoundFilter == r
                            ? tokens.primaryAccent
                            : tokens.textPrimary,
                      ),
                    ),
                    onSelected: (_) =>
                        setState(() => _selectedMatchupRoundFilter = r),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Read-Only Broadcast Bout Plates (Table Assignments, 0L / 1L Badges, Red vs Gold Corner)
        for (final m in filtered)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Builder(
              builder: (_) {
                final status =
                    (m['status'] ?? 'PENDING').toString().toUpperCase();
                final isDone = status == 'DONE' || status == 'COMPLETED';
                final p1Losses = (m['player1Losses'] as num?)?.toInt() ?? 0;
                final p2Losses = (m['player2Losses'] as num?)?.toInt() ?? 0;

                return Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: tokens.denseCardSurface,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: isDone
                          ? tokens.jadeBadgeBorder
                          : tokens.primaryAccent.withValues(alpha: 0.35),
                    ),
                    boxShadow: tokens.cardElevationShadows,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          StatusChip(
                            label: 'TABLE ${m['tableNumber'] ?? 1}',
                            color: tokens.primaryAccent,
                            icon: Icons.table_restaurant_rounded,
                          ),
                          const SizedBox(width: 6),
                          StatusChip(
                            label: 'ROUND ${m['roundNumber'] ?? 1}',
                            color: tokens.combatSteelBlue,
                          ),
                          const Spacer(),
                          StatusChip(
                            label: status,
                            color: isDone ? tokens.semanticEmerald : tokens.semanticAmber,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        (m['categoryLabel'] ?? 'Open Division').toString(),
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: tokens.primaryAccent,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: tokens.recessedSurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border(
                                  left: BorderSide(
                                    color: tokens.combatCrimson,
                                    width: 3.0,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (m['player1Name'] ?? 'Athlete 1').toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13.5,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${m['player1Elo'] != null ? 'ELO ${m['player1Elo']}' : 'Unrated'} • ${p1Losses}L',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: p1Losses == 0
                                          ? tokens.semanticEmerald
                                          : tokens.semanticAmber,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              'VS',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w900,
                                fontSize: 11.5,
                                color: tokens.primaryAccent,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: tokens.recessedSurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border(
                                  right: BorderSide(
                                    color: tokens.primaryAccent,
                                    width: 3.0,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    (m['player2Name'] ?? 'Athlete 2').toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13.5,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${m['player2Elo'] != null ? 'ELO ${m['player2Elo']}' : 'Unrated'} • ${p2Losses}L',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: p2Losses == 0
                                          ? tokens.semanticEmerald
                                          : tokens.semanticAmber,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      if ((m['winnerName'] ?? '').toString().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: tokens.semanticEmerald.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.emoji_events_rounded,
                                  size: 15, color: tokens.semanticEmerald),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Winner: ${m['winnerName']} (${m['scoreLine'] ?? 'Official Result'})',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.semanticEmerald,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _metricColumn({
    required IconData icon,
    required String label,
    required String value,
    bool isHighlighted = false,
    String? badgeAsset,
    String? orgLogoUrl,
    String? orgName,
    String? orgAbbreviation,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (orgLogoUrl != null || orgName != null) ...[
                OrganizationCrestAvatar(
                  logoUrl: orgLogoUrl,
                  organizationName: orgName,
                  abbreviation: orgAbbreviation,
                  size: 16,
                  borderWidth: 0.9,
                  enableFullScreenViewer: true,
                ),
                const SizedBox(width: 5),
              ] else if (badgeAsset != null) ...[
                ArmSphereImage(
                  assetPath: badgeAsset,
                  width: 14,
                  height: 14,
                  semanticLabel: '$label official seal',
                ),
                const SizedBox(width: 4),
              ] else ...[
                Icon(icon, size: 13, color: tokens.textMuted),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: tokens.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          TabularMetricText(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isHighlighted ? tokens.primaryAccentLight : tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryFilterTray(Map<String, dynamic> event) {
    final tokens = ArmSphereThemeTokens.of(context);
    final chips = _resolveDynamicFilterChips(event);
    final effectiveSelected =
        chips.contains(_selectedCategory) ? _selectedCategory : 'ALL';
    if (chips.length <= 1) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.tune, size: 14, color: tokens.primaryAccent),
            const SizedBox(width: 6),
            Text(
              'Weight & Division Filter',
              style: TextStyle(
                fontFamily: 'Space Grotesk',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: chips.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final cat = chips[index];
              final isSelected = cat == effectiveSelected;
              return TactilePressWrapper(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedCategory = cat);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Color.alphaBlend(
                            tokens.primaryAccent.withValues(alpha: 0.16),
                            tokens.denseCardSurface,
                          )
                        : tokens.denseCardSurface,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                    border: Border.all(
                      color: isSelected
                          ? tokens.primaryAccent.withValues(alpha: 0.72)
                          : tokens.cardBorder,
                      width: isSelected ? 1.2 : 1.0,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      cat,
                      style: TextStyle(
                        fontFamily: 'Space Grotesk',
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isSelected ? tokens.primaryAccent : tokens.textPrimary,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLiveArenaTables(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final liveTablesAsync = ref.watch(eventLiveArenaTablesProvider(widget.tournamentId));

    return liveTablesAsync.when(
      loading: () => RepaintBoundary(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildArenaTableHeader(activeCount: null, isLoading: true),
            const SizedBox(height: 12),
            Container(
              height: 110,
              decoration: BoxDecoration(
                color: tokens.denseCardSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tokens.cardBorder, width: 1.0),
                boxShadow: tokens.cardElevationShadows,
              ),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.primaryAccent,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      error: (e, _) => RepaintBoundary(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildArenaTableHeader(activeCount: 0, isLoading: false),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: tokens.denseCardSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tokens.cardBorder, width: 1.0),
                boxShadow: tokens.cardElevationShadows,
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: tokens.combatCrimson, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Could not load live arena tables',
                      style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                    ),
                  ),
                  TextButton(
                    onPressed: () => ref.invalidate(eventLiveArenaTablesProvider(widget.tournamentId)),
                    child: Text('Retry', style: TextStyle(color: tokens.primaryAccent, fontSize: 12)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      data: (tables) {
        final filteredTables = tables.where((t) => _matchesCategory(
          _selectedCategory,
          [
            t['weightClass']?.toString() ?? '',
            t['arm']?.toString() ?? '',
          ].where((s) => s.isNotEmpty).join(' '),
          t['division']?.toString() ?? '',
        )).toList();

        final activeCount = tables.length;

        return RepaintBoundary(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildArenaTableHeader(activeCount: activeCount, isLoading: false),
              const SizedBox(height: 12),
              if (tables.isEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
                  decoration: BoxDecoration(
                    color: tokens.denseCardSurface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: tokens.cardBorder, width: 1.0),
                    boxShadow: tokens.cardElevationShadows,
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.sports_kabaddi, size: 34, color: tokens.textMuted.withValues(alpha: 0.7)),
                      const SizedBox(height: 10),
                      Text(
                        'No Live Arena Tables Active',
                        style: TextStyle(
                          fontFamily: 'Space Grotesk',
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Arena tables will appear here once matches are called to the table.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                      ),
                    ],
                  ),
                ),
              ] else if (filteredTables.isEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                  decoration: BoxDecoration(
                    color: tokens.denseCardSurface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: tokens.cardBorder, width: 1.0),
                    boxShadow: tokens.cardElevationShadows,
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.tune, size: 32, color: tokens.textMuted.withValues(alpha: 0.7)),
                      const SizedBox(height: 10),
                      Text(
                        'No Live Tables in $_selectedCategory',
                        style: TextStyle(
                          fontFamily: 'Space Grotesk',
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Select "ALL" to view active tables across all divisions.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                for (int i = 0; i < filteredTables.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _buildArenaTableCard(
                    context: context,
                    tableNumber: filteredTables[i]['tableNumber']?.toString() ?? 'TABLE ${i + 1}',
                    stageName: filteredTables[i]['stageName']?.toString() ?? 'Main Stage',
                    status: filteredTables[i]['status']?.toString() ?? 'IN BOUT',
                    statusColor: _resolveArenaStatusColor(filteredTables[i]['status']?.toString() ?? ''),
                    weightClass: filteredTables[i]['weightClass']?.toString() ?? '',
                    redCornerName: filteredTables[i]['redCornerName']?.toString() ?? 'TBD',
                    redCornerCountry: filteredTables[i]['redCornerCountry']?.toString() ?? '',
                    blueCornerName: filteredTables[i]['blueCornerName']?.toString() ?? 'TBD',
                    blueCornerCountry: filteredTables[i]['blueCornerCountry']?.toString() ?? '',
                    isLive: filteredTables[i]['isLive'] == true,
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildArenaTableHeader({required int? activeCount, bool isLoading = false}) {
    final tokens = ArmSphereThemeTokens.of(context);
    final hasActive = (activeCount ?? 0) > 0;
    final badgeColor = hasActive ? tokens.semanticEmerald : tokens.textSecondary;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Row(
            children: [
              Icon(Icons.sports_kabaddi, size: 16, color: tokens.primaryAccent),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Live Arena Tables',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Space Grotesk',
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: tokens.recessedSurface,
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            border: Border.all(
              color: badgeColor.withValues(alpha: 0.45),
              width: 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle, size: 8, color: badgeColor),
              const SizedBox(width: 5),
              Text(
                isLoading
                    ? 'SYNCING TABLES'
                    : (hasActive
                        ? '$activeCount TABLE${activeCount == 1 ? '' : 'S'} ACTIVE'
                        : '0 TABLES ACTIVE'),
                style: TextStyle(
                  fontFamily: 'Space Grotesk',
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: badgeColor,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  bool _matchesCategory(String filter, String weightClassFormatted, String division) {
    if (filter == 'ALL') return true;
    String normalize(String raw) => raw
        .toUpperCase()
        .replaceAll(RegExp(r'[•·|/,]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final normFilter = normalize(filter);
    final normWeight = normalize(weightClassFormatted);
    final normDiv = normalize(division);

    final fCompact = normFilter.replaceAll(' ', '');
    final wCompact = normWeight.replaceAll(' ', '');
    final dCompact = normDiv.replaceAll(' ', '');
    if (wCompact.contains(fCompact) || dCompact.contains(fCompact)) return true;

    final tokens = normFilter
        .split(' ')
        .where((s) => s.isNotEmpty && s != 'ARM');
    return tokens.every(
      (token) => normWeight.contains(token) || normDiv.contains(token),
    );
  }

  Color _resolveArenaStatusColor(String status) {
    final tokens = ArmSphereThemeTokens.of(context);
    switch (status.toUpperCase()) {
      case 'IN BOUT':
        return tokens.semanticEmerald;
      case 'ON DECK':
        return tokens.primaryAccentLight;
      case 'READY':
        return tokens.primaryAccent;
      default:
        return tokens.textSecondary;
    }
  }

  Widget _buildArenaTableCard({
    required BuildContext context,
    required String tableNumber,
    required String stageName,
    required String status,
    required Color statusColor,
    required String weightClass,
    required String redCornerName,
    required String redCornerCountry,
    required String blueCornerName,
    required String blueCornerCountry,
    required bool isLive,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final semanticLabel = '$tableNumber, $stageName, $status, $weightClass. Red corner: $redCornerName. Blue corner: $blueCornerName.';
    return Semantics(
      label: semanticLabel,
      button: true,
      child: TactilePressWrapper(
        onTap: () {
          HapticFeedback.selectionClick();
          context.push('/tournament/${widget.tournamentId}/brackets');
        },
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.denseCardSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isLive
                  ? tokens.semanticEmerald.withValues(alpha: 0.55)
                  : tokens.cardBorder,
              width: isLive ? 1.2 : 1.0,
            ),
            boxShadow: tokens.cardElevationShadows,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: tokens.recessedSurface,
                          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.50),
                            width: 1.0,
                          ),
                        ),
                        child: Text(
                          tableNumber,
                          style: TextStyle(
                            fontFamily: 'Space Grotesk',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: tokens.primaryAccent,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        stageName,
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      border: Border.all(color: statusColor.withValues(alpha: 0.55), width: 1.0),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isLive) ...[
                          Icon(Icons.circle, size: 6, color: tokens.semanticEmerald),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          status,
                          style: TextStyle(
                            fontFamily: 'Space Grotesk',
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: statusColor,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                weightClass,
                style: TextStyle(
                  fontFamily: 'Space Grotesk',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: tokens.combatCrimson,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            redCornerCountry.isNotEmpty
                                ? '$redCornerName ($redCornerCountry)'
                                : redCornerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      'VS',
                      style: TextStyle(
                        fontFamily: 'Space Grotesk',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: tokens.combatSteelBlue,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            blueCornerCountry.isNotEmpty
                                ? '$blueCornerName ($blueCornerCountry)'
                                : blueCornerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, size: 16, color: tokens.textMuted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tournament Brackets Screen — real data from GET /tournaments/events/:id/brackets.
class TournamentBracketsScreen extends ConsumerStatefulWidget {
  final String tournamentId;

  const TournamentBracketsScreen({super.key, required this.tournamentId});

  @override
  ConsumerState<TournamentBracketsScreen> createState() => _TournamentBracketsScreenState();
}

class _TournamentBracketsScreenState extends ConsumerState<TournamentBracketsScreen> {
  String? _selectedBracketId;
  bool _isSpatialView = true;

  @override
  Widget build(BuildContext context) {
    final effectiveTournamentId = widget.tournamentId.isNotEmpty
        ? widget.tournamentId
        : (ref.watch(tournamentProvider).valueOrNull?.firstOrNull?['id']?.toString() ?? '');

    final bracketsAsync = effectiveTournamentId.isNotEmpty
        ? ref.watch(eventBracketsProvider(effectiveTournamentId))
        : const AsyncValue<List<dynamic>>.loading();

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 4,
        flexibleSpace: const CrystalHeaderStageBar(domain: ArmSphereStageDomain.events),
        leading: const CrystalBackButton(fallbackRoute: '/tournaments'),
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'Tournament Brackets',
            style: TextStyle(fontFamily: 'Space Grotesk', fontWeight: FontWeight.w700),
          ),
        ),
        actions: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(_isSpatialView ? Icons.view_list_rounded : Icons.account_tree_rounded),
            tooltip: _isSpatialView ? 'Switch to List View' : 'Switch to Spatial Tree',
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() => _isSpatialView = !_isSpatialView);
            },
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.refresh, color: AppTheme.textSecondary),
            tooltip: 'Refresh Brackets',
            onPressed: () {
              HapticFeedback.selectionClick();
              if (effectiveTournamentId.isNotEmpty) {
                ref.invalidate(eventBracketsProvider(effectiveTournamentId));
              }
              if (_selectedBracketId != null) {
                ref.invalidate(bracketDetailsProvider(_selectedBracketId!));
              }
            },
          ),
          const CrystalHomeButton(),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.events),
          ),
          bracketsAsync.when(
            loading: () => const CrystalScreenLoadingView(itemCount: 3, cardHeight: 112),
            error: (e, _) => ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const SizedBox(height: 80),
                const Center(child: Icon(Icons.error_outline, size: 44, color: AppTheme.error)),
                const SizedBox(height: 12),
                Center(
                  child: Text(
                    'Could not load brackets',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(color: AppTheme.textPrimary),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: ElevatedButton.icon(
                    onPressed: () => ref.invalidate(eventBracketsProvider(widget.tournamentId)),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Retry'),
                  ),
                ),
              ],
            ),
            data: (brackets) {
              if (brackets.isEmpty) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                  children: [
                    ElevatedActionCard(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppTheme.goldPrimary.withValues(alpha: 0.45),
                                width: 1.2,
                              ),
                            ),
                            child: const Icon(
                              Icons.account_tree_outlined,
                              size: 38,
                              color: AppTheme.goldPrimary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'No brackets published yet.',
                            style: TextStyle(
                              fontFamily: 'Space Grotesk',
                              color: AppTheme.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Matchups will appear once tournament directors generate brackets.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                          ),
                          const SizedBox(height: 18),
                          OutlinedButton.icon(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              if (effectiveTournamentId.isNotEmpty) {
                                ref.invalidate(eventBracketsProvider(effectiveTournamentId));
                              }
                            },
                            icon: const Icon(Icons.refresh_rounded, size: 16, color: AppTheme.goldPrimary),
                            label: const Text(
                              'SYNC BRACKETS',
                              style: TextStyle(
                                fontFamily: 'Space Grotesk',
                                fontWeight: FontWeight.w800,
                                fontSize: 11.5,
                                color: AppTheme.goldPrimary,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }
              final selected = _selectedBracketId != null &&
                      brackets.any((b) => b['id']?.toString() == _selectedBracketId)
                  ? _selectedBracketId!
                  : brackets.first['id']?.toString();

              return Column(
                children: [
                  // Bracket selector — one chip per category bracket.
                  Container(
                    height: 52,
                    color: Colors.transparent,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      children: [
                        for (final b in brackets)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(
                                '${b['division'] ?? ''} ${b['weightClass'] ?? ''} ${b['arm'] ?? ''}'.trim(),
                                style: TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  fontSize: 12,
                                  color: b['id']?.toString() == selected
                                      ? AppTheme.goldPrimary
                                      : const Color(0xFFCBD5E1),
                                  fontWeight: b['id']?.toString() == selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              selected: b['id']?.toString() == selected,
                              backgroundColor: Colors.transparent,
                              selectedColor: Colors.transparent,
                              surfaceTintColor: Colors.transparent,
                              side: BorderSide(
                                color: b['id']?.toString() == selected
                                    ? const Color(0x73D4AF5A)
                                    : const Color(0x2EFFFFFF),
                                width: b['id']?.toString() == selected ? 1.2 : 1.0,
                              ),
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setState(() => _selectedBracketId = b['id']?.toString());
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(child: _buildBracketMatches(selected)),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBracketMatches(String? bracketId) {
    if (bracketId == null || bracketId.isEmpty) {
      return const Center(child: Text('Select a bracket.', style: TextStyle(color: AppTheme.textMuted)));
    }
    final detailAsync = ref.watch(bracketDetailsProvider(bracketId));
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(bracketDetailsProvider(bracketId)),
      child: detailAsync.when(
        loading: () => const CrystalScreenLoadingView(itemCount: 3, cardHeight: 112),
        error: (e, _) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Could not load bracket: $e', textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textMuted)),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: () => ref.invalidate(bracketDetailsProvider(bracketId)),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Retry'),
              ),
            ),
          ],
        ),
        data: (bracket) {
          final status = (bracket['status']?.toString() ?? '').toUpperCase();
          final matches = (bracket['matches'] as List?) ?? const [];
          if (matches.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                ElevatedActionCard(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(Icons.hourglass_empty, color: AppTheme.goldPrimary, size: 24),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              status.isEmpty ? 'Bracket Pending' : 'Status: $status',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Matchups appear once the organizer generates them.',
                              style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }

          if (_isSpatialView) {
            final matchesList = matches
                .map((m) => Map<String, dynamic>.from(m as Map))
                .toList();
            final format = bracket['format']?.toString().toUpperCase() ?? '';
            final prefix = format == 'DOUBLE_ELIMINATION' ? 'WINNERS' : 'BRACKET';
            return BracketTreeWidget(
              matches: matchesList,
              titlePrefix: prefix,
            );
          }

          // Group by round for honest round-by-round rendering.
          final rounds = <int, List<Map<String, dynamic>>>{};
          for (final raw in matches) {
            final m = Map<String, dynamic>.from(raw);
            final round = (m['round'] as num?)?.toInt() ?? 0;
            rounds.putIfAbsent(round, () => []).add(m);
          }
          final sortedRounds = rounds.keys.toList()..sort();

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: sortedRounds.length,
            separatorBuilder: (_, __) => const SizedBox(height: 16),
            itemBuilder: (context, index) {
              final round = sortedRounds[index];
              final roundMatches = rounds[round]!
                ..sort((a, b) => ((a['matchIndex'] as num?)?.toInt() ?? 0)
                    .compareTo((b['matchIndex'] as num?)?.toInt() ?? 0));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      border: Border.all(color: const Color(0x73D4AF5A), width: 1.0),
                    ),
                    child: Text(
                      bracket['format']?.toString() == 'DOUBLE_ELIMINATION'
                          ? 'Round $round (${_bracketTypeLabel(roundMatches.first)})'
                          : 'Round $round',
                      style: const TextStyle(
                        fontFamily: 'Space Grotesk',
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: AppTheme.goldPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final m in roundMatches)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _matchCard(m),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  String _bracketTypeLabel(Map<String, dynamic> m) {
    switch ((m['bracketType']?.toString() ?? '').toUpperCase()) {
      case 'WINNERS':
        return 'Winners Bracket';
      case 'LOSERS':
        return 'Elimination Bracket';
      case 'GRAND_FINAL':
        return 'Grand Championship Final';
      default:
        return m['bracketType']?.toString() ?? '';
    }
  }

  Widget _matchCard(Map<String, dynamic> m) {
    final aName = m['athleteAName']?.toString() ?? 'TBD';
    final bName = m['athleteBName']?.toString() ?? 'TBD';
    final winnerId = m['winnerId']?.toString() ?? '';
    final aWins = winnerId.isNotEmpty && winnerId == (m['athleteAId']?.toString() ?? '');
    final bWins = winnerId.isNotEmpty && winnerId == (m['athleteBId']?.toString() ?? '');
    final scoreLine = m['scoreLine']?.toString() ?? '';
    final isCompleted = (m['status']?.toString().toUpperCase()) == 'COMPLETED';

    return ElevatedActionCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  aName,
                  style: TextStyle(
                    fontFamily: 'Space Grotesk',
                    fontWeight: aWins ? FontWeight.w800 : FontWeight.w500,
                    color: aWins ? AppTheme.goldPrimary : AppTheme.textPrimary,
                    fontSize: 14,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('vs', style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
              ),
              Expanded(
                child: Text(
                  bName,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontFamily: 'Space Grotesk',
                    fontWeight: bWins ? FontWeight.w800 : FontWeight.w500,
                    color: bWins ? AppTheme.goldPrimary : AppTheme.textPrimary,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          if (m['athleteAElo'] != null || m['athleteBElo'] != null) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'ELO ${(m['athleteAElo'] as num?)?.toInt() ?? '—'}',
                  style: const TextStyle(fontSize: 10, color: AppTheme.textMuted, fontFamily: 'Space Grotesk'),
                ),
                Text(
                  'ELO ${(m['athleteBElo'] as num?)?.toInt() ?? '—'}',
                  style: const TextStyle(fontSize: 10, color: AppTheme.textMuted, fontFamily: 'Space Grotesk'),
                ),
              ],
            ),
          ],
          const Divider(height: 16, thickness: 1, color: Color(0x22FFFFFF)),
          Row(
            children: [
              Icon(
                isCompleted ? Icons.check_circle_outline : Icons.schedule,
                size: 14,
                color: isCompleted ? AppTheme.success : AppTheme.textMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  scoreLine.isNotEmpty
                      ? '${m['status'] ?? ''} • $scoreLine'
                      : '${m['status'] ?? 'SCHEDULED'}',
                  style: TextStyle(
                    fontSize: 11,
                    color: isCompleted ? AppTheme.success : AppTheme.textMuted,
                    fontWeight: isCompleted ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
