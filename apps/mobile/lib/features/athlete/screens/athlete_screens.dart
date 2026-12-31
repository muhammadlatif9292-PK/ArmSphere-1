import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/widgets/account_switcher_sheet.dart';
import '../../../core/config/map_config.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/image_upload_helper.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/armsphere_location_picker.dart';
import '../../../core/widgets/certification_issuer_card.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/full_screen_media_viewer.dart';
import '../../../core/widgets/mythic_asset_image.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_shimmer_placeholder.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../../core/widgets/achievements_section.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/cache/mythic_swr_cache.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/live_matches_provider.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/providers/rankings_provider.dart';
import '../../../core/providers/messaging_provider.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/social_provider.dart';
import '../../../core/providers/visual_preferences_provider.dart';
import '../../../core/widgets/mythic_swr_banner.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/storage/hive_storage.dart';
import '../../../core/widgets/armsphere_qr_scanner_modal.dart';
import '../../../core/widgets/crystal_modal_sheet.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/hold_and_slide_qr_button.dart';
import '../../../core/widgets/official_qr_pass_sheet.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/championship_name_marquee.dart';
import '../models/arena_athlete_summary.dart';
import '../models/physical_biometrics.dart';
import '../widgets/arena_upcoming_carousel.dart';
import '../widgets/next_competition_card.dart';
import '../../tournament/services/tournament_offline_store.dart';
import '../../verification/models/verification_models.dart';
import '../../verification/providers/verification_provider.dart';
import '../../verification/widgets/verification_status_widgets.dart';
import '../../sharing/models/share_card_models.dart';
import '../../sharing/widgets/share_card_preview_sheet.dart';
import '../../sharing/widgets/shareable_fighter_card_widget.dart';
import '../../match/screens/peer_match_composer_screen.dart';

const Map<int, String> _months = {
  1: 'Jan',
  2: 'Feb',
  3: 'Mar',
  4: 'Apr',
  5: 'May',
  6: 'Jun',
  7: 'Jul',
  8: 'Aug',
  9: 'Sep',
  10: 'Oct',
  11: 'Nov',
  12: 'Dec',
};

String _fmtDate(dynamic iso) {
  final d = DateTime.tryParse(iso?.toString() ?? '');
  if (d == null) return '';
  return '${d.day} ${_months[d.month] ?? ''} ${d.year}';
}

String _getDivisionBadge(dynamic weightVal, dynamic weightClassStr) {
  final cls = weightClassStr?.toString().toLowerCase() ?? '';
  if (cls.contains('heavy') || cls.contains('open') || cls.contains('+'))
    return ArmSphereAssets.badgeHeavy;
  if (cls.contains('light')) return ArmSphereAssets.badgeLight;
  if (cls.contains('junior')) return ArmSphereAssets.badgeJunior;
  if (cls.contains('master')) return ArmSphereAssets.badgeMasters;
  final w = (weightVal is num)
      ? weightVal.toDouble()
      : double.tryParse(weightVal?.toString() ?? '') ?? 85.0;
  if (w >= 95) return ArmSphereAssets.badgeHeavy;
  if (w >= 75) return ArmSphereAssets.badgeMiddle;
  return ArmSphereAssets.badgeLight;
}

/// Athlete Dashboard Screen (Canary 2 Specification)
///
/// Grounded in:
/// - `docs/design/69_CANARY_IMPLEMENTATION_SPEC.md#canary-2`
/// - `docs/design/66_ARMSPHERE_SIGNATURE_INTERACTIONS.md` (SIG-3, SIG-4, SIG-7)
/// - `docs/design/68_PREMIUM_EXPERIENCE_CONVERGENCE.md` (Unbundled Surface Architecture)
/// - `docs/design/71_ARMSPHERE_DREAM_GOAL_AND_ANTI_DRIFT_CONSTITUTION.md`
class AthleteDashboardScreen extends ConsumerStatefulWidget {
  const AthleteDashboardScreen({super.key});

  @override
  ConsumerState<AthleteDashboardScreen> createState() =>
      _AthleteDashboardScreenState();
}

class _AthleteDashboardScreenState
    extends ConsumerState<AthleteDashboardScreen> {
  bool _isRightArm = true;
  int _intelDeckTab = 0; // 0: Recent Bouts, 1: Global Top 3

  void _setActiveArm(bool rightArm) {
    if (_isRightArm == rightArm) return;
    HapticFeedback.selectionClick();
    setState(() => _isRightArm = rightArm);
    ref.read(rankingsArmProvider.notifier).state = rightArm ? 'RIGHT' : 'LEFT';
  }

  String _extractQrUserId(String raw) {
    final clean = raw.trim();
    const prefix = 'ARMSPHERE-ATHLETE-QR:';
    if (clean.toUpperCase().startsWith(prefix)) {
      return clean.substring(prefix.length).trim();
    }
    return clean;
  }

  Future<void> _openScanMatchScanner(BuildContext context) async {
    final authUser = ref.read(authProvider).userProfile;
    final userNode =
        authUser?['user'] is Map ? authUser!['user'] as Map : authUser;
    final ownIds = <String>{
      if (userNode?['id'] != null) userNode!['id'].toString().trim().toLowerCase(),
      if (authUser?['id'] != null) authUser!['id'].toString().trim().toLowerCase(),
      if (userNode?['athleteProfileId'] != null)
        userNode!['athleteProfileId'].toString().trim().toLowerCase(),
      if (authUser?['athleteProfileId'] != null)
        authUser!['athleteProfileId'].toString().trim().toLowerCase(),
    }..removeWhere((e) => e.isEmpty);

    final scannedId = await showArmSphereQrScanner<String>(
      context: context,
      title: 'Scan Match QR',
      subtitle: "Align your opponent's permanent Profile QR to start a 1v1 match",
      manualHint: 'Paste ARMSPHERE-ATHLETE-QR or User ID',
      manualButtonLabel: 'Verify Opponent',
      onValidate: (raw) async {
        final extracted = _extractQrUserId(raw);
        if (extracted.isEmpty) {
          return const QrScanValidationResult<String>.invalid(
            'Enter or scan a valid ArmSphere athlete QR code.',
          );
        }
        if (ownIds.contains(extracted.toLowerCase())) {
          return const QrScanValidationResult<String>.invalid(
            'You cannot scan your own QR code for a 1v1 match.',
          );
        }
        return QrScanValidationResult<String>.valid(extracted);
      },
    );

    if (scannedId == null || scannedId.isEmpty || !mounted) return;

    Map<String, dynamic>? opponent;
    try {
      final profile =
          await ref.read(athleteRepositoryProvider).getProfile(scannedId);
      if (profile.isNotEmpty) {
        opponent = profile;
      }
    } catch (_) {}

    if (!mounted) return;
    final targetProfileId = (opponent?['id'] ?? scannedId).toString();
    await Navigator.of(this.context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PeerMatchComposerScreen(
          opponentId: targetProfileId,
          opponentInitialData: opponent,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final authState = ref.watch(authProvider);
    final profile = authState.userProfile ?? const <String, dynamic>{};
    final profileAsync = ref.watch(athleteProfileProvider);
    final arenaSwrMeta = ref.watch(arenaSwrMetaProvider);
    final p = profileAsync.valueOrNull ?? profile;
    final myProfileId =
        profileAsync.valueOrNull?['id']?.toString() ?? profile['id']?.toString();
    final matchesAsync = ref.watch(liveMatchesProvider);
    final tournamentsAsync = ref.watch(tournamentProvider);
    final myRegistrationsAsync = ref.watch(myRegistrationsProvider);
    final myTeamsAsync = ref.watch(myTeamsProvider);
    final conversationsAsync = ref.watch(conversationsProvider);
    final notificationsAsync = ref.watch(notificationProvider);
    final rankingsAsync = ref.watch(rankingsProvider);
    final trainingLogsAsync = myProfileId == null
        ? const AsyncValue<List<Map<String, dynamic>>>.data([])
        : ref.watch(trainingLogProvider(myProfileId));
    final prsAsync = myProfileId == null
        ? const AsyncValue<List<Map<String, dynamic>>>.data([])
        : ref.watch(trainingLogPRsProvider(myProfileId));

    VisualPreferencesState visualPrefs;
    try {
      visualPrefs = ref.watch(visualPreferencesProvider);
    } catch (_) {
      visualPrefs = const VisualPreferencesState();
    }

    final myTeams = myTeamsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final conversations =
        conversationsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final bool hasUnreadMessages = conversations.any(
      (c) => ((c['unreadCount'] as num?)?.toInt() ?? 0) > 0,
    );
    final notifications =
        notificationsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final bool hasUnreadNotifications = notifications.any((n) {
      if (n.containsKey('isRead')) return n['isRead'] == false;
      if (n.containsKey('read')) return n['read'] == false;
      if (n.containsKey('readAt')) return n['readAt'] == null;
      return false;
    });

    // Single canonical Athlete summary powering Hero, ELO, Standing & Team
    final ArenaAthleteSummary summary = resolveArenaAthleteSummary(
      authProfile: profile,
      athleteProfile: profileAsync.valueOrNull ?? const <String, dynamic>{},
      myTeams: myTeams,
      customPortraitImage: visualPrefs.customPortraitImage,
    );

    final int? currentElo = summary.activeArmElo(_isRightArm);
    final int? otherArmElo = summary.otherArmElo(_isRightArm);
    final String otherArmLabel = _isRightArm ? 'LEFT' : 'RIGHT';

    final rawRegistrations =
        myRegistrationsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final rawTournaments =
        tournamentsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final hive = ref.watch(hiveStorageProvider);
    List<Map<String, dynamic>> tournaments = rawTournaments;
    try {
      final mergedReleased = TournamentOfflineStore.getAllReleasedTournaments(
        hive: hive,
        serverEvents: rawTournaments,
      ).where(TournamentOfflineStore.isReleasedTournament).toList();
      if (mergedReleased.isNotEmpty) {
        tournaments = mergedReleased;
      }
    } catch (_) {}

    final registrations = mergeAthleteRegistrationsForArena(
      myRegistrations: rawRegistrations,
      tournaments: tournaments,
      resolveTournamentRegistration: (t) {
        try {
          return TournamentOfflineStore.findAthleteRegistrationForTournament(
            tournament: t,
            tournamentIdOverride: t['id']?.toString(),
            userProfile: authState.userProfile,
            athleteProfile: profileAsync.valueOrNull,
            myRegistrations: rawRegistrations,
            hive: hive,
          );
        } catch (_) {
          return null;
        }
      },
    );
    final activeRegistrations = resolveActiveRegistrationSummaries(
      registrations: registrations,
      tournaments: tournaments,
    );
    final List<Map<String, dynamic>> myTeamChallenges = <Map<String, dynamic>>[];
    for (final team in myTeams) {
      final teamId = team['id']?.toString().trim() ?? '';
      if (teamId.isEmpty) continue;
      final challenges =
          ref.watch(teamChallengesProvider(teamId)).valueOrNull ??
              const <Map<String, dynamic>>[];
      myTeamChallenges.addAll(challenges);
    }
    final carouselSlides = buildArenaCarouselSlides(
      activeRegistrations: activeRegistrations,
      tournaments: tournaments,
      teamChallenges: myTeamChallenges,
    );

    final ArenaTrainingPreviewSummary trainingPreview =
        resolveArenaTrainingPreview(
      trainingLogs:
          trainingLogsAsync.valueOrNull ?? const <Map<String, dynamic>>[],
      prs: prsAsync.valueOrNull ?? const <Map<String, dynamic>>[],
    );

    final bool isEmptyFirstLoad =
        profileAsync.isLoading && !profileAsync.hasValue && profile.isEmpty;
    final bool isEmptyFirstError =
        profileAsync.hasError && !profileAsync.hasValue && profile.isEmpty;

    final double bottomDockGap = MainShellScope.dockTopBoundary(context);
    final double scrollBottomPadding =
        MainShellScope.dockedScrollBottomPadding(context);

    return Scaffold(
      backgroundColor: tokens.canvas,
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Dual-theme Arena Backdrop (`bg_arena_mythic_obsidian.webp` in Forged Mythic,
          // `stageArena9x16` in Classic Arena — edge-only showcase gradient, zero BackdropFilter)
          const Positioned.fill(
            child: CrystalStageBackdrop(
              domain: ArmSphereStageDomain.arena,
            ),
          ),
          SafeArea(
            bottom: false,
            child: TabForegroundTransition(
              tabIndex: 0,
              child: Column(
              children: [
                // ========================================================
                // TOP MINIMAL BRAND HEADER (Search, Inbox & Notifications)
                // ========================================================
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
                  child: _buildBrandHeader(
                    context,
                    profile,
                    summary.displayName,
                    hasUnreadMessages: hasUnreadMessages,
                    hasUnreadNotifications: hasUnreadNotifications,
                  ),
                ),
                Expanded(
                  child: CrystalVaporDissolve(
                    bottomMargin: bottomDockGap,
                    child: RefreshIndicator(
                      color: tokens.primaryAccent,
                      backgroundColor: tokens.cardSurface,
                      onRefresh: () async {
                        HapticFeedback.mediumImpact();
                        await Future.wait([
                          ref.read(athleteProfileProvider.notifier).refresh(),
                          ref.read(conversationsProvider.notifier).refresh(),
                          ref.read(rankingsProvider.notifier).refresh(),
                        ]);
                        ref.invalidate(liveMatchesProvider);
                        ref.invalidate(tournamentProvider);
                        ref.invalidate(myRegistrationsProvider);
                        ref.invalidate(myTeamsProvider);
                        ref.invalidate(notificationProvider);
                        if (myProfileId != null) {
                          ref.invalidate(trainingLogProvider(myProfileId));
                          ref.invalidate(trainingLogPRsProvider(myProfileId));
                        }
                      },
                      child: SingleChildScrollView(
                        key: const PageStorageKey<String>('arena_tab_scroll'),
                        controller:
                            MainShellScope.scrollControllerForTab(context, 0),
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          16,
                          8,
                          16,
                          scrollBottomPadding,
                        ),
                        child: isEmptyFirstLoad
                            ? _buildArenaFirstLoadSkeleton(tokens)
                            : isEmptyFirstError
                                ? _buildArenaFirstLoadError(
                                    tokens: tokens,
                                    onRetry: () => ref
                                        .read(athleteProfileProvider.notifier)
                                        .refresh(),
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      MythicSwrStatusBanner(
                                        meta: arenaSwrMeta,
                                        refreshingLabel:
                                            'Syncing Arena telemetry…',
                                        errorLabel:
                                            'Showing cached Arena profile · Refresh failed',
                                        onRetry: () => ref
                                            .read(
                                                athleteProfileProvider.notifier)
                                            .refresh(),
                                      ),
                                      // ========================================================
                                      // 1. CANONICAL ATHLETE HERO IDENTITY CARD
                                      // ========================================================
                                      _buildAthleteCinematicBanner(
                                        context: context,
                                        summary: summary,
                                        currentElo: currentElo,
                                        isRightArm: _isRightArm,
                                        onToggleArm: () =>
                                            _setActiveArm(!_isRightArm),
                                        heroConfig: visualPrefs
                                            .resolveAthleteHeroConfig(
                                          profileAvatarUrl: summary.avatarUrl,
                                        ),
                                        cardBannerImage: visualPrefs
                                            .effectiveCardBannerImage,
                                        verificationStatus: ref
                                            .watch(verificationStatusProvider)
                                            .valueOrNull,
                                        profileMap: <String, dynamic>{
                                          ...(p.isNotEmpty ? p : profile),
                                          'verifiedRoles':
                                              authState.verifiedRoles,
                                          'userRole': authState.activeRole ??
                                              (p.isNotEmpty ? p : profile)[
                                                  'userRole'] ??
                                              (p.isNotEmpty ? p : profile)[
                                                  'role'],
                                        },
                                        onVerificationTap: () {
                                          HapticFeedback.selectionClick();
                                          context.push('/verification');
                                        },
                                        onTeamTap: () {
                                          HapticFeedback.selectionClick();
                                          if (summary.primaryTeamId != null &&
                                              summary
                                                  .primaryTeamId!.isNotEmpty) {
                                            context.push(
                                                '/teams/${summary.primaryTeamId}');
                                          } else {
                                            context.push('/teams');
                                          }
                                        },
                                        onQrTap: () => OfficialQrPassSheet.show(
                                          context: context,
                                          ref: ref,
                                          onScanOpponent: () =>
                                              _openScanMatchScanner(context),
                                        ),
                                        onScanMatchTap: () =>
                                            _openScanMatchScanner(context),
                                        qrHintHiveStorage: () {
                                          try {
                                            return ref.read(hiveStorageProvider);
                                          } catch (_) {
                                            return null;
                                          }
                                        }(),
                                      ),
                                      const SizedBox(height: AppTheme.space16),

                                      // ========================================================
                                      // 2. DUAL-ARM ELO & 9-LIFT TRAINING/PR RAIL
                                      // ========================================================
                                      Text(
                                        'COMPETITIVE STANDING',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          letterSpacing: 0.8,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 10.5,
                                          color: tokens.textMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      _buildCombatTelemetryDual(
                                        context: context,
                                        summary: summary,
                                        currentElo: currentElo,
                                        otherArmElo: otherArmElo,
                                        otherArmLabel: otherArmLabel,
                                        trainingLogsAsync: trainingLogsAsync,
                                        prsAsync: prsAsync,
                                        trainingPreview: trainingPreview,
                                        myProfileId: myProfileId,
                                      ),
                                      const SizedBox(height: AppTheme.space16),

                                      // ========================================================
                                      // 2B. QUICK COMMANDS RAIL
                                      // ========================================================
                                      Text(
                                        'QUICK COMMANDS',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          letterSpacing: 0.8,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 10.5,
                                          color: tokens.textMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: _QuickCommandTile(
                                              key: const ValueKey(
                                                  'quick_cmd_teams'),
                                              icon: Icons.groups_outlined,
                                              label: 'Teams &\nClubs',
                                              accentColor:
                                                  tokens.combatSteelBlue,
                                              tokens: tokens,
                                              onTap: () {
                                                HapticFeedback.selectionClick();
                                                context.push('/teams');
                                              },
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: _QuickCommandTile(
                                              key: const ValueKey(
                                                  'quick_cmd_community'),
                                              icon: Icons.forum_outlined,
                                              label: 'Community\nFeed',
                                              accentColor: tokens.primaryAccent,
                                              tokens: tokens,
                                              onTap: () {
                                                HapticFeedback.selectionClick();
                                                context.push('/community/feed');
                                              },
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: _QuickCommandTile(
                                              key: const ValueKey(
                                                  'quick_cmd_training'),
                                              icon:
                                                  Icons.fitness_center_rounded,
                                              label: 'Training\n& PRs',
                                              accentColor:
                                                  tokens.semanticEmerald,
                                              tokens: tokens,
                                              onTap: () {
                                                HapticFeedback.selectionClick();
                                                if (myProfileId != null &&
                                                    myProfileId.isNotEmpty) {
                                                  context.push(
                                                      '/athlete/$myProfileId/training-log');
                                                } else {
                                                  context.push(
                                                      '/athlete/profile');
                                                }
                                              },
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: _QuickCommandTile(
                                              key: const ValueKey(
                                                  'quick_cmd_events'),
                                              icon: Icons.event_note_rounded,
                                              label: 'My\nEvents',
                                              accentColor: tokens.semanticAmber,
                                              tokens: tokens,
                                              onTap: () {
                                                HapticFeedback.selectionClick();
                                                context.push(
                                                    '/athlete/competitions');
                                              },
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: AppTheme.space16),

                                      // ========================================================
                                      // 3. SMART UPCOMING EVENTS & TEAM WARS CAROUSEL
                                      // ========================================================
                                      ArenaUpcomingCarousel(
                                        slides: carouselSlides,
                                        ref: ref,
                                      ),
                                      const SizedBox(height: AppTheme.space16),

                                      // ========================================================
                                      // 4. ACTIVITY DECK (RECENT BOUTS & TOP STANDINGS)
                                      // ========================================================
                                      _buildIntelligenceDeck(
                                        context: context,
                                        matchesAsync: matchesAsync,
                                        rankingsAsync: rankingsAsync,
                                        myProfileId: myProfileId,
                                      ),
                                      const SizedBox(height: AppTheme.space24),

                                      // ========================================================
                                      // 5. 9-LIFT PERSONAL RECORDS PREVIEW (TABULAR NUMBERS)
                                      // ========================================================
                                      if (trainingPreview.topPrs.isNotEmpty)
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    'PERSONAL RECORDS & LIFTS',
                                                    style: TextStyle(
                                                      fontFamily:
                                                          AppTheme.fontDisplay,
                                                      letterSpacing: 0.8,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 10.5,
                                                      color: tokens.textMuted,
                                                    ),
                                                  ),
                                                ),
                                                GestureDetector(
                                                  onTap: () {
                                                    HapticFeedback
                                                        .selectionClick();
                                                    if (myProfileId != null) {
                                                      context.push(
                                                          '/athlete/$myProfileId/training-log');
                                                    }
                                                  },
                                                  child: Text(
                                                    '9-LIFT LOG',
                                                    style: TextStyle(
                                                      fontFamily:
                                                          AppTheme.fontDisplay,
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      letterSpacing: 0.7,
                                                      color:
                                                          tokens.primaryAccent,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 10),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: [
                                                for (final pr in trainingPreview
                                                    .topPrs)
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 12,
                                                      vertical: 8,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: tokens.cardSurface
                                                          .withValues(
                                                              alpha: 0.92),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              10),
                                                      border: Border.all(
                                                        color:
                                                            tokens.cardBorder,
                                                        width: 1.0,
                                                      ),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Flexible(
                                                          child: Text(
                                                            pr.exerciseLabel,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontFamily: AppTheme
                                                                  .fontBody,
                                                              fontSize: 12,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: tokens
                                                                  .textPrimary,
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                            width: 8),
                                                        TabularMetricText(
                                                          pr.formattedWeight,
                                                          style: TextStyle(
                                                            fontFamily: AppTheme
                                                                .fontDisplay,
                                                            fontSize: 13,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color: tokens
                                                                .primaryAccent,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArenaFirstLoadSkeleton(ArmSphereThemeTokens tokens) {
    return MythicShimmerScope(
      child: Column(
        key: const ValueKey<String>('arena_first_load_skeleton'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          MythicShimmerPlaceholder(
            width: double.infinity,
            height: 224,
            borderRadius: 20,
          ),
          SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                flex: 6,
                child: MythicShimmerPlaceholder(
                  width: double.infinity,
                  height: 136,
                  borderRadius: 18,
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                flex: 4,
                child: MythicShimmerPlaceholder(
                  width: double.infinity,
                  height: 136,
                  borderRadius: 18,
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          MythicShimmerPlaceholder(
            width: double.infinity,
            height: 144,
            borderRadius: 18,
          ),
          SizedBox(height: 16),
          MythicShimmerPlaceholder(
            width: double.infinity,
            height: 180,
            borderRadius: 18,
          ),
        ],
      ),
    );
  }

  Widget _buildArenaFirstLoadError({
    required ArmSphereThemeTokens tokens,
    required VoidCallback onRetry,
  }) {
    return ForgedSurfaceCard(
      key: const ValueKey<String>('arena_first_load_error'),
      padding: const EdgeInsets.all(20),
      edgeAccentColor: tokens.combatCrimson,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.cloud_off_rounded,
                color: tokens.combatCrimson,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Unable to load Arena profile',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Check your connection and retry to sync your official ratings, registrations, and bouts.',
            style: TextStyle(
              fontSize: 12.5,
              color: tokens.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          CrystalActionButton(
            label: 'RETRY ARENA SYNC',
            icon: Icons.refresh_rounded,
            accentColor: tokens.primaryAccent,
            expand: true,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Top Brand Header
  // ---------------------------------------------------------------------------
  Widget _buildBrandHeader(
    BuildContext context,
    Map<String, dynamic> profile,
    String displayName, {
    bool hasUnreadMessages = false,
    bool hasUnreadNotifications = false,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    // 36x36 Crest Emblem framed in 1px metallic gold border
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        color: tokens.cardSurface.withValues(alpha: 0.72),
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.50),
                          width: 1.0,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset(
                          ArmSphereAssets.teamCrestDefault,
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'ARMSPHERE',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.4,
                                color: tokens.textPrimary,
                                height: 1.0,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildGlassIconChip(
                    key: const ValueKey('arena_header_inbox_button'),
                    icon: Icons.mail_outline_rounded,
                    hasBadge: hasUnreadMessages,
                    tooltip: 'Inbox',
                    onTap: () {
                      HapticFeedback.selectionClick();
                      context.push('/messages');
                    },
                  ),
                  const SizedBox(width: 6),
                  _buildGlassIconChip(
                    key: const ValueKey('arena_header_notifications_button'),
                    icon: Icons.notifications_none_rounded,
                    hasBadge: hasUnreadNotifications,
                    tooltip: 'Notifications',
                    onTap: () {
                      HapticFeedback.selectionClick();
                      context.push('/notifications');
                    },
                  ),
                  const SizedBox(width: 6),
                  _buildGlassIconChip(
                    key: const ValueKey('arena_header_search_button'),
                    icon: Icons.search_rounded,
                    hasBadge: false,
                    tooltip: 'Search Athletes',
                    onTap: () {
                      HapticFeedback.selectionClick();
                      context.push('/search');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGlassIconChip({
    Key? key,
    required IconData icon,
    required bool hasBadge,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Semantics(
      button: true,
      label: tooltip,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Center(
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tokens.cardSurface.withValues(alpha: 0.72),
                border: Border.all(color: tokens.cardBorder, width: 1.0),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(icon, size: 18, color: tokens.textPrimary),
                  if (hasBadge)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tokens.combatCrimson,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 1. Canonical Athlete Hero Identity Card (profile.athlete.dashboard_hero)
  // ---------------------------------------------------------------------------
  Widget _buildAthleteCinematicBanner({
    required BuildContext context,
    required ArenaAthleteSummary summary,
    int? currentElo,
    bool isRightArm = true,
    VoidCallback? onToggleArm,
    AthleteHeroImageConfig? heroConfig,
    String? cardBannerImage,
    VerificationStatusSummary? verificationStatus,
    Map<String, dynamic>? profileMap,
    VoidCallback? onVerificationTap,
    VoidCallback? onTeamTap,
    VoidCallback? onQrTap,
    VoidCallback? onScanMatchTap,
    HiveStorage? qrHintHiveStorage,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final bool isPodium = summary.isPodium;

    final effectiveConfig = heroConfig ??
        const VisualPreferencesState().resolveAthleteHeroConfig(
          profileAvatarUrl: summary.avatarUrl,
          cardBannerOverride: cardBannerImage ??
              ArmSphereAssets.semanticProfileAthleteDashboardHero,
        );

    final bannerSource = effectiveConfig.backgroundSource;
    final subjectSource = effectiveConfig.subjectSource;
    final bool hasPortraitSubject =
        effectiveConfig.mode ==
            AthleteHeroPresentationMode.portraitSubjectWithStage &&
        subjectSource != null &&
        subjectSource.isNotEmpty;

    return Container(
      key: const ValueKey('profile.athlete.dashboard_hero'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        gradient: tokens.cardGlassGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isPodium
              ? tokens.primaryAccent.withValues(alpha: 0.60)
              : tokens.cardBorder,
          width: 1.0,
        ),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          // ===================================================================
          // LAYER 1 & 2: Full-Card Artwork / Mythic Silhouette + Adaptive Scrims
          // ===================================================================
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(19),
              child: IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1A. Continuous Background Artwork (Classic Arena stage or Forged Obsidian base)
                    if (tokens.isClassicArena)
                      bannerSource.startsWith('assets/')
                          ? ArmSphereImage(
                              assetPath: bannerSource,
                              fit: effectiveConfig.backgroundFit,
                              alignment: effectiveConfig.backgroundAlignment,
                              fallbackAsset:
                                  ArmSphereAssets.heroAthleteDashboard,
                              semanticLabel: hasPortraitSubject
                                  ? null
                                  : 'Athlete Hero Artwork: ${summary.displayName}',
                              excludeFromSemantics: hasPortraitSubject,
                            )
                          : ArmSphereImage(
                              imageUrl: bannerSource,
                              fallbackAsset:
                                  ArmSphereAssets.heroAthleteDashboard,
                              fit: effectiveConfig.backgroundFit,
                              alignment: effectiveConfig.backgroundAlignment,
                              semanticLabel: hasPortraitSubject
                                  ? null
                                  : 'Athlete Hero Artwork: ${summary.displayName}',
                              excludeFromSemantics: hasPortraitSubject,
                            )
                    else
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              tokens.warmEmberAccent.withValues(alpha: 0.72),
                              tokens.cardSurface,
                              tokens.canvas,
                            ],
                            stops: const [0.0, 0.48, 1.0],
                          ),
                        ),
                      ),

                    // 1B. Athlete Portrait Subject Stage:
                    // - Real uploaded/profile photo when available
                    // - Forged Mythic `avatar_forged_silhouette_default.webp` (with native initials
                    //   gradient fallback) whenever no real photo exists
                    if (hasPortraitSubject)
                      Align(
                        alignment: Alignment.topLeft,
                        child: FractionallySizedBox(
                          widthFactor: 0.46,
                          heightFactor: 0.86,
                          child: ShaderMask(
                            shaderCallback: (Rect bounds) {
                              return const LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [
                                  Colors.white,
                                  Colors.white,
                                  Color(0x66FFFFFF),
                                  Colors.transparent,
                                ],
                                stops: [0.0, 0.56, 0.82, 1.0],
                              ).createShader(bounds);
                            },
                            blendMode: BlendMode.dstIn,
                            child: ShaderMask(
                              shaderCallback: (Rect bounds) {
                                return const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white,
                                    Colors.white,
                                    Colors.transparent,
                                  ],
                                  stops: [0.0, 0.74, 1.0],
                                ).createShader(bounds);
                              },
                              blendMode: BlendMode.dstIn,
                              child: subjectSource.startsWith('assets/')
                                  ? ArmSphereImage(
                                      key: const ValueKey(
                                          'arena_hero_real_avatar'),
                                      assetPath: subjectSource,
                                      fit: effectiveConfig.subjectFit,
                                      alignment:
                                          effectiveConfig.subjectAlignment,
                                      fallbackAsset:
                                          ArmSphereAssets.defaultAvatar,
                                      semanticLabel:
                                          'Athlete Avatar: ${summary.displayName}',
                                    )
                                  : ArmSphereImage(
                                      key: const ValueKey(
                                          'arena_hero_real_avatar'),
                                      imageUrl: subjectSource,
                                      fit: effectiveConfig.subjectFit,
                                      alignment:
                                          effectiveConfig.subjectAlignment,
                                      fallbackAsset:
                                          ArmSphereAssets.defaultAvatar,
                                      semanticLabel:
                                          'Athlete Avatar: ${summary.displayName}',
                                    ),
                            ),
                          ),
                        ),
                      )
                    else if (!hasPortraitSubject && tokens.isForgedMythic)
                      Align(
                        alignment: Alignment.topLeft,
                        child: FractionallySizedBox(
                          widthFactor: 0.46,
                          heightFactor: 0.86,
                          child: ShaderMask(
                            shaderCallback: (Rect bounds) {
                              return const LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [
                                  Colors.white,
                                  Colors.white,
                                  Color(0x70FFFFFF),
                                  Colors.transparent,
                                ],
                                stops: [0.0, 0.58, 0.82, 1.0],
                              ).createShader(bounds);
                            },
                            blendMode: BlendMode.dstIn,
                            child: ShaderMask(
                              shaderCallback: (Rect bounds) {
                                return const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white,
                                    Colors.white,
                                    Colors.transparent,
                                  ],
                                  stops: [0.0, 0.76, 1.0],
                                ).createShader(bounds);
                              },
                              blendMode: BlendMode.dstIn,
                              child: MythicAssetImage(
                                key: const ValueKey(
                                    'arena_hero_default_avatar'),
                                visualSlot:
                                    ArmSphereVisualSlot.defaultFighterAvatar,
                                fit: BoxFit.cover,
                                alignment: Alignment.topCenter,
                                enableEmberAccent: true,
                                excludeFromSemantics: false,
                                semanticLabel:
                                    'Athlete Silhouette: ${summary.displayName}',
                                fallbackChild: _HeroInitialsFallback(
                                  initials: summary.initials,
                                  tokens: tokens,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                    // 2A. Left-to-Right Directional Readability Scrim
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Color(0x00000000),
                            Color(0x18000000),
                            Color(0x90000000),
                            Color(0xB2000000),
                          ],
                          stops: [0.0, 0.40, 0.56, 1.0],
                        ),
                      ),
                    ),

                    // 2B. Bottom-Third Vignette Scrim protecting the performance ribbon
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x00000000),
                            Color(0x00000000),
                            Color(0xAD000000),
                          ],
                          stops: [0.0, 0.62, 1.0],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Specular top hairline rim highlight
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    tokens.cardTopHighlight.withValues(alpha: 0.0),
                    tokens.cardTopHighlight,
                    tokens.cardTopHighlight.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
            ),
          ),

          // Background Rank Watermark (only if athlete has verified ranking)
          if (summary.hasRank)
            Positioned(
              right: -4,
              bottom: -20,
              child: IgnorePointer(
                child: Text(
                  summary.rankLabel,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 115,
                    fontWeight: FontWeight.w900,
                    color: isPodium
                        ? AppTheme.goldPrimary.withValues(alpha: 0.04)
                        : Colors.white.withValues(alpha: 0.035),
                    height: 1.0,
                    letterSpacing: -4.0,
                  ),
                ),
              ),
            ),

          // ===================================================================
          // LAYER 3: Foreground Credentials, Split Athlete Stage & Bio Ribbon
          // ===================================================================
          Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cardInnerWidth = constraints.maxWidth;
                final textScale =
                    MediaQuery.textScalerOf(context).scale(14.0) / 14.0;
                final isCompactStacked =
                    cardInnerWidth < 290.0 || textScale >= 1.65;
                final leftVisualStageWidth = (cardInnerWidth *
                        (textScale > 1.25 ? 0.34 : 0.42))
                    .clamp(92.0, 200.0);

                final dossierColumn = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Reserve top-right clearance so athlete name never collides with QR button
                    if (onQrTap != null && !isCompactStacked)
                      const SizedBox(height: 24),

                    // 1. Static Full Athlete Name (Zero Marquee)
                    StaticSafeNameText(
                      summary.displayName,
                      maxLines: 2,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 21.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                        color: tokens.textPrimary,
                        height: 1.10,
                        shadows: const [
                          Shadow(
                            color: Color(0xCC000000),
                            blurRadius: 12,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),

                    // 2. Club / Team, Truthful Captain Tag & Country Identity
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (summary.country != null &&
                            summary.country!.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5.5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: tokens.canvas.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: tokens.cardBorder, width: 1.0),
                            ),
                            child: Text(
                              summary.country!,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10,
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        GestureDetector(
                          key: const ValueKey('arena_hero_team_chip'),
                          onTap: onTeamTap,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 4.0),
                                    child: Icon(
                                      summary.hasTeamAffiliation
                                          ? Icons.groups_rounded
                                          : Icons.shield_outlined,
                                      size: 12,
                                      color: summary.hasTeamAffiliation
                                          ? tokens.combatSteelBlue
                                          : tokens.textMuted,
                                    ),
                                  ),
                                ),
                                TextSpan(
                                  text: summary.clubDisplayLabel,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontBody,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                    color: summary.hasTeamAffiliation
                                        ? tokens.combatSteelBlue
                                        : tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (summary.isTeamCaptain)
                          Container(
                            key: const ValueKey('arena_hero_captain_badge'),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5.5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: tokens.primaryAccent
                                    .withValues(alpha: 0.65),
                                width: 1.0,
                              ),
                            ),
                            child: Text(
                              'CAPTAIN',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                                color: tokens.primaryAccentLight,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // 3. Synchronized Active-Arm ELO Callout (Tappable -> toggles Right/Left)
                    _buildHeroEloCallout(
                      context: context,
                      currentElo: currentElo,
                      overallElo: summary.activeOverallArmElo(isRightArm),
                      eloDelta: summary.eloDelta,
                      recordLabel: summary.recordLabel,
                      isRightArm: isRightArm,
                      isPodium: isPodium,
                      onTap: onToggleArm,
                    ),
                  ],
                );

                final String weightDisplay = summary.weightKgLabel ?? '--';

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Integrated Athlete Identity Composition (Tap -> Passport)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        MainShellScope.goToMainTabByPath(
                            context, '/athlete/profile');
                      },
                      child: isCompactStacked
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (onQrTap != null) const SizedBox(height: 28),
                                dossierColumn,
                              ],
                            )
                          : ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 138),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: leftVisualStageWidth,
                                    height: 138,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(child: dossierColumn),
                                ],
                              ),
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Bottom 4-Stat Canonical Performance Ribbon
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.only(top: 13),
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: tokens.cardBorder,
                            width: 1.0,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildBioStat(
                              'WORLD RANK',
                              summary.rankLabel,
                              delta: summary.rankDelta,
                              hasRank: summary.hasRank,
                              isPodium: isPodium,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildBioStat(
                              'WEIGHT',
                              weightDisplay,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildBioStat(
                              'WIN RATE',
                              summary.winRateLabel ?? '--',
                              subtitle: summary.recordLabel,
                              isEmerald: summary.winRateLabel != null,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildBioStat(
                              'DISCIPLINE',
                              summary.dominantArmLabel ?? '--',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          // Keyboard-style hold-and-slide dual QR button anchored in the top-right corner
          if (onQrTap != null)
            Positioned(
              top: 12,
              right: 12,
              child: HoldAndSlideQrButton(
                onMyQr: onQrTap,
                onScanMatch: onScanMatchTap ?? onQrTap,
                hiveStorage: qrHintHiveStorage,
              ),
            ),
        ],
      ),
    );
  }

  /// Synchronized Active-Arm ELO Callout inside the Hero card.
  /// Animates in lockstep with the Competitive Standing ELO card (240ms,
  /// instant when `ReducedMotion.isReduced` is true).
  Widget _buildHeroEloCallout({
    required BuildContext context,
    required int? currentElo,
    int? overallElo,
    required int? eloDelta,
    required String? recordLabel,
    required bool isRightArm,
    required bool isPodium,
    VoidCallback? onTap,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final armTag = isRightArm ? 'R-ARM RATING' : 'L-ARM RATING';
    final eloText = currentElo != null ? 'ELO $currentElo' : 'ELO UNRATED';
    final hasDelta = eloDelta != null && eloDelta != 0;
    final isPositive = (eloDelta ?? 0) > 0;
    final Duration switchDuration =
        ReducedMotion.duration(context, const Duration(milliseconds: 240));

    return GestureDetector(
      key: const ValueKey('arena_hero_elo_callout'),
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
        decoration: BoxDecoration(
          color: tokens.canvas.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: tokens.primaryAccent.withValues(alpha: 0.52),
            width: 1.0,
          ),
        ),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.bolt_rounded,
                    size: 14,
                    color: isPodium
                        ? tokens.primaryAccentLight
                        : tokens.primaryAccent,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            armTag,
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 8.0,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: tokens.textMuted,
                            ),
                          ),
                        ),
                        const SizedBox(height: 1),
                        if (currentElo != null)
                          TweenAnimationBuilder<double>(
                            tween: Tween<double>(end: currentElo.toDouble()),
                            duration: switchDuration,
                            curve: Curves.easeOutCubic,
                            builder: (context, val, _) => FittedBox(
                              key: ValueKey<String>(
                                'hero_elo_${isRightArm ? 'R' : 'L'}_$currentElo',
                              ),
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: TabularMetricText(
                                'ELO ${val.round()}',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.2,
                                  color: isPodium
                                      ? tokens.primaryAccentLight
                                      : tokens.textPrimary,
                                ),
                              ),
                            ),
                          )
                        else
                          FittedBox(
                            key: ValueKey<String>(
                              'hero_elo_${isRightArm ? 'R' : 'L'}_unrated',
                            ),
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: TabularMetricText(
                              eloText,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.2,
                                color: isPodium
                                    ? tokens.primaryAccentLight
                                    : tokens.textPrimary,
                              ),
                            ),
                          ),
                        if (overallElo != null &&
                            currentElo != null &&
                            overallElo != currentElo) ...[
                          const SizedBox(height: 1),
                          Text(
                            'Overall: $overallElo',
                            key: ValueKey<String>(
                              'hero_overall_elo_${isRightArm ? 'R' : 'L'}',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.0,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: hasDelta
                        ? (isPositive
                            ? tokens.emerald.withValues(alpha: 0.45)
                            : tokens.combatCrimson.withValues(alpha: 0.55))
                        : tokens.primaryAccent.withValues(alpha: 0.52),
                    width: 1.0,
                  ),
                ),
                child: hasDelta
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isPositive
                                ? Icons.arrow_drop_up_rounded
                                : Icons.arrow_drop_down_rounded,
                            size: 13,
                            color: isPositive
                                ? tokens.emerald
                                : tokens.combatCrimson,
                          ),
                          TabularMetricText(
                            '${isPositive ? '+' : ''}$eloDelta',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: isPositive
                                  ? tokens.emerald
                                  : tokens.combatCrimson,
                            ),
                          ),
                        ],
                      )
                    : Text(
                        currentElo != null ? 'ACTIVE' : 'PENDING',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: tokens.primaryAccent,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBioStat(
    String label,
    String value, {
    String? delta,
    String? subtitle,
    bool isEmerald = false,
    bool hasRank = false,
    bool isPodium = false,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final isRankStat = label == 'WORLD RANK';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 8.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: tokens.textMuted,
          ),
        ),
        const SizedBox(height: 3.5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TabularMetricText(
                value,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: isEmerald
                      ? tokens.emerald
                      : (isRankStat && hasRank
                          ? (isPodium
                              ? AppTheme.goldLight
                              : tokens.textPrimary)
                          : tokens.textPrimary),
                ),
              ),
              if (delta != null) ...[
                const SizedBox(width: 3.5),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 3.5, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(
                      color: tokens.emerald.withValues(alpha: 0.45),
                      width: 1.0,
                    ),
                  ),
                  child: Text(
                    delta,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      color: tokens.emerald,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (subtitle != null && subtitle.isNotEmpty) ...[
          const SizedBox(height: 1.5),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontMono,
              fontSize: 8.5,
              fontWeight: FontWeight.w600,
              color: tokens.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 2. Dual-Arm ELO & 9-Lift Training / PR Preview Rail
  // ---------------------------------------------------------------------------
  Widget _buildCombatTelemetryDual({
    required BuildContext context,
    required ArenaAthleteSummary summary,
    required int? currentElo,
    required int? otherArmElo,
    required String otherArmLabel,
    required AsyncValue<List<Map<String, dynamic>>> trainingLogsAsync,
    required AsyncValue<List<Map<String, dynamic>>> prsAsync,
    required ArenaTrainingPreviewSummary trainingPreview,
    required String? myProfileId,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final int? eloDelta = summary.eloDelta;
    final bool isTrainingLoadingEmpty =
        (trainingLogsAsync.isLoading || prsAsync.isLoading) &&
            !trainingPreview.hasData;

    void onTrainingTap() {
      HapticFeedback.selectionClick();
      if (myProfileId != null) {
        context.push('/athlete/$myProfileId/training-log');
      } else {
        MainShellScope.goToMainTabByPath(context, '/athlete/profile');
      }
    }

    final String trainingSemanticsLabel = !trainingPreview.hasData
        ? '9 Core Lifts. No sessions logged yet. Tap to open training log.'
        : trainingPreview.peakPr != null
            ? 'Peak 9-lift personal record ${trainingPreview.peakPr!.formattedWeight} on ${trainingPreview.peakPr!.exerciseLabel}. ${trainingPreview.loggedSessionCount} sessions logged. Tap to view training log.'
            : '${trainingPreview.loggedSessionCount} training sessions logged. ${trainingPreview.lastLoggedLabel}. Tap to view training log.';

    final stackTraining =
        MediaQuery.textScalerOf(context).scale(12) / 12 >= 1.3;

    // IntrinsicHeight + stretch keeps both cards visually balanced.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Synchronized Dual-Arm ELO Standing Card
          Expanded(
            flex: 6,
            child: Container(
              key: const ValueKey<String>('arena_standing_elo_card'),
              decoration: BoxDecoration(
                color: tokens.cardSurface,
                gradient: tokens.cardGlassGradient,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: tokens.cardBorder,
                  width: 1.0,
                ),
              ),
              child: CrystalSlashWrapper.crossedCard(
                borderRadius: BorderRadius.circular(18),
                watermark: ForgedWatermarkType.pinPadAndPeg,
                paintOpticalLens: false,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DYNAMIC ELO',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: tokens.textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      // Arm selector inside recessed obsidian well
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration:
                            AppTheme.recessedObsidianWellDecoration(radius: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: _buildArmPill(
                                key: const ValueKey<String>(
                                    'arena_arm_pill_right'),
                                label: 'RIGHT',
                                semanticsLabel: 'Right arm',
                                isActive: _isRightArm,
                                tokens: tokens,
                                onTap: () => _setActiveArm(true),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: _buildArmPill(
                                key: const ValueKey<String>(
                                    'arena_arm_pill_left'),
                                label: 'LEFT',
                                semanticsLabel: 'Left arm',
                                isActive: !_isRightArm,
                                tokens: tokens,
                                onTap: () => _setActiveArm(false),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.end,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            PronationAxisRoll(
                              isRightArm: _isRightArm,
                              child: currentElo != null
                                  ? TabularRollText(
                                      '$currentElo',
                                      direction: _isRightArm ? 1 : -1,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 29,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -0.6,
                                        color: tokens.textPrimary,
                                        height: 1.0,
                                      ),
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'UNRATED',
                                          key: const ValueKey(
                                              'arena_elo_unrated_badge'),
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.9,
                                            color: tokens.primaryAccentLight,
                                            height: 1.05,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          'Win a sanctioned bout to rank',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w600,
                                            color: tokens.textMuted,
                                            height: 1.15,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                            if (eloDelta != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 3),
                                decoration: ShapeDecoration(
                                  color: Colors.transparent,
                                  shape: BeveledRectangleBorder(
                                    side: BorderSide(
                                      color: eloDelta >= 0
                                          ? tokens.emerald
                                              .withValues(alpha: 0.45)
                                          : tokens.combatCrimson
                                              .withValues(alpha: 0.55),
                                      width: 1.0,
                                    ),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      eloDelta >= 0
                                          ? Icons.arrow_drop_up_rounded
                                          : Icons.arrow_drop_down_rounded,
                                      size: 14,
                                      color: eloDelta >= 0
                                          ? tokens.emerald
                                          : tokens.combatCrimson,
                                    ),
                                    TabularMetricText(
                                      '${eloDelta >= 0 ? '+' : ''}$eloDelta',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                        color: eloDelta >= 0
                                            ? tokens.emerald
                                            : tokens.combatCrimson,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 3),
                                decoration: ShapeDecoration(
                                  color: Colors.transparent,
                                  shape: BeveledRectangleBorder(
                                    side: BorderSide(
                                      color: tokens.borderSubtle,
                                      width: 1.0,
                                    ),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                child: Text(
                                  currentElo != null ? 'OFFICIAL' : 'PROVISIONAL',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (otherArmElo != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.only(top: 8),
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(
                                color:
                                    tokens.borderSubtle.withValues(alpha: 0.6),
                                width: 1.0,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  otherArmLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              TabularMetricText(
                                '$otherArmElo',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),

          // 9-Lift Training & PR Preview Card
          Expanded(
            flex: 4,
            child: Semantics(
              container: true,
              button: true,
              label: trainingSemanticsLabel,
              onTap: onTrainingTap,
              excludeSemantics: true,
              child: GestureDetector(
                key: const ValueKey<String>('arena_training_pr_card'),
                onTap: onTrainingTap,
                child: Container(
                  decoration: BoxDecoration(
                    color: tokens.cardSurface,
                    gradient: tokens.cardGlassGradient,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: tokens.cardBorder,
                      width: 1.0,
                    ),
                  ),
                  child: CrystalSlashWrapper.crossedCard(
                    borderRadius: BorderRadius.circular(18),
                    watermark: ForgedWatermarkType.pulleyAndStrap,
                    paintOpticalLens: false,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  'TRAINING & PRS',
                                  textScaler: MediaQuery.textScalerOf(context)
                                      .clamp(maxScaleFactor: 1.4),
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Icon(
                                  Icons.fitness_center_outlined,
                                  size: 12,
                                  color: tokens.textMuted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: isTrainingLoadingEmpty
                                  ? MythicShimmerScope(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: const [
                                          MythicShimmerPlaceholder.line(
                                              width: 72,
                                              height: 18,
                                              borderRadius: 6),
                                          SizedBox(height: 8),
                                          MythicShimmerPlaceholder.line(
                                              width: 96,
                                              height: 12,
                                              borderRadius: 4),
                                        ],
                                      ),
                                    )
                                  : !trainingPreview.hasData
                                      ? _buildNeutralRecoveryView(
                                          tokens,
                                          compact: stackTraining ||
                                              MediaQuery.sizeOf(context).width <
                                                  390 ||
                                              MediaQuery.textScalerOf(context)
                                                      .scale(12) /
                                                  12 >=
                                                  1.2,
                                        )
                                      : _buildPopulatedTrainingPreview(
                                          tokens: tokens,
                                          preview: trainingPreview,
                                          stackLayout: stackTraining,
                                        ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPopulatedTrainingPreview({
    required ArmSphereThemeTokens tokens,
    required ArenaTrainingPreviewSummary preview,
    required bool stackLayout,
  }) {
    final peak = preview.peakPr;
    final hasPeak = peak != null;
    final primaryMetric = hasPeak
        ? peak.formattedWeight
        : '${preview.loggedSessionCount} Logged';
    final secondaryText = hasPeak
        ? peak.exerciseLabel
        : preview.lastLoggedLabel;
    final tertiaryText = hasPeak && preview.loggedSessionCount > 0
        ? '${preview.loggedSessionCount} logged • ${preview.lastLoggedLabel}'
        : (hasPeak ? '9-lift peak PR' : '9-lift log');

    return Flex(
      direction: stackLayout ? Axis.vertical : Axis.horizontal,
      crossAxisAlignment:
          stackLayout ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: (hasPeak ? tokens.primaryAccent : tokens.emerald)
                .withValues(alpha: 0.12),
            border: Border.all(
              color: (hasPeak ? tokens.primaryAccent : tokens.emerald)
                  .withValues(alpha: 0.45),
              width: 1.0,
            ),
          ),
          child: Center(
            child: Icon(
              hasPeak
                  ? Icons.workspace_premium_outlined
                  : Icons.fitness_center_rounded,
              size: 17,
              color: hasPeak ? tokens.primaryAccent : tokens.emerald,
            ),
          ),
        ),
        const SizedBox(width: 8, height: 8),
        Flexible(
          fit: FlexFit.loose,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TabularMetricText(
                primaryMetric,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: hasPeak ? 14 : 11.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 2),
              StaticSafeNameText(
                secondaryText,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: hasPeak ? tokens.primaryAccentLight : tokens.textSecondary,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                tertiaryText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 8.5,
                  color: tokens.textMuted,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNeutralRecoveryView(
    ArmSphereThemeTokens tokens, {
    bool compact = false,
  }) {
    final double badgeSize = compact ? 28.0 : 34.0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: badgeSize,
          height: badgeSize,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(compact ? 8 : 10),
            color: tokens.primaryAccent.withValues(alpha: 0.10),
            border: Border.all(
              color: tokens.primaryAccent.withValues(alpha: 0.45),
              width: 1.0,
            ),
          ),
          child: Center(
            child: Icon(
              Icons.add_rounded,
              size: compact ? 15 : 18,
              color: tokens.primaryAccent,
            ),
          ),
        ),
        SizedBox(width: compact ? 6 : 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '9 Core Lifts',
                maxLines: 2,
                softWrap: true,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: compact ? 11.0 : 11.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                  height: 1.12,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Track lift PRs',
                style: TextStyle(
                  fontSize: 9.5,
                  color: tokens.textSecondary,
                  height: 1.15,
                ),
                maxLines: 2,
                softWrap: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildArmPill({
    Key? key,
    required String label,
    required String semanticsLabel,
    required bool isActive,
    required ArmSphereThemeTokens tokens,
    required VoidCallback onTap,
  }) {
    final pillDuration =
        ReducedMotion.duration(context, const Duration(milliseconds: 160));
    return Semantics(
      button: true,
      selected: isActive,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: pillDuration,
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 34),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: ShapeDecoration(
            color: isActive
                ? tokens.combatCrimson.withValues(alpha: 0.16)
                : Colors.transparent,
            shape: BeveledRectangleBorder(
              side: BorderSide(
                color: isActive
                    ? tokens.combatCrimson.withValues(alpha: 0.78)
                    : tokens.borderSubtle,
                width: isActive ? 1.2 : 1.0,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: isActive ? tokens.textPrimary : tokens.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Activity Deck (Recent Bouts -> Bout Dossier & Top Standings -> Athlete Dossier)
  // ---------------------------------------------------------------------------
  Widget _buildIntelligenceDeck({
    required BuildContext context,
    required AsyncValue<List<Map<String, dynamic>>> matchesAsync,
    required AsyncValue<List<Map<String, dynamic>>> rankingsAsync,
    required String? myProfileId,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      key: const ValueKey('arena_activity_deck'),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        gradient: tokens.cardGlassGradient,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.cardBorder, width: 1.0),
      ),
      child: CrystalSlashWrapper.crossedCard(
        borderRadius: BorderRadius.circular(18),
        watermark: ForgedWatermarkType.refereeStrap,
        paintOpticalLens: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: -16,
                left: -3,
                right: -3,
                height: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        tokens.cardTopHighlight.withValues(alpha: 0.0),
                        tokens.cardTopHighlight,
                        tokens.cardTopHighlight.withValues(alpha: 0.0),
                      ],
                      stops: const [0.0, 0.5, 1.0],
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 2 truthful tabs only: Recent Bouts & Global Top 3 (Top Standings)
                  IntelligenceDeckTabBar(
                    labels: const ['Recent Bouts', 'Global Top 3'],
                    selectedIndex: _intelDeckTab.clamp(0, 1),
                    onSelected: (index) {
                      HapticFeedback.selectionClick();
                      setState(() => _intelDeckTab = index);
                    },
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                  const SizedBox(height: 8),

                  if (_intelDeckTab == 0) ...[
                    matchesAsync.when(
                      loading: () => const MythicShimmerScope(
                        child: Column(
                          children: [
                            MythicShimmerPlaceholder.line(
                              width: double.infinity,
                              height: 44,
                            ),
                            SizedBox(height: 8),
                            MythicShimmerPlaceholder.line(
                              width: double.infinity,
                              height: 44,
                            ),
                          ],
                        ),
                      ),
                      error: (err, _) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Could not load recent bouts.',
                          style: TextStyle(
                            color: tokens.textMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      data: (matches) {
                        if (matches.isEmpty) {
                          return Container(
                            width: double.infinity,
                            decoration: AppTheme.recessedObsidianWellDecoration(
                                radius: 14),
                            child: CrystalSlashWrapper.sequentialRow(
                              rowIndex: 0,
                              borderRadius: BorderRadius.circular(14),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 18, horizontal: 14),
                                child: Column(
                                  children: [
                                    Icon(Icons.sports_kabaddi_outlined,
                                        color: tokens.textMuted, size: 24),
                                    const SizedBox(height: 6),
                                    Text(
                                      'No verified bouts yet',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.bold,
                                        color: tokens.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }
                        final recent = matches.take(3).toList();
                        return Column(
                          children: [
                            for (int i = 0; i < recent.length; i++) ...[
                              if (i > 0)
                                Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: tokens.cardBorder),
                              _buildDynamicIntelRow(recent[i], myProfileId),
                            ],
                          ],
                        );
                      },
                    ),
                  ] else ...[
                    rankingsAsync.when(
                      loading: () => const MythicShimmerScope(
                        child: Column(
                          children: [
                            MythicShimmerPlaceholder.line(
                              width: double.infinity,
                              height: 44,
                            ),
                            SizedBox(height: 8),
                            MythicShimmerPlaceholder.line(
                              width: double.infinity,
                              height: 44,
                            ),
                          ],
                        ),
                      ),
                      error: (err, _) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Could not load top standings.',
                          style: TextStyle(
                            color: tokens.textMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      data: (rankings) {
                        final hasArmSpecificElo = rankings.any((r) =>
                            r.containsKey('rightArmElo') ||
                            r.containsKey('leftArmElo'));

                        final List<Map<String, dynamic>> armRankings;
                        if (hasArmSpecificElo) {
                          int resolveArmElo(Map<String, dynamic> r) {
                            final raw = _isRightArm
                                ? (r['rightArmElo'] ??
                                    r['eloRating'] ??
                                    r['points'])
                                : (r['leftArmElo'] ??
                                    r['eloRating'] ??
                                    r['points']);
                            if (raw is num) return raw.toInt();
                            return int.tryParse(raw?.toString() ?? '') ?? 0;
                          }

                          armRankings = rankings.map((r) {
                            final copy = Map<String, dynamic>.from(r);
                            final resolved = _isRightArm
                                ? (r['rightArmElo'] ??
                                    r['eloRating'] ??
                                    r['points'])
                                : (r['leftArmElo'] ??
                                    r['eloRating'] ??
                                    r['points']);
                            if (resolved != null) {
                              copy['eloRating'] = resolved;
                            }
                            return copy;
                          }).toList()
                            ..sort((a, b) =>
                                resolveArmElo(b).compareTo(resolveArmElo(a)));
                        } else {
                          armRankings = rankings;
                        }

                        final top3 = armRankings.take(3).toList();
                        if (top3.isEmpty) {
                          return Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                vertical: 18, horizontal: 14),
                            decoration: AppTheme.recessedObsidianWellDecoration(
                                radius: 14),
                            child: Column(
                              children: [
                                Icon(Icons.leaderboard_outlined,
                                    color: tokens.textMuted, size: 24),
                                const SizedBox(height: 6),
                                Text(
                                  'Rankings data unavailable',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.bold,
                                    color: tokens.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        return Column(
                          children: [
                            for (int i = 0; i < top3.length; i++) ...[
                              if (i > 0)
                                Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: tokens.cardBorder),
                              _buildRankingRowItem(top3[i], i + 1),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRankingRowItem(Map<String, dynamic> r, int position) {
    final tokens = ArmSphereThemeTokens.of(context);
    final name =
        r['athleteName'] ?? r['displayName'] ?? r['fullName'] ?? 'Competitor';
    final athleteId =
        (r['athleteId'] ?? r['id'] ?? r['userId'])?.toString().trim();
    final clubRaw = (r['clubName'] ?? r['province'])?.toString().trim();
    final club = (clubRaw == null || clubRaw.isEmpty) ? null : clubRaw;
    final eloRaw = (r['eloRating'] ?? r['points'])?.toString().trim();
    final elo = (eloRaw == null || eloRaw.isEmpty) ? null : eloRaw;
    final Color badgeColor = position == 1
        ? tokens.primaryAccent
        : (position == 2 ? const Color(0xFF94A3B8) : const Color(0xFFB45309));
    final stackElo = MediaQuery.textScalerOf(context).scale(12) / 12 >= 1.3;

    void onOpenDossier() {
      if (athleteId == null || athleteId.isEmpty) return;
      HapticFeedback.selectionClick();
      // Standings rows open the global rankings board, not a personal dossier.
      context.push('/rankings');
    }

    Widget eloBlock(CrossAxisAlignment align) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: align,
          children: [
            TabularMetricText(
              elo!,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: tokens.textPrimary,
              ),
            ),
            Text(
              'ELO',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 8,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: tokens.textMuted,
              ),
            ),
          ],
        );

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: Colors.transparent,
              border: Border.all(
                  color: badgeColor.withValues(alpha: 0.55), width: 1.0),
            ),
            child: Center(
              child: TabularMetricText(
                '#$position',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: badgeColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StaticSafeNameText(
                  name.toString(),
                  maxLines: 2,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                  ),
                ),
                if (club != null) ...[
                  const SizedBox(height: 1),
                  Text(
                    club,
                    style: TextStyle(fontSize: 9, color: tokens.textMuted),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (stackElo && elo != null) ...[
                  const SizedBox(height: 3),
                  eloBlock(CrossAxisAlignment.start),
                ],
              ],
            ),
          ),
          if (!stackElo && elo != null) ...[
            const SizedBox(width: 8),
            eloBlock(CrossAxisAlignment.end),
          ],
          if (athleteId != null && athleteId.isNotEmpty) ...[
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: tokens.textMuted,
            ),
          ],
        ],
      ),
    );
    return Semantics(
      container: true,
      button: athleteId != null && athleteId.isNotEmpty,
      onTap: athleteId != null && athleteId.isNotEmpty ? onOpenDossier : null,
      label: [
        'Rank $position',
        name.toString(),
        if (club != null) club,
        if (elo != null) '$elo Elo',
      ].join(', '),
      child: GestureDetector(
        key: ValueKey('arena_standing_row_${athleteId ?? position}'),
        behavior: HitTestBehavior.opaque,
        onTap: athleteId != null && athleteId.isNotEmpty ? onOpenDossier : null,
        child: ExcludeSemantics(child: row),
      ),
    );
  }

  Widget _buildDynamicIntelRow(
      Map<String, dynamic> match, String? myProfileId) {
    final tokens = ArmSphereThemeTokens.of(context);
    final matchId = (match['id'] ?? match['matchId'])?.toString().trim();
    final winnerId = match['winnerId']?.toString();
    final status = match['status']?.toString().toUpperCase() ?? '';
    final isPendingOrActive = status == 'SCHEDULED' ||
        status == 'CONFIRMED' ||
        status == 'CALLED' ||
        status == 'READY' ||
        status == 'IN_PROGRESS';
    final isDecided =
        !isPendingOrActive && winnerId != null && winnerId.isNotEmpty;
    final isWin = isDecided && myProfileId != null && winnerId == myProfileId;
    final isLoss = isDecided && myProfileId != null && winnerId != myProfileId;
    final symbol = isWin ? 'W' : (isLoss ? 'L' : '–');
    final accentColor = isWin
        ? tokens.emerald
        : (isLoss ? tokens.combatCrimson : tokens.textMuted);

    final aId = (match['athleteAId'] ?? match['challengerId'])?.toString();
    final bId = (match['athleteBId'] ?? match['opponentId'])?.toString();
    final aName = (match['athleteAName'] ?? match['challengerName'])?.toString();
    final bName = (match['athleteBName'] ?? match['opponentName'])?.toString();
    final String opponent;
    if (myProfileId != null &&
        aId == myProfileId &&
        bName != null &&
        bName.isNotEmpty) {
      opponent = bName;
    } else if (myProfileId != null &&
        bId == myProfileId &&
        aName != null &&
        aName.isNotEmpty) {
      opponent = aName;
    } else {
      opponent = (bName ?? aName ?? 'Competitor').toString();
    }

    final rawArm = match['arm']?.toString();
    final armLabel = _normalizeArmDiscipline(rawArm);
    final method =
        match['winMethod']?.toString() ?? match['scoreLine']?.toString();
    final lead = isPendingOrActive ? status.replaceAll('_', ' ') : method;
    final subtitle = [lead, armLabel]
        .whereType<String>()
        .where((part) => part.trim().isNotEmpty)
        .join(' • ');

    final num? rawDelta = match['eloDelta'] as num?;
    final int? eloDelta = rawDelta?.toInt();
    final String? tag =
        eloDelta != null ? '${eloDelta >= 0 ? '+' : ''}$eloDelta ELO' : null;

    final outcome = isWin
        ? 'Win'
        : (isLoss ? 'Loss' : (isPendingOrActive ? 'Upcoming bout' : 'Bout'));

    final isPeer = match['isPeerUnverified'] == true ||
        match['verificationTier']?.toString().toUpperCase() ==
            'PEER_UNVERIFIED' ||
        status == 'CONFIRMED_PEER';

    void onOpenBoutDossier() {
      if (matchId == null || matchId.isEmpty) return;
      HapticFeedback.selectionClick();
      context.push('/matches/$matchId');
    }

    return _buildIntelRowItem(
      rowKey: ValueKey('arena_bout_row_${matchId ?? opponent}'),
      symbol: symbol,
      accentColor: accentColor,
      title: 'vs $opponent',
      subtitle: isPeer
          ? (subtitle.isNotEmpty ? 'Peer • $subtitle' : 'Peer-Confirmed')
          : subtitle,
      isPeer: isPeer,
      tag: tag,
      isTagPositive: (eloDelta ?? 0) >= 0,
      onTap: matchId != null && matchId.isNotEmpty ? onOpenBoutDossier : null,
      semanticsLabel: [
        if (isPeer) 'Peer-confirmed',
        '$outcome versus $opponent',
        if (tag != null) tag,
        if (subtitle.isNotEmpty) subtitle,
      ].join(', '),
    );
  }

  Widget _buildIntelRowItem({
    Key? rowKey,
    required String symbol,
    Color? accentColor,
    required String title,
    required String subtitle,
    bool isPeer = false,
    String? tag,
    bool isTagPositive = true,
    VoidCallback? onTap,
    String? semanticsLabel,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final effectiveAccent = accentColor ?? tokens.textMuted;
    final stackTag = MediaQuery.textScalerOf(context).scale(12) / 12 >= 1.3;
    final Widget? tagText = tag == null
        ? null
        : TabularMetricText(
            tag,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
              color: isTagPositive ? tokens.emerald : tokens.combatCrimson,
            ),
          );

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: ShapeDecoration(
              color: Colors.transparent,
              shape: BeveledRectangleBorder(
                side: BorderSide(
                  color: effectiveAccent.withValues(alpha: 0.48),
                  width: 1.0,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Center(
              child: Text(
                symbol,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: effectiveAccent,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: StaticSafeNameText(
                        title,
                        maxLines: 2,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    if (isPeer) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.combatSteelBlue.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: tokens.combatSteelBlue.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          'PEER',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 9,
                      color: tokens.textMuted,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (stackTag && tagText != null) ...[
                  const SizedBox(height: 3),
                  tagText,
                ],
              ],
            ),
          ),
          if (!stackTag && tagText != null) ...[
            const SizedBox(width: 8),
            tagText,
          ],
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: tokens.textMuted,
            ),
          ],
        ],
      ),
    );
    final Widget interactiveRow = GestureDetector(
      key: rowKey,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: row,
    );
    if (semanticsLabel == null) return interactiveRow;
    return Semantics(
      container: true,
      button: onTap != null,
      onTap: onTap,
      label: semanticsLabel,
      child: GestureDetector(
        key: rowKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ExcludeSemantics(child: row),
      ),
    );
  }

  /// Normalizes raw arm discipline representations to Title Case ('Right Arm' / 'Left Arm').
  /// Returns null if the discipline is null or empty, preventing fabricated disciplines.
  static String? _normalizeArmDiscipline(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower == 'r' || lower == 'right' || lower == 'right arm') {
      return 'Right Arm';
    }
    if (lower == 'l' || lower == 'left' || lower == 'left arm') {
      return 'Left Arm';
    }
    if (lower == 'ambidextrous' || lower == 'ambidextrous arm' || lower == 'both') {
      return 'Ambidextrous';
    }
    if (lower.endsWith('arm')) {
      final prefix = trimmed.substring(0, trimmed.length - 3).trim();
      if (prefix.isEmpty) return 'Arm';
      final capitalizedPrefix =
          prefix[0].toUpperCase() + prefix.substring(1).toLowerCase();
      return '$capitalizedPrefix Arm';
    }
    final capitalized =
        trimmed[0].toUpperCase() + trimmed.substring(1).toLowerCase();
    return '$capitalized Arm';
  }
}

/// Native initials + forged obsidian-gold gradient fallback rendered if
/// `avatar_forged_silhouette_default.webp` is absent or fails to decode.
class _HeroInitialsFallback extends StatelessWidget {
  final String initials;
  final ArmSphereThemeTokens tokens;

  const _HeroInitialsFallback({
    required this.initials,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('arena_hero_initials_fallback'),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0.0, -0.15),
          radius: 0.9,
          colors: [
            tokens.primaryAccent.withValues(alpha: 0.24),
            tokens.warmEmberAccent,
            tokens.canvas,
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
      child: Container(
        width: 64,
        height: 64,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tokens.canvas.withValues(alpha: 0.72),
          border: Border.all(
            color: tokens.primaryAccent.withValues(alpha: 0.65),
            width: 1.4,
          ),
        ),
        child: Text(
          initials,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 22,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.0,
            color: tokens.primaryAccentLight,
          ),
        ),
      ),
    );
  }
}

/// Tab switcher for the athlete intelligence deck.
///
/// The baseline put three content-sized pills (14dp side padding, 14dp gaps)
/// in one `Row`, which needs ~347dp inside the 296dp available at 360dp phone
/// width and grows with text scale. This widget measures the real labels with
/// the active [TextScaler] and picks a layout that cannot overflow:
///
/// * labels fit in equal thirds -> one row of equal-width segments;
/// * otherwise -> a [Wrap] of content-sized pills, so every tab stays visible,
///   at full size, honoring system text scaling (no clipping, scrolling,
///   shrinking or ellipsis). A pill wider than the row wraps its own text.
///
/// Label weight is the same for every state so selecting a tab never changes
/// widths (and therefore never re-flows the wrap).
class IntelligenceDeckTabBar extends StatelessWidget {
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const IntelligenceDeckTabBar({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
  });

  static const double _segmentGap = 6.0;
  static const double _wrapGap = 8.0;
  static const double _segmentPadding = 6.0; // minimum per side, one-row mode
  static const double _pillPadding = 14.0; // per side, wrap mode
  static const double _borderWidth = 1.0;
  static const double _minTouchHeight = 40.0;

  static const TextStyle _labelStyle = TextStyle(
    fontFamily: AppTheme.fontDisplay,
    fontSize: 12,
    fontWeight: FontWeight.w600,
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);

        var widestLabel = 0.0;
        for (final label in labels) {
          final painter = TextPainter(
            text: TextSpan(text: label, style: _labelStyle),
            textDirection: direction,
            textScaler: textScaler,
            maxLines: 1,
          )..layout();
          widestLabel = math.max(widestLabel, painter.width);
          painter.dispose();
        }

        final count = labels.length;
        final segmentWidth =
            (constraints.maxWidth - _segmentGap * (count - 1)) / count;
        final fitsInOneRow = constraints.hasBoundedWidth &&
            widestLabel + 2 * (_segmentPadding + _borderWidth) <= segmentWidth;

        if (fitsInOneRow) {
          return Row(
            children: [
              for (var i = 0; i < count; i++) ...[
                if (i > 0) const SizedBox(width: _segmentGap),
                Expanded(child: _buildTab(i, expand: true)),
              ],
            ],
          );
        }
        return Wrap(
          spacing: _wrapGap,
          runSpacing: _wrapGap,
          children: [
            for (var i = 0; i < count; i++) _buildTab(i, expand: false),
          ],
        );
      },
    );
  }

  Widget _buildTab(int index, {required bool expand}) {
    final label = labels[index];
    final isSelected = index == selectedIndex;
    final text = Text(
      label,
      textAlign: TextAlign.center,
      style: _labelStyle.copyWith(
        color: isSelected ? AppTheme.textPrimary : AppTheme.textSecondary,
      ),
    );

    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      label: label,
      onTap: () => onSelected(index),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelected(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: _minTouchHeight),
          alignment: expand ? Alignment.center : null,
          padding: EdgeInsets.symmetric(
            horizontal: expand ? _segmentPadding : _pillPadding,
            vertical: 6,
          ),
          // Same active treatment as the verified navigation dock, now with the
          // bevelled plate shape used by the badges and the arm selector.
          decoration: ShapeDecoration(
            color: Colors.transparent,
            shape: BeveledRectangleBorder(
              side: BorderSide(
                color: isSelected
                    ? const Color(0x80E23B3B)
                    : const Color(0x2EFFFFFF),
                width: 1.0,
              ),
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          child: expand ? text : Center(widthFactor: 1.0, child: text),
        ),
      ),
    );
  }
}

/// Dual-Role Persona Switcher Component
///
/// Grounded in:
/// - `docs/design/27_UI_UX_IMPLEMENTATION_BACKLOG.md` ([P0-03])
/// - `docs/design/31_ACTION_CHOREOGRAPHY.md` (Surface 9)
/// - `docs/design/39_DESIGN_DEBT_MAP.md` (Domain 5)
class DualRolePersonaSwitcher extends StatelessWidget {
  final bool isOfficial;
  final String role;
  final VoidCallback onSelectOfficial;
  final VoidCallback onSelectAthlete;
  final bool isOfficialActive;

  const DualRolePersonaSwitcher({
    super.key,
    required this.isOfficial,
    required this.role,
    required this.onSelectOfficial,
    required this.onSelectAthlete,
    this.isOfficialActive = false,
  });

  @override
  Widget build(BuildContext context) {
    if (!isOfficial) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
          boxShadow: const [],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0x73D4AF5A), width: 1.0),
              ),
              child: const Icon(Icons.verified_user_outlined,
                  size: 16, color: AppTheme.goldPrimary),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Certified National Competitor',
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  Text(
                    'Sanctioned Armwrestling Athlete Profile',
                    style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () {
                HapticFeedback.selectionClick();
                context.push('/governance');
              },
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Get Certified',
                style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.goldPrimary,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
      ),
      child: Row(
        children: [
          // 1. Athlete Mode Pill
          Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.mediumImpact();
                onSelectAthlete();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeInOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: !isOfficialActive
                        ? const Color(0x73D4AF5A)
                        : const Color(0x2EFFFFFF),
                    width: !isOfficialActive ? 1.2 : 1.0,
                  ),
                  boxShadow: const [],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.fitness_center,
                      size: 15,
                      color: !isOfficialActive
                          ? AppTheme.goldPrimary
                          : AppTheme.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Athlete Mode',
                      style: TextStyle(
                        fontFamily: 'Space Grotesk',
                        fontSize: 12,
                        fontWeight: !isOfficialActive
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: !isOfficialActive
                            ? AppTheme.goldPrimary
                            : AppTheme.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),

          // 2. Official / Referee Mode Pill
          Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.mediumImpact();
                onSelectOfficial();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeInOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isOfficialActive
                        ? const Color(0x80E23B3B)
                        : const Color(0x2EFFFFFF),
                    width: isOfficialActive ? 1.2 : 1.0,
                  ),
                  boxShadow: const [],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.gavel_rounded,
                      size: 15,
                      color:
                          isOfficialActive ? AppTheme.info : AppTheme.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Official Mode',
                      style: TextStyle(
                        fontFamily: 'Space Grotesk',
                        fontSize: 12,
                        fontWeight: isOfficialActive
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: isOfficialActive
                            ? AppTheme.info
                            : AppTheme.textMuted,
                      ),
                    ),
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

/// Athlete Profile Tab Screen (Canary 3 Specification)
///
/// Grounded in:
/// - `docs/design/69_CANARY_IMPLEMENTATION_SPEC.md#canary-3`
/// - `docs/design/66_ARMSPHERE_SIGNATURE_INTERACTIONS.md` (SIG-3 & SIG-4)
/// - `docs/design/68_PREMIUM_EXPERIENCE_CONVERGENCE.md` (Unbundled Surface Architecture)
/// - `docs/design/71_ARMSPHERE_DREAM_GOAL_AND_ANTI_DRIFT_CONSTITUTION.md`
class AthleteProfileScreen extends ConsumerWidget {
  const AthleteProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    final authProfile = authState.userProfile ?? {};
    final profileAsync = ref.watch(athleteProfileProvider);
    final loadedAthleteProfile = profileAsync.valueOrNull;
    final hasNoAthleteProfileYet =
        profileAsync.hasError && !profileAsync.hasValue;
    final mergedProfile = <String, dynamic>{
      ...authProfile,
      if (loadedAthleteProfile != null) ...loadedAthleteProfile,
    };

    String pickNonEmpty(List<dynamic> candidates) {
      for (final c in candidates) {
        final s = c?.toString().trim() ?? '';
        if (s.isNotEmpty) return s;
      }
      return '';
    }

    final email = pickNonEmpty([authProfile['email'], mergedProfile['email']]);
    final emailPrefix = email.contains('@') ? email.split('@').first.trim() : '';
    final resolvedName = pickNonEmpty([
      mergedProfile['displayName'],
      mergedProfile['fullName'],
      mergedProfile['name'],
      authProfile['displayName'],
      authProfile['fullName'],
      authProfile['name'],
      emailPrefix,
    ]);
    final displayName = resolvedName.isNotEmpty ? resolvedName : 'Athlete';
    final role = (authProfile['role'] ?? mergedProfile['role'] ?? 'ATHLETE')
        .toString()
        .toUpperCase();
    const officialRoles = {
      'REFEREE',
      'PROVINCIAL_DIRECTOR',
      'NATIONAL_DIRECTOR',
      'SYSTEM_ADMIN'
    };
    final isOfficial = officialRoles.contains(role);

    final myProfileId =
        loadedAthleteProfile?['id']?.toString() ?? authProfile['id']?.toString();
    final canEditAthleteProfile =
        !hasNoAthleteProfileYet && myProfileId != null && myProfileId.isNotEmpty;
    final clubName = mergedProfile['club'] is Map
        ? mergedProfile['club']['name']?.toString()
        : mergedProfile['clubName']?.toString();
    final location = [
      mergedProfile['city']?.toString(),
      mergedProfile['province']?.toString(),
    ].where((v) => v != null && v.isNotEmpty).join(', ');

    VisualPreferencesState visualPrefs;
    try {
      visualPrefs = ref.watch(visualPreferencesProvider);
    } catch (_) {
      visualPrefs = const VisualPreferencesState();
    }

    final myTeams = ref.watch(myTeamsProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    final primaryTeamName = myTeams.isNotEmpty
        ? (myTeams.first['name']?.toString().trim() ?? '')
        : '';

    final tokens = ArmSphereThemeTokens.of(context);
    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double statusBarTop = MediaQuery.paddingOf(context).top;
    const double compactAppBarHeight = 44.0;
    final double topBarBottom = statusBarTop + compactAppBarHeight;
    final double viewportHeight = MediaQuery.sizeOf(context).height;
    // Align the 112x112 circular fighter avatar dead-center inside the golden
    // laurel wreath halo of bg_passport_sanctum_halo.webp (~16.0% Y) and
    // Classic Arena medal ring (~18.5% Y).
    final double targetHaloCenterY =
        viewportHeight * (tokens.isForgedMythic ? 0.160 : 0.185);
    final double haloTopPadding =
        (targetHaloCenterY - topBarBottom - 56.0).clamp(2.0, 22.0);
    final double passportDockBoundary = MainShellScope.dockTopBoundary(context);
    final double passportBottomPadding =
        MainShellScope.dockedScrollBottomPadding(context);
    final String? activeAvatarUrl = visualPrefs.customPortraitImage ??
        (mergedProfile['profilePhoto'] ?? mergedProfile['avatarUrl'])
            ?.toString();

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.passportSanctum,
      backdropMode: MythicBackdropMode.hero,
      backdropDimming: 0.18,
      enableEmberVignette: true,
      extendBodyBehindAppBar: true,
      appBar: MythicAppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: compactAppBarHeight,
        showBottomBorder: false,
        title: null,
        leadingWidth: insideRootShell ? 0.0 : 56.0,
        leading: insideRootShell
            ? null
            : const Padding(
                padding: EdgeInsets.only(left: 4),
                child: CrystalBackButton(),
              ),
        actions: [
          CrystalIconPillButton(
            key: const ValueKey<String>('passport_share_fighter_card_btn'),
            icon: Icons.ios_share_rounded,
            iconColor: tokens.primaryAccent,
            tooltip: 'Share Fighter Card',
            onPressed: () {
              HapticFeedback.selectionClick();
              final cardData = ShareableFighterCardData.fromProfile(
                mergedProfile,
                activeTeamName:
                    primaryTeamName.isNotEmpty ? primaryTeamName : null,
                customPhotoUrl: visualPrefs.customPortraitImage,
              );
              final publicUrl = PublicShareLinkConfig.active
                  .buildAthleteProfileUrl(cardData.publicAthleteId);
              ShareCardPreviewSheet.show(
                context: context,
                sheetTitle: 'SHARE FIGHTER CARD',
                fileBaseName: 'armsphere_fighter_${cardData.handle}',
                shareCaption:
                    '${cardData.displayName} (${cardData.handle}) on ArmSphere',
                copyableUrl: publicUrl,
                fallbackCopyLabel: 'Copy Handle',
                fallbackCopyText: cardData.handle,
                cardBuilder: (style) => ShareableFighterCardWidget(
                  data: cardData,
                  style: style,
                ),
              );
            },
          ),
          if (canEditAthleteProfile)
            CrystalIconPillButton(
              key: const ValueKey<String>('passport_edit_profile_btn'),
              icon: Icons.edit_outlined,
              iconColor: tokens.primaryAccent,
              tooltip: 'Edit Athlete Profile',
              onPressed: () {
                HapticFeedback.selectionClick();
                _showEditProfileSheet(context, ref, mergedProfile, myProfileId!);
              },
            ),
          CrystalIconPillButton(
            key: const ValueKey<String>('passport_settings_btn'),
            icon: Icons.settings_outlined,
            iconColor: tokens.textSecondary,
            tooltip: 'Settings',
            onPressed: () {
              HapticFeedback.selectionClick();
              context.push('/settings');
            },
          ),
          if (!insideRootShell) const CrystalHomeButton(),
          const SizedBox(width: 8),
        ],
      ),
      body: TabForegroundTransition(
        tabIndex: 4,
        child: Padding(
        padding: EdgeInsets.only(top: topBarBottom),
        child: CrystalVaporDissolve(
          bottomMargin: passportDockBoundary,
          child: SingleChildScrollView(
            key: const PageStorageKey<String>('passport_tab_scroll'),
            controller: MainShellScope.scrollControllerForTab(context, 4),
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              passportBottomPadding,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            // 1. Top Sanctuary & Trophy Hall Header — Avatar Dead-Center in Medal Halo
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(height: haloTopPadding),
                // Circular Athlete Avatar (112x112) dead-center inside medal halo + camera badge
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: canEditAthleteProfile
                      ? () {
                          HapticFeedback.selectionClick();
                          _showEditProfileSheet(
                            context,
                            ref,
                            mergedProfile,
                            myProfileId!,
                          );
                        }
                      : null,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Builder(
                        builder: (context) {
                          final passportVerif =
                              ref.watch(verificationStatusProvider).valueOrNull;
                          final passportRingState = resolveAvatarRingState(
                            profileMap: <String, dynamic>{
                              ...mergedProfile,
                              'verifiedRoles': authState.verifiedRoles,
                              'userRole': authState.activeRole ??
                                  mergedProfile['userRole'] ??
                                  mergedProfile['role'],
                            },
                            isVerifiedAthlete:
                                (passportVerif != null &&
                                        passportVerif.officialEventEligible)
                                    ? true
                                    : null,
                          );
                          return GestureDetector(
                            onTap: () {
                              FullScreenMediaViewer.show(
                                context,
                                imageUrl: activeAvatarUrl,
                                title: displayName,
                                heroTag: 'athlete_portrait_${myProfileId ?? 'self'}',
                              );
                            },
                            child: Hero(
                              tag: 'athlete_portrait_${myProfileId ?? 'self'}',
                              child: MythicFighterAvatar(
                                key: const ValueKey<String>('passport_halo_avatar'),
                                imageUrl: activeAvatarUrl,
                                initial: displayName,
                                size: 112,
                                ringState: passportRingState,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    blurRadius: 20,
                                    spreadRadius: 2,
                                  ),
                                  BoxShadow(
                                    color: tokens.primaryAccent
                                        .withValues(alpha: 0.18),
                                    blurRadius: 18,
                                    spreadRadius: 1,
                                  ),
                                ],
                                semanticLabel: 'Athlete Avatar for $displayName',
                              ),
                            ),
                          );
                        },
                      ),
                      if (canEditAthleteProfile)
                        Positioned(
                          right: 0,
                          bottom: 2,
                          child: Semantics(
                            button: true,
                            label: 'Edit Profile Photo',
                            child: Container(
                              key: const ValueKey<String>(
                                'passport_avatar_edit_badge',
                              ),
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: tokens.modalSurface,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: tokens.primaryAccent
                                      .withValues(alpha: 0.85),
                                  width: 1.25,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.55),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.camera_alt_rounded,
                                size: 15,
                                color: tokens.primaryAccentLight,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Calibrated dark vignette backdrop behind identity text & pills (zero BackdropFilter)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: tokens.isClassicArena
                        ? LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.0),
                              Colors.black.withValues(alpha: 0.56),
                              Colors.black.withValues(alpha: 0.42),
                            ],
                            stops: const [0.0, 0.35, 1.0],
                          )
                        : null,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // 1. Athlete Full Name (22sp bold, centered)
                      StaticSafeNameText(
                        displayName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 22,
                          color: tokens.textPure,
                          height: 1.15,
                          shadows: tokens.adaptiveTextShadows,
                        ),
                      ),
                      const SizedBox(height: 6),
                      // 2. Compact 1-line subtitle: City, Province • Team (team tappable -> /teams)
                      Builder(
                        builder: (context) {
                          final String teamOrClub = primaryTeamName.isNotEmpty
                              ? primaryTeamName
                              : (clubName?.trim() ?? '');
                          final bool hasLocation = location.isNotEmpty;
                          final bool hasTeam = teamOrClub.isNotEmpty;
                          final String fallbackText =
                              email.isEmpty ? 'Federation Member' : email;

                          if (!hasLocation && !hasTeam) {
                            return Text(
                              fallbackText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: tokens.textSecondary,
                                shadows: tokens.adaptiveTextShadows,
                              ),
                            );
                          }

                          return Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 0,
                            runSpacing: 2,
                            children: [
                              if (hasLocation)
                                Text(
                                  location,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.textSecondary,
                                    shadows: tokens.adaptiveTextShadows,
                                  ),
                                ),
                              if (hasLocation && hasTeam)
                                Text(
                                  '  •  ',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              if (hasTeam)
                                GestureDetector(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    context.push('/teams');
                                  },
                                  child: Text(
                                    teamOrClub,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.primaryAccentLight,
                                      shadows: tokens.adaptiveTextShadows,
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      // 3. Compact single-row subtle glass pills (harmonized muted palette)
                      Builder(
                        builder: (context) {
                          final bool isAdminRole = role == 'SYSTEM_ADMIN' ||
                              role == 'ADMIN' ||
                              authState.verifiedRoles.any((r) =>
                                  r.trim().toUpperCase() == 'SYSTEM_ADMIN' ||
                                  r.trim().toUpperCase() == 'ADMIN');
                          final bool hasRefereeRole = role == 'REFEREE' ||
                              authState.verifiedRoles.any(
                                  (r) => r.trim().toUpperCase() == 'REFEREE');
                          final Color mutedGlassBg =
                              tokens.recessedSurface.withValues(alpha: 0.72);

                          return Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (isAdminRole)
                                Container(
                                  key: const ValueKey<String>(
                                      'passport_role_admin_pill'),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 3.5),
                                  decoration: BoxDecoration(
                                    color: mutedGlassBg,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: tokens.primaryAccent
                                          .withValues(alpha: 0.42),
                                      width: 0.9,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.shield_rounded,
                                        size: 11.5,
                                        color: tokens.primaryAccentLight,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'System Admin',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.25,
                                          color: tokens.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              _buildRadarPrivacyBadge(context, mergedProfile),
                              if (hasRefereeRole)
                                Container(
                                  key: const ValueKey<String>(
                                      'passport_official_ref_pill'),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 3.5),
                                  decoration: BoxDecoration(
                                    color: mutedGlassBg,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: tokens.semanticEmerald
                                          .withValues(alpha: 0.42),
                                      width: 0.9,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.verified_rounded,
                                        size: 11.5,
                                        color: tokens.semanticEmerald,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Official Ref',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.25,
                                          color: tokens.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (!isOfficial && hasNoAthleteProfileYet) ...[
              Container(
                key: const ValueKey<String>('passport_complete_profile_card'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: tokens.cardSurface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.badge_outlined,
                          size: 18,
                          color: tokens.primaryAccent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'FINISH YOUR ATHLETE PROFILE',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'You skipped setup during registration. Add your ring name, city, and specs to unlock profile editing, rankings, and competitions.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const ValueKey<String>('passport_complete_profile_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.primaryAccent,
                          foregroundColor: const Color(0xFF0E0A06),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          ref.read(authProvider.notifier).reopenOnboarding();
                        },
                        icon: const Icon(Icons.edit_note_rounded, size: 18),
                        label: const Text(
                          'Complete Athlete Profile',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (!isOfficial) ...[
              const AthletePassportVerificationCard(),
              const SizedBox(height: 16),
            ],

            // 2. Competitive ELO Rating with Arm-Switch Flip (SIG-4 & SIG-3)
            Text(
              'COMPETITIVE ELO RATING',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                fontSize: 11,
                color: tokens.textMuted,
              ),
            ),
            const SizedBox(height: 10),
            profileAsync.when(
              loading: () => const SkeletonPlaceholder(height: 148),
              error: (_, __) => ArmSwitchEloCard(profileData: mergedProfile),
              data: (p) => ArmSwitchEloCard(profileData: p),
            ),
            const SizedBox(height: 22),

            // 4. Biometrics & Specifications (Unbundled Plane)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'BIOMETRICS & SPECIFICATIONS',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      color: tokens.textMuted,
                    ),
                  ),
                ),
                if (canEditAthleteProfile)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _showEditProfileSheet(context, ref, mergedProfile, myProfileId!);
                    },
                    child: Text(
                      'EDIT METRICS',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.primaryAccent,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            profileAsync.when(
              loading: () => const SkeletonPlaceholder(height: 112),
              error: (_, __) => _buildBiometricsCard(
                context,
                ref,
                mergedProfile,
                onEditTap: canEditAthleteProfile
                    ? () {
                        HapticFeedback.selectionClick();
                        _showEditProfileSheet(
                          context,
                          ref,
                          mergedProfile,
                          myProfileId!,
                        );
                      }
                    : null,
                onFieldTap: canEditAthleteProfile
                    ? (fieldKey) {
                        HapticFeedback.selectionClick();
                        _showEditProfileSheet(
                          context,
                          ref,
                          mergedProfile,
                          myProfileId!,
                          initialFocusField: fieldKey,
                        );
                      }
                    : null,
              ),
              data: (p) => _buildBiometricsCard(
                context,
                ref,
                p,
                onEditTap: canEditAthleteProfile
                    ? () {
                        HapticFeedback.selectionClick();
                        _showEditProfileSheet(context, ref, p, myProfileId!);
                      }
                    : null,
                onFieldTap: canEditAthleteProfile
                    ? (fieldKey) {
                        HapticFeedback.selectionClick();
                        _showEditProfileSheet(
                          context,
                          ref,
                          p,
                          myProfileId!,
                          initialFocusField: fieldKey,
                        );
                      }
                    : null,
              ),
            ),
            const SizedBox(height: 22),

            // 4b. Organization / ArmSphere / Team-Issued Referee Certifications
            if (mergedProfile['refereeCertifications'] is List &&
                (mergedProfile['refereeCertifications'] as List).isNotEmpty) ...[
              Text(
                'REFEREE CERTIFICATIONS',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  color: tokens.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              ...(mergedProfile['refereeCertifications'] as List)
                  .whereType<Map>()
                  .map((raw) {
                final cert = Map<String, dynamic>.from(raw);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: RefereeCertificationListCard(cert: cert),
                );
              }),
              const SizedBox(height: 8),
            ],
            const AvatarRingLegendButton(label: 'Badge & Ring Key'),
            const SizedBox(height: 14),

            // 5. Account & Federation Workspaces
            Text(
              'ACCOUNT & FEDERATION WORKSPACES',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                fontSize: 11,
                color: tokens.textMuted,
              ),
            ),
            const SizedBox(height: 10),
            ElevatedActionCard(
              padding: EdgeInsets.zero,
              enableSlashes: false,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(17),
                child: Column(
                  children: [
                    _WorkspaceTile(
                      rowIndex: 0,
                      icon: Icons.event_note_rounded,
                      iconColor: tokens.semanticEmerald,
                      title: 'My Competitions',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/athlete/competitions');
                      },
                    ),
                    Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                    _WorkspaceTile(
                      rowIndex: 1,
                      icon: Icons.radar_rounded,
                      iconColor: tokens.combatCrimson,
                      title: 'My Radar & Beacons',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/radar?scope=mine');
                      },
                    ),
                    Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                    _WorkspaceTile(
                      rowIndex: 1,
                      icon: Icons.fitness_center,
                      iconColor: tokens.primaryAccent,
                      title: 'Training Log & PRs',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push(myProfileId != null
                            ? '/athlete/$myProfileId/training-log'
                            : '/settings');
                      },
                    ),
                    Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                    _WorkspaceTile(
                      rowIndex: 2,
                      icon: Icons.military_tech_outlined,
                      iconColor: tokens.primaryAccent,
                      title: 'Athletic Honors',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/athlete/achievements');
                      },
                    ),
                    Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                    _WorkspaceTile(
                      rowIndex: 3,
                      icon: Icons.groups_outlined,
                      iconColor: tokens.combatSteelBlue,
                      title: 'Teams & Clubs',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/teams');
                      },
                    ),
                    Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                    _WorkspaceTile(
                      key: const ValueKey<String>('passport_community_feed_tile'),
                      rowIndex: 4,
                      icon: Icons.forum_outlined,
                      iconColor: tokens.primaryAccent,
                      title: 'Community Feed',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/community/feed');
                      },
                    ),
                    Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                    _WorkspaceTile(
                      rowIndex: 4,
                      icon: Icons.emoji_events_outlined,
                      iconColor: tokens.primaryAccent,
                      title: 'Championship Titles',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/championship/titles');
                      },
                    ),
                    Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                    _WorkspaceTile(
                      key: const ValueKey<String>('passport_switch_account_tile'),
                      rowIndex: 5,
                      icon: Icons.switch_account_outlined,
                      iconColor: tokens.textSecondary,
                      title: 'Switch Account',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        AccountSwitcherSheet.show(
                          context,
                          ref,
                          isFromSettings: false,
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                    _WorkspaceTile(
                      key: const ValueKey<String>('passport_logout_tile'),
                      rowIndex: 6,
                      icon: Icons.logout,
                      iconColor: AppTheme.error,
                      title: 'Log Out',
                      subtitle: null,
                      isDestructive: true,
                      onTap: () => _confirmAndLogout(context, ref),
                    ),
                  ],
                ),
              ),
            ),
                  ],
                ),
              ),
            ),
          ),
      ),
    );
  }

  Future<void> _confirmAndLogout(BuildContext context, WidgetRef ref) async {
    HapticFeedback.selectionClick();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final dialogTokens = ArmSphereThemeTokens.of(dialogContext);
        return AlertDialog(
          key: const ValueKey<String>('logout_confirmation_dialog'),
          backgroundColor: dialogTokens.modalSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: dialogTokens.cardBorder),
          ),
          title: Text(
            'Log Out of ArmSphere?',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontWeight: FontWeight.w800,
              fontSize: 17,
              color: dialogTokens.textPure,
            ),
          ),
          content: Text(
            'You can sign back in anytime from your saved accounts on this device.',
            style: TextStyle(
              fontFamily: AppTheme.fontBody,
              fontSize: 13.5,
              height: 1.45,
              color: dialogTokens.textSecondary,
            ),
          ),
          actions: [
            TextButton(
              key: const ValueKey<String>('logout_dialog_cancel_btn'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: dialogTokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            FilledButton(
              key: const ValueKey<String>('logout_dialog_confirm_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFC81E1E),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text(
                'Log Out',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) return;
    HapticFeedback.mediumImpact();
    await ref.read(authProvider.notifier).logout();
    if (context.mounted) {
      context.go('/welcome');
    }
  }

  Widget _buildRadarPrivacyBadge(
    BuildContext context,
    Map<String, dynamic> profile,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final mode =
        (profile['locationVisibility']?.toString() ?? 'AREA').toUpperCase();
    final IconData icon;
    final String label;
    final Color accent;
    if (mode == 'GHOST') {
      icon = Icons.visibility_off_rounded;
      label = 'Ghost Mode';
      accent = tokens.textMuted;
    } else if (mode == 'TRAVEL_ONLY') {
      icon = Icons.flight_takeoff_rounded;
      label = 'Travel Only';
      accent = tokens.primaryAccentLight;
    } else {
      icon = Icons.radar_rounded;
      label = 'Area Radar';
      accent = tokens.combatSteelBlue;
    }

    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        context.push('/settings');
      },
      child: Container(
        key: const ValueKey('profile_radar_privacy_badge'),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
        decoration: BoxDecoration(
          color: tokens.recessedSurface.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: accent.withValues(alpha: 0.38),
            width: 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 11.5, color: accent),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.25,
                color: tokens.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBiometricsCard(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> profile, {
    VoidCallback? onEditTap,
    void Function(String fieldKey)? onFieldTap,
  }) {
    final unitSystem = ref.watch(measurementUnitProvider);
    final pendingItems = ref.watch(pendingBiometricsSyncProvider);
    final latestWeighIn = OfficialWeighInRecord.tryFromDynamic(
      profile['latestOfficialWeighIn'],
    );
    final athleteId = profile['id']?.toString() ?? '';

    final conflictItem = pendingItems.cast<Map<String, dynamic>?>().firstWhere(
          (item) => item?['status'] == 'CONFLICT_NEEDS_REVIEW',
          orElse: () => null,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            return Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: _buildUnitToggleChip(context, ref, unitSystem),
                ),
              ),
            );
          },
        ),
        if (pendingItems.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (conflictItem != null ? AppTheme.error : AppTheme.warning)
                  .withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: (conflictItem != null ? AppTheme.error : AppTheme.warning)
                    .withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      conflictItem != null
                          ? Icons.warning_amber_rounded
                          : Icons.cloud_sync_rounded,
                      size: 16,
                      color: conflictItem != null
                          ? AppTheme.error
                          : AppTheme.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        conflictItem != null
                            ? 'BIOMETRICS VERSION CONFLICT DETECTED'
                            : 'PENDING OFFLINE BIOMETRICS SYNC (${pendingItems.length})',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: conflictItem != null
                              ? AppTheme.error
                              : AppTheme.warning,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  conflictItem != null
                      ? 'Newer biometric measurements were saved on the server while you were offline. Choose whether to keep the server record or apply your local measurements.'
                      : 'Your physical measurement edits are saved locally and will sync automatically when connectivity returns.',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontBody,
                    fontSize: 11.5,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                if (conflictItem != null)
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final queueItemId =
                                conflictItem['id']?.toString() ?? '';
                            await ref
                                .read(athleteProfileProvider.notifier)
                                .resolveBiometricsConflictKeepServer(
                                  athleteId: athleteId,
                                  queueItemId: queueItemId,
                                );
                          },
                          child: const Text(
                            'Keep Server Values',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () async {
                            final queueItemId =
                                conflictItem['id']?.toString() ?? '';
                            final rawPayload = conflictItem['payload'];
                            final localBio = rawPayload is Map
                                ? Map<String, dynamic>.from(rawPayload)
                                : <String, dynamic>{};
                            final conflictPayload =
                                conflictItem['conflictPayload'] is Map
                                    ? Map<String, dynamic>.from(
                                        conflictItem['conflictPayload'] as Map)
                                    : const <String, dynamic>{};
                            final conflictDetails =
                                conflictPayload['details'] is Map
                                    ? Map<String, dynamic>.from(
                                        conflictPayload['details'] as Map)
                                    : const <String, dynamic>{};
                            final latestServerVersion =
                                (conflictDetails['serverVersion'] as num?)
                                        ?.toInt() ??
                                    1;
                            await ref
                                .read(athleteProfileProvider.notifier)
                                .resolveBiometricsConflictUseLocal(
                                  athleteId: athleteId,
                                  queueItemId: queueItemId,
                                  localBiometrics: localBio,
                                  latestServerVersion: latestServerVersion,
                                );
                          },
                          child: const Text(
                            'Apply My Edits',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () async {
                        HapticFeedback.lightImpact();
                        final saveResult = await ref
                            .read(athleteProfileProvider.notifier)
                            .retryPendingBiometricsSync(athleteId);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            CrystalSnackBar(
                              content: Text(
                                saveResult.isSynced
                                    ? 'Pending biometrics synced with server.'
                                    : 'Still offline — measurements remain safely queued.',
                              ),
                              backgroundColor: saveResult.isSynced
                                  ? AppTheme.success
                                  : AppTheme.warning,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.sync_rounded, size: 14),
                      label: const Text(
                        'Retry Sync Now',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        BiometricsHorizontalCarousel(
          profile: profile,
          unitSystem: unitSystem,
          onEditTap: onEditTap,
          onFieldTap: onFieldTap,
        ),
        if (latestWeighIn != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0x38080D18),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppTheme.goldPrimary.withValues(alpha: 0.32),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.scale_rounded,
                  size: 16,
                  color: AppTheme.goldPrimary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'STAGE 04 OFFICIAL EVENT WEIGH-IN (${latestWeighIn.status})',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: AppTheme.goldPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${PhysicalUnitConverter.formatWeight(latestWeighIn.weightKg, unitSystem)}'
                        '${latestWeighIn.eventTitle != null ? ' • ${latestWeighIn.eventTitle}' : ''}'
                        '${latestWeighIn.officialName != null ? ' • Certified by ${latestWeighIn.officialName}' : ''}',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 11.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildUnitToggleChip(
    BuildContext context,
    WidgetRef ref,
    MeasurementUnitSystem currentUnit,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0x38080D18),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildUnitChipOption(
            context,
            label: 'METRIC (cm / kg)',
            selected: currentUnit == MeasurementUnitSystem.metric,
            onTap: () {
              HapticFeedback.selectionClick();
              ref
                  .read(measurementUnitProvider.notifier)
                  .setUnit(MeasurementUnitSystem.metric);
            },
          ),
          _buildUnitChipOption(
            context,
            label: 'IMPERIAL (in / lbs)',
            selected: currentUnit == MeasurementUnitSystem.imperial,
            onTap: () {
              HapticFeedback.selectionClick();
              ref
                  .read(measurementUnitProvider.notifier)
                  .setUnit(MeasurementUnitSystem.imperial);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildUnitChipOption(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? tokens.primaryAccent.withValues(alpha: 0.22)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: selected ? tokens.primaryAccentLight : tokens.textSecondary,
          ),
        ),
      ),
    );
  }

  Future<void> _showBiometricsHistorySheet(
    BuildContext context,
    WidgetRef ref,
    String athleteId,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xAA030509),
      builder: (sheetCtx) {
        return Consumer(
          builder: (ctx, sheetRef, _) {
            final tokens = ArmSphereThemeTokens.of(ctx);
            final unitSystem = sheetRef.watch(measurementUnitProvider);
            final historyAsync =
                sheetRef.watch(biometricsHistoryProvider(athleteId));

            return CrystalModalSheet(
              title: 'Tape History',
              subtitle: 'Self-reported edits & official weigh-ins',
              headerIcon: Icons.history_edu_rounded,
              accentColor: tokens.primaryAccent,
              secondaryActionLabel: 'Close',
              child: SizedBox(
                height: 360,
                child: historyAsync.when(
                  loading: () => Center(
                    child: CircularProgressIndicator(
                      color: tokens.primaryAccent,
                    ),
                  ),
                  error: (err, _) => Center(
                    child: Text(
                      'Could not load measurement history: $err',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                  data: (entries) {
                    if (entries.isEmpty) {
                      return const Center(
                        child: Text(
                          'No measurement history recorded yet.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      );
                    }
                    return ListView.separated(
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => const Divider(
                        height: 16,
                        color: Color(0x22FFFFFF),
                      ),
                      itemBuilder: (_, idx) {
                        final entry = entries[idx];
                        final spec = kPhysicalBiometricSpecs.firstWhere(
                          (s) => s.apiKey == entry.fieldName,
                          orElse: () => PhysicalBiometricFieldSpec(
                            field: PhysicalBiometricField.values.firstWhere(
                              (f) => f.name == entry.fieldName,
                              orElse: () =>
                                  PhysicalBiometricField.forearmCircumference,
                            ),
                            apiKey: entry.fieldName,
                            label: entry.fieldName,
                            shortTag: entry.fieldName.toUpperCase(),
                            guideHint: entry.fieldName,
                            minCm: 1,
                            maxCm: 300,
                            h2hMaxExpectedCm: 100,
                          ),
                        );
                        final prevStr = entry.previousValue != null
                            ? PhysicalUnitConverter.formatLength(
                                entry.previousValue,
                                unitSystem,
                              )
                            : 'Not set';
                        final newStr = entry.newValue != null
                            ? PhysicalUnitConverter.formatLength(
                                entry.newValue,
                                unitSystem,
                              )
                            : 'Cleared (Not set)';
                        final isOfficial =
                            entry.verificationStatus.apiValue ==
                                'OFFICIALLY_VERIFIED';

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    spec.label,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: (isOfficial
                                            ? AppTheme.emerald
                                            : AppTheme.cyan)
                                        .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    isOfficial
                                        ? 'OFFICIALLY VERIFIED'
                                        : 'SELF-REPORTED',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: isOfficial
                                          ? AppTheme.emerald
                                          : AppTheme.cyan,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$prevStr  →  $newStr',
                              style: const TextStyle(
                                fontFamily: AppTheme.fontMono,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.goldPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (entry.updatedByName != null &&
                                    entry.updatedByName!.isNotEmpty)
                                  'Updated by ${entry.updatedByName}',
                                if (entry.officialName != null &&
                                    entry.officialName!.isNotEmpty)
                                  'Official: ${entry.officialName}',
                                _fmtDate(entry.createdAt
                                        ?.toIso8601String() ??
                                    ''),
                              ].where((s) => s.isNotEmpty).join(' • '),
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showEditProfileSheet(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> profile,
    String athleteId, {
    String? initialFocusField,
  }) async {
    final measurements = profile['measurements'] is Map
        ? Map<String, dynamic>.from(profile['measurements'] as Map)
        : null;
    final currentBioRecord = PhysicalBiometricsRecord.fromProfileMap(profile);
    MeasurementUnitSystem activeUnit = ref.read(measurementUnitProvider);

    double? parsePositive(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble() > 0 ? v.toDouble() : null;
      final p = double.tryParse(v.toString().trim());
      return (p != null && p > 0) ? p : null;
    }

    final initialWeightKg = parsePositive(
      profile['weight'] ?? profile['weightKg'] ?? measurements?['weight'],
    );
    final initialHeightCm = parsePositive(
      profile['height'] ?? profile['heightCm'] ?? measurements?['height'],
    );
    final initialReachCm = parsePositive(
      profile['reach'] ?? profile['reachCm'] ?? measurements?['reach'],
    );

    final nameCtrl = TextEditingController(
      text: profile['displayName']?.toString() ?? '',
    );
    final bioCtrl = TextEditingController(
      text: profile['biography']?.toString() ?? '',
    );
    final weightCtrl = TextEditingController(
      text: PhysicalUnitConverter.formatWeightForInput(
        initialWeightKg,
        activeUnit,
      ),
    );
    final heightCtrl = TextEditingController(
      text: PhysicalUnitConverter.formatForInput(initialHeightCm, activeUnit),
    );
    final reachCtrl = TextEditingController(
      text: PhysicalUnitConverter.formatForInput(initialReachCm, activeUnit),
    );

    // All six canonical physical biometric controllers — strict 1:1 field mapping
    final forearmCtrl = TextEditingController(
      text: PhysicalUnitConverter.formatForInput(
        currentBioRecord.forearmCircumference,
        activeUnit,
      ),
    );
    final bicepCtrl = TextEditingController(
      text: PhysicalUnitConverter.formatForInput(
        currentBioRecord.bicepCircumference,
        activeUnit,
      ),
    );
    final handLengthCtrl = TextEditingController(
      text: PhysicalUnitConverter.formatForInput(
        currentBioRecord.handLength,
        activeUnit,
      ),
    );
    final handWidthCtrl = TextEditingController(
      text: PhysicalUnitConverter.formatForInput(
        currentBioRecord.handWidth,
        activeUnit,
      ),
    );
    final palmLengthCtrl = TextEditingController(
      text: PhysicalUnitConverter.formatForInput(
        currentBioRecord.palmLength,
        activeUnit,
      ),
    );
    final armSpanCtrl = TextEditingController(
      text: PhysicalUnitConverter.formatForInput(
        currentBioRecord.armSpan,
        activeUnit,
      ),
    );

    final Map<String, TextEditingController> bioControllers = {
      'forearmCircumference': forearmCtrl,
      'bicepCircumference': bicepCtrl,
      'handLength': handLengthCtrl,
      'handWidth': handWidthCtrl,
      'palmLength': palmLengthCtrl,
      'armSpan': armSpanCtrl,
    };
    final Map<String, FocusNode> fieldFocusNodes = {
      'weight': FocusNode(),
      'height': FocusNode(),
      'reach': FocusNode(),
      'forearmCircumference': FocusNode(),
      'bicepCircumference': FocusNode(),
      'handLength': FocusNode(),
      'handWidth': FocusNode(),
      'palmLength': FocusNode(),
      'armSpan': FocusNode(),
    };
    bool initialFocusScheduled = false;
    final Map<String, String?> fieldErrors = {};

    void switchEditorUnits(
      MeasurementUnitSystem nextUnit,
      void Function(void Function()) setSheetState,
    ) {
      if (nextUnit == activeUnit) return;
      final prevUnit = activeUnit;

      void convertLengthField(TextEditingController ctrl) {
        final raw = double.tryParse(ctrl.text.trim());
        if (raw == null || raw <= 0) return;
        final canonicalCm =
            PhysicalUnitConverter.inputToCanonicalCm(raw, prevUnit);
        ctrl.text =
            PhysicalUnitConverter.formatForInput(canonicalCm, nextUnit);
      }

      final rawWeight = double.tryParse(weightCtrl.text.trim());
      if (rawWeight != null && rawWeight > 0) {
        final canonicalKg =
            PhysicalUnitConverter.inputToCanonicalKg(rawWeight, prevUnit);
        weightCtrl.text =
            PhysicalUnitConverter.formatWeightForInput(canonicalKg, nextUnit);
      }

      convertLengthField(heightCtrl);
      convertLengthField(reachCtrl);
      for (final ctrl in bioControllers.values) {
        convertLengthField(ctrl);
      }

      ref.read(measurementUnitProvider.notifier).state = nextUnit;
      setSheetState(() {
        activeUnit = nextUnit;
        fieldErrors.clear();
      });
    }

    const arms = ['RIGHT', 'LEFT', 'AMBIDEXTROUS'];
    String selectedArm =
        (profile['dominantArm']?.toString() ?? 'RIGHT').toUpperCase();
    if (!arms.contains(selectedArm)) {
      selectedArm = 'RIGHT';
    }

    const locationModes = ['AREA', 'TRAVEL_ONLY', 'GHOST'];
    const locationModeLabels = <String, String>{
      'AREA': 'Approximate Area (~1 km fuzz)',
      'TRAVEL_ONLY': 'Travel Beacons Only',
      'GHOST': 'Ghost Mode (Hidden on Radar)',
    };
    String selectedLocationVisibility =
        (profile['locationVisibility']?.toString() ?? 'AREA').toUpperCase();
    if (!locationModes.contains(selectedLocationVisibility)) {
      selectedLocationVisibility = 'AREA';
    }
    String selectedCity = profile['city']?.toString() ?? '';
    final TextEditingController cityCtrl =
        TextEditingController(text: selectedCity);
    const provinces = <String>[
      'Punjab',
      'Sindh',
      'KPK',
      'Balochistan',
      'Islamabad',
      'AJK',
      'Gilgit-Baltistan',
    ];
    String selectedProvince = ArmSphereMapConfig.toCompactProvinceLabel(
      ArmSphereMapConfig.normalizeProvince(
        profile['province']?.toString() ?? '',
        fallbackCity: selectedCity,
      ),
    );
    if (!provinces.contains(selectedProvince)) {
      selectedProvince = 'Punjab';
    }
    double? parseCoord(dynamic raw) {
      if (raw is num) return raw.toDouble();
      return double.tryParse(raw?.toString().trim() ?? '');
    }
    double? selectedLat = parseCoord(profile['latitude']);
    double? selectedLng = parseCoord(profile['longitude']);
    String? resolvedAddress = selectedCity.trim().isNotEmpty
        ? '$selectedCity, $selectedProvince'
        : null;

    final visualPrefsAtOpen = ref.read(visualPreferencesProvider);
    String? currentAvatarUrl = visualPrefsAtOpen.customPortraitImage ??
        (profile['profilePhoto'] ?? profile['avatarUrl'])?.toString();
    if (currentAvatarUrl != null && currentAvatarUrl.trim().isEmpty) {
      currentAvatarUrl = null;
    }
    bool uploadingPhoto = false;
    String? photoError;
    String? photoStatusMessage;
    final GlobalKey biometricsSectionKey = GlobalKey();
    bool saving = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xAA030509),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final sheetTokens = ArmSphereThemeTokens.of(ctx);
            if (!initialFocusScheduled &&
                initialFocusField != null &&
                fieldFocusNodes.containsKey(initialFocusField)) {
              initialFocusScheduled = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final bioCtx = biometricsSectionKey.currentContext;
                if (bioCtx != null) {
                  Scrollable.ensureVisible(
                    bioCtx,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                  );
                }
                final node = fieldFocusNodes[initialFocusField];
                if (node != null && node.canRequestFocus) {
                  node.requestFocus();
                }
              });
            }

            Future<void> pickAndUploadPhoto(ImageSource source) async {
              if (uploadingPhoto || saving) return;
              CrystalModalSheet.unfocusActiveInput(ctx);
              setSheetState(() {
                uploadingPhoto = true;
                photoError = null;
                photoStatusMessage = null;
              });
              try {
                final picker = ImagePicker();
                final picked = await picker.pickImage(
                  source: source,
                  maxWidth: 960,
                  maxHeight: 960,
                  imageQuality: 80,
                );
                if (picked == null) {
                  if (ctx.mounted) {
                    setSheetState(() => uploadingPhoto = false);
                  }
                  return;
                }
                final rawBytes = await picked.readAsBytes();
                final prepared = await prepareImageForUpload(
                  bytes: rawBytes,
                  fileName: picked.name,
                  fallbackStem: 'athlete_avatar',
                );
                if (!prepared.success ||
                    prepared.bytes == null ||
                    prepared.mimeType == null ||
                    prepared.fileName == null) {
                  if (ctx.mounted) {
                    setSheetState(() {
                      uploadingPhoto = false;
                      photoError = prepared.errorMessage ??
                          'Please choose a valid JPEG, PNG, or WebP photo.';
                    });
                  }
                  return;
                }
                final result = await ref
                    .read(athleteProfileProvider.notifier)
                    .uploadAndSaveProfilePhoto(
                      athleteId: athleteId,
                      fileName: prepared.fileName!,
                      mimeType: prepared.mimeType!,
                      bytes: prepared.bytes!,
                    );
                if (!ctx.mounted) return;
                if (result.success) {
                  await ref
                      .read(visualPreferencesProvider.notifier)
                      .setPortraitPresetOrUrl(null);
                  setSheetState(() {
                    uploadingPhoto = false;
                    currentAvatarUrl = result.photoUrl;
                    photoStatusMessage =
                        result.message ?? 'Profile photo updated.';
                  });
                } else {
                  setSheetState(() {
                    uploadingPhoto = false;
                    photoError =
                        result.message ?? 'Could not upload profile photo.';
                  });
                }
              } catch (e) {
                if (!ctx.mounted) return;
                setSheetState(() {
                  uploadingPhoto = false;
                  photoError = formatImagePickerError(e);
                });
              }
            }

            Future<void> removeCurrentPhoto() async {
              if (uploadingPhoto || saving) return;
              CrystalModalSheet.unfocusActiveInput(ctx);
              setSheetState(() {
                uploadingPhoto = true;
                photoError = null;
                photoStatusMessage = null;
              });
              final result = await ref
                  .read(athleteProfileProvider.notifier)
                  .removeProfilePhoto(athleteId: athleteId);
              if (!ctx.mounted) return;
              if (result.success) {
                await ref
                    .read(visualPreferencesProvider.notifier)
                    .setPortraitPresetOrUrl(null);
                setSheetState(() {
                  uploadingPhoto = false;
                  currentAvatarUrl = null;
                  photoStatusMessage = 'Profile photo removed.';
                });
              } else {
                setSheetState(() {
                  uploadingPhoto = false;
                  photoError =
                      result.message ?? 'Could not remove profile photo.';
                });
              }
            }
            final lenSuffix = PhysicalUnitConverter.lengthUnitLabel(activeUnit);
            final wtSuffix = PhysicalUnitConverter.weightUnitLabel(activeUnit);

            Future<void> submitChanges() async {
              CrystalModalSheet.unfocusActiveInput(ctx);
              HapticFeedback.mediumImpact();

              // Validate all six physical biometric inputs before sending
              final nextErrors = <String, String?>{};
              final bioPayload = <String, dynamic>{};

              for (final spec in kPhysicalBiometricSpecs) {
                final ctrl = bioControllers[spec.apiKey]!;
                final validation =
                    PhysicalUnitConverter.parseAndValidateBiometricInput(
                  rawText: ctrl.text,
                  spec: spec,
                  unit: activeUnit,
                );
                if (!validation.isValid) {
                  nextErrors[spec.apiKey] = validation.errorMessage;
                } else {
                  // Preserve explicit null when an athlete clears or leaves a field blank
                  bioPayload[spec.apiKey] = validation.canonicalCm;
                }
              }

              // Validate optional weight, height, reach inputs if non-empty
              double? canonicalWeightKg;
              if (weightCtrl.text.trim().isNotEmpty) {
                final parsedW = double.tryParse(weightCtrl.text.trim());
                final kg = parsedW != null
                    ? PhysicalUnitConverter.inputToCanonicalKg(
                        parsedW,
                        activeUnit,
                      )
                    : null;
                if (kg == null || kg < 30 || kg > 260) {
                  nextErrors['weight'] = 'Enter a valid body weight.';
                } else {
                  canonicalWeightKg = kg;
                }
              }

              double? canonicalHeightCm;
              if (heightCtrl.text.trim().isNotEmpty) {
                final parsedH = double.tryParse(heightCtrl.text.trim());
                final cm = parsedH != null
                    ? PhysicalUnitConverter.inputToCanonicalCm(
                        parsedH,
                        activeUnit,
                      )
                    : null;
                if (cm == null || cm < 100 || cm > 250) {
                  nextErrors['height'] = 'Enter a valid standing height.';
                } else {
                  canonicalHeightCm = cm;
                }
              }

              double? canonicalReachCm;
              if (reachCtrl.text.trim().isNotEmpty) {
                final parsedR = double.tryParse(reachCtrl.text.trim());
                final cm = parsedR != null
                    ? PhysicalUnitConverter.inputToCanonicalCm(
                        parsedR,
                        activeUnit,
                      )
                    : null;
                if (cm == null || cm < 100 || cm > 270) {
                  nextErrors['reach'] = 'Enter a valid arm reach.';
                } else {
                  canonicalReachCm = cm;
                }
              }

              if (nextErrors.isNotEmpty) {
                setSheetState(() {
                  fieldErrors
                    ..clear()
                    ..addAll(nextErrors);
                });
                return;
              }

              setSheetState(() {
                fieldErrors.clear();
                saving = true;
              });

              final profilePayload = <String, dynamic>{
                if (nameCtrl.text.trim().length >= 2)
                  'displayName': nameCtrl.text.trim(),
                'dominantArm': selectedArm,
                'handedness': selectedArm,
                'biography': bioCtrl.text.trim(),
                if (selectedCity.trim().isNotEmpty) 'city': selectedCity.trim(),
                if (selectedProvince.trim().isNotEmpty)
                  'province': selectedProvince.trim(),
                if (selectedLat != null) 'latitude': selectedLat,
                if (selectedLng != null) 'longitude': selectedLng,
                'locationVisibility': selectedLocationVisibility,
                if (canonicalWeightKg != null) 'weight': canonicalWeightKg,
                if (canonicalHeightCm != null) 'height': canonicalHeightCm,
                if (canonicalReachCm != null) 'reach': canonicalReachCm,
              };

              final saveResult = await ref
                  .read(athleteProfileProvider.notifier)
                  .updateProfileAndBiometricsDetailed(
                    athleteId: athleteId,
                    profileData: profilePayload,
                    biometricsData: bioPayload,
                    expectedBiometricsVersion: currentBioRecord.version,
                    clientUpdatedAt:
                        currentBioRecord.updatedAt?.toIso8601String(),
                  );

              if (!ctx.mounted) return;
              setSheetState(() => saving = false);

              if (saveResult.status == BiometricsSaveStatus.conflict) {
                ScaffoldMessenger.of(context).showSnackBar(
                  CrystalSnackBar(
                    content: Text(
                      saveResult.message ??
                          'A newer biometrics version exists on the server. Please review before overwriting.',
                    ),
                    backgroundColor: AppTheme.error,
                  ),
                );
                return;
              }

              Navigator.of(ctx).pop();
              final Color snackColor;
              final String snackText;
              switch (saveResult.status) {
                case BiometricsSaveStatus.synced:
                  snackColor = AppTheme.success;
                  snackText =
                      saveResult.message ?? 'Profile & biometrics saved.';
                  break;
                case BiometricsSaveStatus.queuedOffline:
                  snackColor = AppTheme.warning;
                  snackText = saveResult.message ??
                      'Saved locally — pending sync when online.';
                  break;
                case BiometricsSaveStatus.failed:
                case BiometricsSaveStatus.conflict:
                  snackColor = AppTheme.error;
                  snackText =
                      saveResult.message ?? 'Could not update biometrics.';
                  break;
              }
              ScaffoldMessenger.of(context).showSnackBar(
                CrystalSnackBar(
                  content: Text(snackText),
                  backgroundColor: snackColor,
                ),
              );
            }

            Widget buildBiometricInputField(PhysicalBiometricFieldSpec spec) {
              final ctrl = bioControllers[spec.apiKey]!;
              final minDisp =
                  PhysicalUnitConverter.cmToDisplay(spec.minCm, activeUnit) ??
                      spec.minCm;
              final maxDisp =
                  PhysicalUnitConverter.cmToDisplay(spec.maxCm, activeUnit) ??
                      spec.maxCm;
              return TextField(
                key: Key('biometric_input_${spec.apiKey}'),
                controller: ctrl,
                focusNode: fieldFocusNodes[spec.apiKey],
                onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(ctx),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) {
                  if (fieldErrors.containsKey(spec.apiKey)) {
                    setSheetState(() => fieldErrors.remove(spec.apiKey));
                  }
                },
                decoration: CrystalModalSheet.inputDecoration(
                  labelText: '${spec.label} ($lenSuffix)',
                  hintText:
                      '${minDisp.toStringAsFixed(0)}–${maxDisp.toStringAsFixed(0)} $lenSuffix',
                  suffixText: lenSuffix,
                ).copyWith(
                  errorText: fieldErrors[spec.apiKey],
                ),
              );
            }

            return CrystalModalSheet(
              title: 'EDIT ATHLETE PROFILE',
              subtitle: 'Photo, Identity, Division & Biometrics',
              headerIcon: Icons.tune_rounded,
              secondaryActionLabel: 'Cancel',
              primaryActionLabel: 'Save Changes',
              primaryActionIcon: Icons.check_circle_outline_rounded,
              isPrimaryLoading: saving,
              onPrimaryAction: submitChanges,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. REAL ATHLETE PROFILE PHOTO EDITOR
                  Container(
                    key: const ValueKey<String>('edit_profile_photo_section'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: sheetTokens.recessedSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: sheetTokens.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Stack(
                              alignment: Alignment.center,
                              children: [
                                MythicFighterAvatar(
                                  key: const ValueKey<String>(
                                    'edit_profile_avatar_preview',
                                  ),
                                  imageUrl: currentAvatarUrl,
                                  initial: nameCtrl.text.trim().isNotEmpty
                                      ? nameCtrl.text.trim()
                                      : (profile['displayName']?.toString() ??
                                          'A'),
                                  size: 72,
                                  borderColor: sheetTokens.primaryAccent,
                                  borderWidth: 1.5,
                                ),
                                if (uploadingPhoto)
                                  Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black.withValues(alpha: 0.55),
                                    ),
                                    child: Center(
                                      child: SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.4,
                                          color: sheetTokens.primaryAccentLight,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'PROFILE PHOTO',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.9,
                                      color: sheetTokens.primaryAccent,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'JPEG, PNG, or WebP • up to 2 MB',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: sheetTokens.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        key: const ValueKey<String>(
                                          'edit_profile_photo_gallery_btn',
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 36),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          foregroundColor:
                                              sheetTokens.primaryAccentLight,
                                          side: BorderSide(
                                            color: sheetTokens.primaryAccent
                                                .withValues(alpha: 0.65),
                                          ),
                                        ),
                                        onPressed: uploadingPhoto
                                            ? null
                                            : () => pickAndUploadPhoto(
                                                  ImageSource.gallery,
                                                ),
                                        icon: const Icon(
                                          Icons.photo_library_outlined,
                                          size: 15,
                                        ),
                                        label: const Text(
                                          'Gallery',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        key: const ValueKey<String>(
                                          'edit_profile_photo_camera_btn',
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 36),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          foregroundColor:
                                              sheetTokens.textPrimary,
                                          side: BorderSide(
                                            color: sheetTokens.cardBorder,
                                          ),
                                        ),
                                        onPressed: uploadingPhoto
                                            ? null
                                            : () => pickAndUploadPhoto(
                                                  ImageSource.camera,
                                                ),
                                        icon: const Icon(
                                          Icons.camera_alt_outlined,
                                          size: 15,
                                        ),
                                        label: const Text(
                                          'Camera',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      if (currentAvatarUrl != null &&
                                          currentAvatarUrl!.isNotEmpty)
                                        TextButton.icon(
                                          key: const ValueKey<String>(
                                            'edit_profile_photo_remove_btn',
                                          ),
                                          style: TextButton.styleFrom(
                                            minimumSize: const Size(0, 36),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 6,
                                            ),
                                            foregroundColor:
                                                sheetTokens.combatCrimson,
                                          ),
                                          onPressed: uploadingPhoto
                                              ? null
                                              : removeCurrentPhoto,
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 15,
                                          ),
                                          label: const Text(
                                            'Remove',
                                            style: TextStyle(fontSize: 12),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (photoError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            photoError!,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: sheetTokens.combatCrimson,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ] else if (photoStatusMessage != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            photoStatusMessage!,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: sheetTokens.semanticEmerald,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'COMPETITOR IDENTITY & DIVISION',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                      color: sheetTokens.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    onTapOutside: (_) =>
                        CrystalModalSheet.unfocusActiveInput(ctx),
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 15,
                      color: sheetTokens.textPrimary,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Display Name',
                      prefixIcon: Icons.badge_outlined,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: TextField(
                          controller: cityCtrl,
                          onTapOutside: (_) =>
                              CrystalModalSheet.unfocusActiveInput(ctx),
                          onChanged: (v) {
                            selectedCity = v.trim();
                            if (selectedCity.isNotEmpty) {
                              resolvedAddress =
                                  '$selectedCity, $selectedProvince';
                            }
                          },
                          style: TextStyle(
                            fontFamily: AppTheme.fontBody,
                            fontSize: 14,
                            color: sheetTokens.textPrimary,
                          ),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'City',
                            prefixIcon: Icons.location_city_outlined,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 5,
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedProvince,
                          isExpanded: true,
                          dropdownColor: sheetTokens.modalSurface,
                          onTap: () =>
                              CrystalModalSheet.unfocusActiveInput(ctx),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'Province / Region',
                          ),
                          items: provinces
                              .map(
                                (p) => DropdownMenuItem(
                                  value: p,
                                  child: Text(
                                    p,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            CrystalModalSheet.unfocusActiveInput(ctx);
                            if (v != null) {
                              setSheetState(() {
                                selectedProvince = v;
                                if (selectedCity.trim().isNotEmpty) {
                                  resolvedAddress =
                                      '${selectedCity.trim()}, $selectedProvince';
                                }
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedArm,
                    isExpanded: true,
                    dropdownColor: sheetTokens.modalSurface,
                    onTap: () => CrystalModalSheet.unfocusActiveInput(ctx),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Dominant Arm',
                    ),
                    items: arms
                        .map(
                          (a) => DropdownMenuItem(
                                  value: a,
                                  child: Text(
                                    ArmSphereFormatters.formatArmLabel(a),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            CrystalModalSheet.unfocusActiveInput(ctx);
                            if (v != null) {
                              setSheetState(() => selectedArm = v);
                            }
                          },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    key: biometricsSectionKey,
                    children: [
                      Expanded(
                        child: Text(
                          'SCALE & ANTHROPOMETRIC BIOMETRICS',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: sheetTokens.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Wrap instead of Row: the two unit chips overflow narrow
                  // sheet widths (297px at 412dp test font) when forced onto
                  // one line.
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      const Text(
                        'Input Units:',
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 11.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('Metric (cm / kg)'),
                        selected: activeUnit == MeasurementUnitSystem.metric,
                        onSelected: (_) => switchEditorUnits(
                          MeasurementUnitSystem.metric,
                          setSheetState,
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('Imperial (in / lbs)'),
                        selected: activeUnit == MeasurementUnitSystem.imperial,
                        onSelected: (_) => switchEditorUnits(
                          MeasurementUnitSystem.imperial,
                          setSheetState,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    currentBioRecord.isOfficiallyVerified
                        ? 'Note: Your tape measurements are currently Officially Verified. Saving self-reported changes will mark updated measurements as Self-Reported until re-verified by an official.'
                        : 'All measurements are stored canonically in cm/kg. Leave any unmeasured field blank to preserve its unset state.',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 11.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: weightCtrl,
                          focusNode: fieldFocusNodes['weight'],
                          onTapOutside: (_) =>
                              CrystalModalSheet.unfocusActiveInput(ctx),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (val) {
                            if (fieldErrors.containsKey('weight')) {
                              setSheetState(() => fieldErrors.remove('weight'));
                            }
                          },
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'Body Weight ($wtSuffix)',
                            suffixText: wtSuffix,
                          ).copyWith(errorText: fieldErrors['weight']),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: heightCtrl,
                          focusNode: fieldFocusNodes['height'],
                          onTapOutside: (_) =>
                              CrystalModalSheet.unfocusActiveInput(ctx),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) {
                            if (fieldErrors.containsKey('height')) {
                              setSheetState(() => fieldErrors.remove('height'));
                            }
                          },
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'Standing Height ($lenSuffix)',
                            suffixText: lenSuffix,
                          ).copyWith(errorText: fieldErrors['height']),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reachCtrl,
                    focusNode: fieldFocusNodes['reach'],
                    onTapOutside: (_) =>
                        CrystalModalSheet.unfocusActiveInput(ctx),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) {
                      if (fieldErrors.containsKey('reach')) {
                        setSheetState(() => fieldErrors.remove('reach'));
                      }
                    },
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Standing Arm Reach ($lenSuffix)',
                      suffixText: lenSuffix,
                    ).copyWith(errorText: fieldErrors['reach']),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'TALE OF THE TAPE — 6 ANTHROPOMETRIC MEASUREMENTS',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: AppTheme.goldPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Row 1: Forearm Circumference & Bicep Circumference
                  Row(
                    children: [
                      Expanded(
                        child: buildBiometricInputField(
                          kPhysicalBiometricSpecs[0], // Forearm Circumference
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: buildBiometricInputField(
                          kPhysicalBiometricSpecs[1], // Bicep Circumference
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Row 2: Hand Length & Hand Width (distinct fields!)
                  Row(
                    children: [
                      Expanded(
                        child: buildBiometricInputField(
                          kPhysicalBiometricSpecs[2], // Hand Length
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: buildBiometricInputField(
                          kPhysicalBiometricSpecs[3], // Hand Width
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Row 3: Palm Length & Arm Span
                  Row(
                    children: [
                      Expanded(
                        child: buildBiometricInputField(
                          kPhysicalBiometricSpecs[4], // Palm Length
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: buildBiometricInputField(
                          kPhysicalBiometricSpecs[5], // Arm Span
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: bioCtrl,
                    maxLines: 2,
                    onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(ctx),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Athletic Bio',
                      hintText: 'Pulling style, titles, and federation background',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'HOME BASE & RADAR PRIVACY',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                      color: AppTheme.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ArmSphereLocationFieldCard(
                    title: 'Home Training Location',
                    subtitle:
                        'Pin your area for Radar discovery. Non-owners only ever see a ~1 km fuzzed pin.',
                    latitude: selectedLat,
                    longitude: selectedLng,
                    resolvedAddress: resolvedAddress,
                    onPickLocation: () async {
                      CrystalModalSheet.unfocusActiveInput(ctx);
                      final picked = await ArmSphereLocationPicker.show(
                        ctx,
                        title: 'Update Home Base',
                        initialLatitude: selectedLat,
                        initialLongitude: selectedLng,
                        initialLabel: resolvedAddress,
                      );
                      if (picked == null || !ctx.mounted) return;
                      setSheetState(() {
                        selectedLat = picked.latitude;
                        selectedLng = picked.longitude;
                        if (picked.city.trim().isNotEmpty) {
                          selectedCity = picked.city.trim();
                          cityCtrl.text = selectedCity;
                        }
                        final compactProv =
                            ArmSphereMapConfig.toCompactProvinceLabel(
                          ArmSphereMapConfig.normalizeProvince(
                            picked.province,
                            fallbackCity: picked.city,
                          ),
                        );
                        if (provinces.contains(compactProv)) {
                          selectedProvince = compactProv;
                        }
                        resolvedAddress = picked.formattedAddress;
                      });
                    },
                    onClear: () {
                      setSheetState(() {
                        selectedLat = null;
                        selectedLng = null;
                        resolvedAddress = selectedCity.trim().isNotEmpty
                            ? '$selectedCity, $selectedProvince'
                            : null;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedLocationVisibility,
                    isExpanded: true,
                    dropdownColor: sheetTokens.modalSurface,
                    onTap: () => CrystalModalSheet.unfocusActiveInput(ctx),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Radar Location Visibility',
                      prefixIcon: Icons.shield_outlined,
                    ),
                    items: locationModes
                        .map(
                          (mode) => DropdownMenuItem(
                            value: mode,
                            child: Text(
                              locationModeLabels[mode] ?? mode,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      CrystalModalSheet.unfocusActiveInput(ctx);
                      if (v != null) {
                        setSheetState(() => selectedLocationVisibility = v);
                      }
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      nameCtrl.dispose();
      cityCtrl.dispose();
      bioCtrl.dispose();
      weightCtrl.dispose();
      heightCtrl.dispose();
      reachCtrl.dispose();
      for (final c in bioControllers.values) {
        c.dispose();
      }
      for (final f in fieldFocusNodes.values) {
        f.dispose();
      }
    });
  }
}

/// Arm-Switch Interactive ELO Card (SIG-4 & SIG-3)
///
/// Implements:
/// - 3D Perspective Card Flip (240ms duration)
/// - Tabular monospace figures (zero jitter)
/// - Arm-specific ELO, division rank, and secondary arm status
/// - RepaintBoundary GPU isolation
class ArmSwitchEloCard extends StatefulWidget {
  final Map<String, dynamic> profileData;

  const ArmSwitchEloCard({super.key, required this.profileData});

  @override
  State<ArmSwitchEloCard> createState() => _ArmSwitchEloCardState();
}

class _ArmSwitchEloCardState extends State<ArmSwitchEloCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _flipController;
  bool _isRightArm = true;

  @override
  void initState() {
    super.initState();
    // Default to right arm or dominant arm
    final dominant =
        widget.profileData['armDominance']?.toString().toUpperCase() ??
            widget.profileData['dominantArm']?.toString().toUpperCase() ??
            'RIGHT';
    _isRightArm = !dominant.contains('LEFT');

    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
  }

  @override
  void dispose() {
    _flipController.dispose();
    super.dispose();
  }

  void _toggleArm(bool selectRight) {
    if (_isRightArm == selectRight) return;
    HapticFeedback.selectionClick();
    final reduced = ReducedMotion.isReduced(context);
    if (!reduced && !_flipController.isAnimating) {
      if (_flipController.isCompleted) {
        _flipController.reverse();
      } else {
        _flipController.forward();
      }
    } else if (reduced) {
      _flipController.value = selectRight ? 0.0 : 1.0;
    }

    setState(() {
      _isRightArm = selectRight;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profileData;
    int? parseIntSafe(dynamic raw) {
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      return int.tryParse(raw?.toString().trim() ?? '');
    }
    double? parseDoubleSafe(dynamic raw) {
      if (raw is double) return raw;
      if (raw is num) return raw.toDouble();
      return double.tryParse(raw?.toString().trim() ?? '');
    }
    final rightElo = parseIntSafe(p['rightArmElo']) ??
        parseIntSafe(p['eloRating']) ??
        1000;
    final leftElo = parseIntSafe(p['leftArmElo']) ??
        parseIntSafe(p['eloRating']) ??
        1000;
    final rawWeight = parseDoubleSafe(p['weight'] ?? p['weightKg']);
    final weightLabel = (rawWeight != null && rawWeight > 0)
        ? '${rawWeight.toStringAsFixed(1)} kg'
        : null;
    final division = p['division']?.toString() ?? 'Senior';

    final activeElo = _isRightArm ? rightElo : leftElo;
    final alternateElo = _isRightArm ? leftElo : rightElo;
    final activeArmLabel = _isRightArm ? 'RIGHT ARM' : 'LEFT ARM';
    final alternateArmLabel = _isRightArm ? 'LEFT ARM' : 'RIGHT ARM';
    final activeAccentColor =
        _isRightArm ? AppTheme.goldPrimary : AppTheme.info;

    return RepaintBoundary(
      child: ElevatedActionCard(
        padding: const EdgeInsets.all(18),
        borderColor: activeAccentColor.withValues(alpha: 0.35),
        watermark: ForgedWatermarkType.pinPadAndPeg,
        child: Column(
          children: [
            // Top Row: Division + Body Weight Chip + Tactical Arm Switch Pills
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration:
                        AppTheme.recessedObsidianWellDecoration(radius: 10),
                    child: Text(
                      weightLabel == null
                          ? division
                          : '$division • $weightLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ),
                // Arm Switch Selector (SIG-4)
                Container(
                  decoration: AppTheme.recessedObsidianWellDecoration(radius: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ArmSelectorTab(
                        label: 'RIGHT',
                        isSelected: _isRightArm,
                        activeColor: AppTheme.goldPrimary,
                        onTap: () => _toggleArm(true),
                      ),
                      _ArmSelectorTab(
                        label: 'LEFT',
                        isSelected: !_isRightArm,
                        activeColor: AppTheme.info,
                        onTap: () => _toggleArm(false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Active ELO Display with honest lateral Right/Left arm shift
            PronationAxisRoll(
              isRightArm: _isRightArm,
              child: _buildEloDisplayContent(
                activeElo,
                activeArmLabel,
                activeAccentColor,
              ),
            ),
            const SizedBox(height: 14),

            // 1px Hairline Structural Divider
            const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
            const SizedBox(height: 10),

            // Secondary Arm Fast-Affordance Strip
            TactilePressWrapper(
              onTap: () => _toggleArm(!_isRightArm),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.swap_horiz,
                          size: 15,
                          color:
                              _isRightArm ? AppTheme.info : AppTheme.goldPrimary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Switch to $alternateArmLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _isRightArm
                                  ? AppTheme.info
                                  : AppTheme.goldPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '$alternateElo pts',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textMuted,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEloDisplayContent(int elo, String armLabel, Color accentColor) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      decoration: AppTheme.recessedObsidianWellDecoration(
        radius: 14,
        borderColor: const Color(0x73D4AF5A),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: elo.toDouble()),
                duration: ReducedMotion.duration(
                  context,
                  const Duration(milliseconds: 280),
                ),
                curve: Curves.easeOutCubic,
                builder: (context, val, _) => Text(
                  '${val.round()}',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                    letterSpacing: -0.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Text(
                'ELO',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textMuted,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArmSelectorTab extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Color activeColor;
  final VoidCallback onTap;

  const _ArmSelectorTab({
    required this.label,
    required this.isSelected,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected
                ? activeColor.withValues(alpha: 0.65)
                : const Color(0x2EFFFFFF),
            width: isSelected ? 1.2 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? activeColor : AppTheme.textMuted,
          ),
        ),
      ),
    );
  }
}

class _SpecItem extends StatelessWidget {
  final String label;
  final String value;

  const _SpecItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppTheme.recessedObsidianWellDecoration(radius: 14),
      child: CrystalSlashWrapper.crossedCard(
        borderRadius: BorderRadius.circular(14),
        watermark: ForgedWatermarkType.caliperTicks,
        paintOpticalLens: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppTheme.textPrimary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppTheme.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkspaceTile extends StatelessWidget {
  final int rowIndex;
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool isDestructive;

  const _WorkspaceTile({
    super.key,
    this.rowIndex = 0,
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    return CrystalSlashWrapper.sequentialRow(
      rowIndex: rowIndex,
      accentColor: iconColor,
      borderRadius: BorderRadius.zero,
      paintOpticalLens: false,
      child: TactilePressWrapper(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDestructive
                        ? const Color(0x80E23B3B)
                        : const Color(0x38FFFFFF),
                    width: 1.0,
                  ),
                ),
                child: Icon(icon, size: 20, color: iconColor),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color:
                            isDestructive ? AppTheme.error : AppTheme.textPrimary,
                        shadows: AppTheme.crystalTextShadows,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: const TextStyle(
                            fontSize: 12, color: AppTheme.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: isDestructive
                    ? AppTheme.error.withValues(alpha: 0.6)
                    : AppTheme.textMuted,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Athlete Achievements Details Screen
class AthleteAchievementsScreen extends ConsumerWidget {
  final String? athleteId;

  const AthleteAchievementsScreen({super.key, this.athleteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targetId = (athleteId != null && athleteId!.trim().isNotEmpty)
        ? athleteId!.trim()
        : null;
    final profileAsync = targetId != null
        ? ref.watch(publicAthleteProfileProvider(targetId))
        : ref.watch(athleteProfileProvider);
    final athleteName = profileAsync.valueOrNull?['displayName']?.toString();

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      extendBodyBehindAppBar: false,
      appBar: AppBar(
        toolbarHeight: kCompactToolbarHeight,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const CrystalBackButton(),
        title: Text(
          athleteName != null && athleteName.isNotEmpty && targetId != null
              ? '$athleteName • Athletic Honors'
              : 'Athletic Honors',
          style: const TextStyle(
              fontFamily: 'Space Grotesk', fontWeight: FontWeight.w700),
        ),
        actions: const [CrystalHomeButton()],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.arena),
          ),
          SafeArea(
            top: false,
            bottom: false,
            child: CrystalVaporDissolve(
              bottomMargin: MediaQuery.paddingOf(context).bottom + 8.0,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  MediaQuery.paddingOf(context).bottom + 36,
                ),
                child: Column(
                  children: [
                    AchievementsSection(athleteData: profileAsync.valueOrNull),
                    const SizedBox(height: 24),
                    ElevatedActionCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.verified_outlined,
                                  size: 18, color: AppTheme.mythicGold),
                              SizedBox(width: 8),
                              Text(
                                'Certified Honors Verification',
                                style: TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Achievements in ArmSphere are conferred automatically based on certified tournament reports, referee scorepads, and official ELO rating recalculations. Medals are secured cryptographically using SHA-256 state hashing to prevent tampering.',
                            style: TextStyle(
                                height: 1.5,
                                fontSize: 13,
                                color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    ),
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

class _QuickCommandTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color accentColor;
  final ArmSphereThemeTokens tokens;
  final VoidCallback onTap;

  const _QuickCommandTile({
    super.key,
    required this.icon,
    required this.label,
    required this.accentColor,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TactilePressWrapper(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          gradient: tokens.cardGlassGradient,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: tokens.cardBorder,
            width: 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: accentColor.withValues(alpha: 0.34),
                ),
              ),
              child: Icon(
                icon,
                size: 18,
                color: accentColor,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                height: 1.15,
                color: tokens.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

