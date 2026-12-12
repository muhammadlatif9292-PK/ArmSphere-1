import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/config/map_config.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/armsphere_location_picker.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../../core/widgets/achievements_section.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/live_matches_provider.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/providers/rankings_provider.dart';
import '../../../core/providers/messaging_provider.dart';
import '../../../core/providers/social_provider.dart';
import '../../../core/providers/visual_preferences_provider.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/official_qr_pass_sheet.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/championship_name_marquee.dart';
import '../models/physical_biometrics.dart';
import '../widgets/next_competition_card.dart';
import '../../verification/models/verification_models.dart';
import '../../verification/providers/verification_provider.dart';
import '../../verification/widgets/verification_status_widgets.dart';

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
  int _intelDeckTab = 0; // 0: Recent Bouts, 1: Tournaments, 2: Global Top 3

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final profile = authState.userProfile ?? {};
    final rawName = profile['displayName'] ??
        profile['name'] ??
        profile['fullName'] ??
        profile['email']?.toString().split('@').first;
    final displayName =
        (rawName != null && rawName.toString().trim().isNotEmpty)
            ? rawName.toString().trim()
            : 'Athlete';
    final role = profile['role']?.toString().toUpperCase();
    const officialRoles = {
      'REFEREE',
      'PROVINCIAL_DIRECTOR',
      'NATIONAL_DIRECTOR',
      'SYSTEM_ADMIN'
    };
    final isOfficial = role != null && officialRoles.contains(role);
    final profileAsync = ref.watch(athleteProfileProvider);
    final p = profileAsync.value ?? profile;
    final myProfileId =
        profileAsync.value?['id']?.toString() ?? profile['id']?.toString();
    final matchesAsync = ref.watch(liveMatchesProvider);
    final tournamentsAsync = ref.watch(tournamentProvider);
    final myRegistrationsAsync = ref.watch(myRegistrationsProvider);
    final myTeamsAsync = ref.watch(myTeamsProvider);
    final conversationsAsync = ref.watch(conversationsProvider);
    final rankingsAsync = ref.watch(rankingsProvider);
    final trainingLogsAsync = myProfileId == null
        ? const AsyncValue<List<Map<String, dynamic>>>.data([])
        : ref.watch(trainingLogProvider(myProfileId));
    final prsAsync = myProfileId == null
        ? const AsyncValue<List<Map<String, dynamic>>>.data([])
        : ref.watch(trainingLogPRsProvider(myProfileId));

    final myTeams = myTeamsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final primaryTeamName = myTeams.isNotEmpty
        ? (myTeams.first['name']?.toString().trim() ?? '')
        : '';
    final conversations =
        conversationsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final bool hasUnreadMessages = conversations.any(
      (c) => ((c['unreadCount'] as num?)?.toInt() ?? 0) > 0,
    );

    // Resolved athlete telemetry metrics (truthful, no fabrication)
    final rawRank = p['rank']?.toString().trim();
    final hasRank = rawRank != null && rawRank.isNotEmpty;
    final rank = hasRank ? '#$rawRank' : 'Unranked';
    final rawDelta = p['rankDelta']?.toString().trim();
    final rankDelta =
        (rawDelta != null && rawDelta.isNotEmpty) ? '↑ $rawDelta' : null;

    final weightVal = p['weightKg'] ?? p['weight'];
    final weightKg = (weightVal is num) ? weightVal.toStringAsFixed(1) : null;

    final winRateVal = p['winRate'];
    final winRate = (winRateVal is num) ? winRateVal.toStringAsFixed(1) : null;

    final rawArm = p['armDominance']?.toString().trim() ??
        p['dominantArm']?.toString().trim();
    final dominantArm = (rawArm != null && rawArm.isNotEmpty) ? rawArm : null;

    final rawClub =
        p['club']?.toString().trim() ?? p['clubName']?.toString().trim();
    final clubName = primaryTeamName.isNotEmpty
        ? primaryTeamName
        : ((rawClub != null && rawClub.isNotEmpty)
            ? rawClub
            : 'No club registered');

    final rawCountry = p['country']?.toString().trim();
    final country =
        (rawCountry != null && rawCountry.isNotEmpty) ? rawCountry : null;

    final rawRightElo = (p['rightArmElo'] as num?)?.toInt() ??
        (p['eloRating'] as num?)?.toInt();
    final rawLeftElo =
        (p['leftArmElo'] as num?)?.toInt() ?? (p['eloRating'] as num?)?.toInt();
    final currentElo = _isRightArm ? rawRightElo : rawLeftElo;
    final eloDelta = (p['eloDelta'] as num?)?.toInt();
    // Other arm's rating, shown only from the arm-specific field (never from
    // the generic eloRating fallback, which would read as arm-specific).
    final specificRightElo = (p['rightArmElo'] as num?)?.toInt();
    final specificLeftElo = (p['leftArmElo'] as num?)?.toInt();
    final otherArmElo = _isRightArm ? specificLeftElo : specificRightElo;
    final otherArmLabel = _isRightArm ? 'LEFT' : 'RIGHT';

    VisualPreferencesState visualPrefs;
    try {
      visualPrefs = ref.watch(visualPreferencesProvider);
    } catch (_) {
      visualPrefs = const VisualPreferencesState();
    }

    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap = insideRootShell
        ? (kFloatingDockTotalHeight - 34.0)
        : 0.0;

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-Screen Crystal-Clear Functional Arena Backdrop (Zero Blur, 100% Sharp)
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.arena),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                // ========================================================
                // TOP MINIMAL BRAND HEADER (FIXED ABOVE VAPOR SCROLL VIEWPORT)
                // ========================================================
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: _buildBrandHeader(
                    context,
                    profile,
                    displayName,
                    hasUnreadMessages: hasUnreadMessages,
                  ),
                ),
                Expanded(
                  child: CrystalVaporDissolve(
                    bottomMargin: bottomDockGap,
                    child: RefreshIndicator(
                      color: AppTheme.crimson,
                      backgroundColor: AppTheme.cardSurface,
                      onRefresh: () async {
                        HapticFeedback.mediumImpact();
                        ref.invalidate(athleteProfileProvider);
                        ref.invalidate(liveMatchesProvider);
                        ref.invalidate(tournamentProvider);
                        ref.invalidate(myRegistrationsProvider);
                        ref.invalidate(myTeamsProvider);
                        ref.invalidate(conversationsProvider);
                        ref.invalidate(rankingsProvider);
                        if (myProfileId != null) {
                          ref.invalidate(trainingLogProvider(myProfileId));
                          ref.invalidate(trainingLogPRsProvider(myProfileId));
                        }
                      },
                      child: SingleChildScrollView(
                        key: const PageStorageKey<String>(
                            'athlete_dashboard_scroll_view'),
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 66),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
              // ========================================================
              // 1. IMMERSIVE ATHLETE CINEMATIC STAGE BANNER
              // ========================================================
              _buildAthleteCinematicBanner(
                context: context,
                displayName: displayName,
                rank: rank,
                rankDelta: rankDelta,
                hasRank: hasRank,
                weightKg: weightKg,
                winRate: winRate,
                dominantArm: dominantArm,
                clubName: clubName,
                country: country,
                currentElo: currentElo,
                eloDelta: eloDelta,
                isRightArm: _isRightArm,
                heroConfig: visualPrefs.resolveAthleteHeroConfig(
                  profileAvatarUrl: visualPrefs.customPortraitImage ??
                      (p['profilePhoto'] ??
                              p['avatarUrl'] ??
                              profile['avatarUrl'])
                          ?.toString(),
                ),
                avatarUrl: visualPrefs.customPortraitImage ??
                    (p['profilePhoto'] ??
                            p['avatarUrl'] ??
                            profile['avatarUrl'])
                        ?.toString(),
                cardBannerImage: visualPrefs.effectiveCardBannerImage,
                verificationStatus:
                    ref.watch(verificationStatusProvider).valueOrNull,
                profileMap: p.isNotEmpty ? p : profile,
                onVerificationTap: () {
                  HapticFeedback.selectionClick();
                  context.push('/verification');
                },
                hasTeamAffiliation: primaryTeamName.isNotEmpty,
                onTeamTap: () {
                  HapticFeedback.selectionClick();
                  context.push('/teams');
                },
                onQrTap: () => OfficialQrPassSheet.show(
                  context: context,
                  ref: ref,
                ),
              ),
              const SizedBox(height: AppTheme.space16),

              // ========================================================
              // 2. DUAL-ARM ELO & COMBAT READINESS TELEMETRY RAIL
              // ========================================================
              const Text(
                'COMPETITIVE STANDING',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w700,
                  fontSize: 10.5,
                  color: AppTheme.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              _buildCombatTelemetryDual(
                context: context,
                currentElo: currentElo,
                eloDelta: eloDelta,
                otherArmElo: otherArmElo,
                otherArmLabel: otherArmLabel,
                trainingLogsAsync: trainingLogsAsync,
                myProfileId: myProfileId,
              ),
              const SizedBox(height: AppTheme.space16),

              // ========================================================
              // 3. LIVE NEXT COMPETITION HUB (WIRED TO REGISTRATIONS & EVENTS)
              // ========================================================
              ArenaNextCompetitionCard(
                summary: resolveNextCompetitionSummary(
                  registrations: myRegistrationsAsync.valueOrNull ??
                      const <Map<String, dynamic>>[],
                  tournaments: tournamentsAsync.valueOrNull ??
                      const <Map<String, dynamic>>[],
                ),
              ),
              const SizedBox(height: AppTheme.space16),

              // ========================================================
              // 4. UNIFIED INTELLIGENCE DECK (RECENT BOUTS & RANKINGS)
              // ========================================================
              _buildIntelligenceDeck(
                context: context,
                matchesAsync: matchesAsync,
                rankingsAsync: rankingsAsync,
                myProfileId: myProfileId,
              ),
              const SizedBox(height: AppTheme.space24),

              // ========================================================
              // 6. PERSONAL RECORDS & LIFTS (TABULAR NUMBERS)
              // ========================================================
              prsAsync.maybeWhen(
                data: (prs) {
                  if (prs.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'PERSONAL RECORDS & LIFTS',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          letterSpacing: 0.8,
                          fontWeight: FontWeight.w700,
                          fontSize: 10.5,
                          color: AppTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final pr in prs)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: AppTheme.machinedTitaniumDecoration(
                                radius: 10,
                                borderColor: AppTheme.borderTitanium,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _prettyExercise(
                                        pr['exerciseType']?.toString()),
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontBody,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${(pr['weightKg'] as num?)?.toInt() ?? '—'} kg',
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.goldPrimary,
                                      fontFeatures: [
                                        FontFeature.tabularFigures()
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                    ],
                  );
                },
                orElse: () => const SizedBox.shrink(),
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
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    // 40x40 Team Crest Emblem framed in 1px #4DD4AF37 gold/titanium border
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: Colors.transparent,
                        border: Border.all(
                          color: const Color(0x73D4AF37),
                          width: 1.0,
                        ),
                        boxShadow: const [],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Image.asset(
                          ArmSphereAssets.teamCrestDefault,
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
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
                                color: AppTheme.textPure,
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
                    icon: Icons.notifications_none_rounded,
                    hasBadge: true,
                    tooltip: 'Notifications',
                    onTap: () {
                      HapticFeedback.selectionClick();
                      context.push('/notifications');
                    },
                  ),
                  const SizedBox(width: 6),
                  _buildGlassIconChip(
                    icon: Icons.search_rounded,
                    hasBadge: false,
                    tooltip: 'Discover & Search',
                    onTap: () {
                      HapticFeedback.selectionClick();
                      MainShellScope.goToMainTabByPath(context, '/discover');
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
    required IconData icon,
    required bool hasBadge,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    // 38x38px circular smoked-crystal pill (#99070A11 fill, 1px #26FFFFFF specular border)
    return Semantics(
      button: true,
      label: tooltip,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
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
                color: Colors.transparent,
                border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
                boxShadow: const [],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(icon, size: 18, color: AppTheme.textPrimary),
                  if (hasBadge)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.crimson,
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
  // Sanctioned Arena Environmental Anchor (Titanium Luxe Glass)
  // ---------------------------------------------------------------------------
  Widget _buildSanctionedArenaRadar(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final isStacked = textScale >= 1.45;

    final exploreButton = TactilePressWrapper(
      onTap: () {
        HapticFeedback.selectionClick();
        MainShellScope.goToMainTabByPath(context, '/tournaments');
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: AppTheme.machinedTitaniumDecoration(
          radius: 10,
          borderColor: AppTheme.borderTitanium,
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Explore',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w700,
                fontSize: 11,
                color: AppTheme.goldPrimary,
              ),
            ),
            SizedBox(width: 4),
            Icon(Icons.arrow_forward_ios, size: 9, color: AppTheme.goldPrimary),
          ],
        ),
      ),
    );

    return Container(
      // minHeight (not a fixed height) so the card grows with text scale
      // instead of overflowing at 1.4x.
      constraints: const BoxConstraints(minHeight: 96),
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0x38FFFFFF),
          width: 1.0,
        ),
        boxShadow: const [],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Dedicated Arena Radar artwork (`arena.home.radar_card` / 1920x820):
            // Dark text-safe zone on the left, spotlighted competition table on the right-center.
            Positioned.fill(
              child: ArmSphereImage(
                assetPath: ArmSphereAssets.resolveSemanticAsset(
                  ArmSphereAssets.semanticArenaHomeRadarCard,
                ),
                fit: BoxFit.cover,
                alignment: const Alignment(0.45, 0.0),
                fallbackAsset: ArmSphereAssets.heroArena,
                excludeFromSemantics: true,
              ),
            ),
            // Subtle pure-black legibility fade (x: 0.0 -> 0.55):
            // Protects left-side text while keeping the right 3D table subject 100% crystal-clear.
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: [0.0, 0.55, 1.0],
                    colors: [
                      Color(0x80000000),
                      Color(0x00000000),
                      Color(0x00000000),
                    ],
                  ),
                ),
              ),
            ),
            // Content overlay constrained to left 58% dark safe zone so the 3D spotlighted
            // table and jumbotron on the right remain completely visible.
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: isStacked ? 1.0 : 0.58,
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppTheme.goldPrimary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Flexible(
                            child: Text(
                              'SANCTIONED ARENA RADAR',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                letterSpacing: 0.8,
                                fontWeight: FontWeight.w700,
                                fontSize: 9.5,
                                color: AppTheme.goldPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Championship Arena Active',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPure,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: exploreButton,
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

  // ---------------------------------------------------------------------------
  // 1. Immersive Athlete Cinematic Stage Banner (profile.athlete.dashboard_hero)
  // ---------------------------------------------------------------------------
  Widget _buildAthleteCinematicBanner({
    required BuildContext context,
    required String displayName,
    required String rank,
    required String? rankDelta,
    required bool hasRank,
    required String? weightKg,
    required String? winRate,
    required String? dominantArm,
    required String clubName,
    required String? country,
    int? currentElo,
    int? eloDelta,
    bool isRightArm = true,
    AthleteHeroImageConfig? heroConfig,
    String? avatarUrl,
    String? cardBannerImage,
    VerificationStatusSummary? verificationStatus,
    Map<String, dynamic>? profileMap,
    VoidCallback? onVerificationTap,
    bool hasTeamAffiliation = false,
    VoidCallback? onTeamTap,
    VoidCallback? onQrTap,
  }) {
    final rankDigits = rank.replaceAll(RegExp(r'[^0-9]'), '');
    final rankInt = int.tryParse(rankDigits);
    final isPodium = hasRank && rankInt != null && rankInt >= 1 && rankInt <= 3;

    final effectiveConfig = heroConfig ??
        const VisualPreferencesState().resolveAthleteHeroConfig(
          profileAvatarUrl: avatarUrl,
          cardBannerOverride: cardBannerImage ??
              ArmSphereAssets.semanticProfileAthleteDashboardHero,
        );

    final bannerSource = effectiveConfig.backgroundSource;
    final subjectSource = effectiveConfig.subjectSource;
    final hasPortraitSubject = effectiveConfig.mode ==
            AthleteHeroPresentationMode.portraitSubjectWithStage &&
        subjectSource != null &&
        subjectSource.isNotEmpty;

    return Container(
      key: const ValueKey('profile.athlete.dashboard_hero'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isPodium
              ? const Color(0x73D4AF37)
              : const Color(0x38FFFFFF),
          width: 1.0,
        ),
        boxShadow: const [],
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          // ===================================================================
          // LAYER 1 & 2: Full-Card Integrated Artwork + Adaptive Scrims
          // ===================================================================
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(19),
              child: IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1A. Continuous Full-Card Background Artwork at 100% Native Opacity
                    // Resolved via semantic ID `profile.athlete.dashboard_hero`
                    bannerSource.startsWith('assets/')
                        ? ArmSphereImage(
                            assetPath: bannerSource,
                            fit: effectiveConfig.backgroundFit,
                            alignment: effectiveConfig.backgroundAlignment,
                            fallbackAsset:
                                ArmSphereAssets.heroAthleteDashboard,
                            semanticLabel: hasPortraitSubject
                                ? null
                                : 'Athlete Hero Artwork: $displayName',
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
                                : 'Athlete Hero Artwork: $displayName',
                            excludeFromSemantics: hasPortraitSubject,
                          ),

                    // 1B. Portrait / Square Athlete Subject Stage (when a distinct
                    // portrait or square athlete photo is supplied). Never stretches
                    // the portrait across the 16:9 card; instead blends its right
                    // and bottom edges naturally into the atmospheric stage.
                    if (hasPortraitSubject)
                      Align(
                        alignment: Alignment.topLeft,
                        child: FractionallySizedBox(
                          widthFactor: 0.48,
                          heightFactor: 0.88,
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
                                  stops: [0.0, 0.72, 1.0],
                                ).createShader(bounds);
                              },
                              blendMode: BlendMode.dstIn,
                              child: subjectSource.startsWith('assets/')
                                  ? ArmSphereImage(
                                      assetPath: subjectSource,
                                      fit: effectiveConfig.subjectFit,
                                      alignment:
                                          effectiveConfig.subjectAlignment,
                                      fallbackAsset:
                                          ArmSphereAssets.defaultAvatar,
                                      semanticLabel:
                                          'Athlete Avatar: $displayName',
                                    )
                                  : ArmSphereImage(
                                      imageUrl: subjectSource,
                                      fit: effectiveConfig.subjectFit,
                                      alignment:
                                          effectiveConfig.subjectAlignment,
                                      fallbackAsset:
                                          ArmSphereAssets.defaultAvatar,
                                      semanticLabel:
                                          'Athlete Avatar: $displayName',
                                    ),
                            ),
                          ),
                        ),
                      ),

                    // 2A. Left-to-Right Directional Readability Scrim:
                    // Keeps the left athlete 3D subject zone (0%–45%) 100% crystal-clear with zero haze
                    // while anchoring the right-side 55% athlete dossier text with pure-black legibility fade.
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Color(0x00000000),
                            Color(0x00000000),
                            Color(0x80000000),
                            Color(0x99000000),
                          ],
                          stops: [0.0, 0.45, 0.56, 1.0],
                        ),
                      ),
                    ),

                    // 2B. Bottom-Third Vignette Scrim protecting the 4-stat performance ribbon
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x00000000),
                            Color(0x00000000),
                            Color(0x99000000),
                          ],
                          stops: [0.0, 0.65, 1.0],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Specular top hairline rim highlight
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0x00DAE2EB),
                    Color(0x48DAE2EB),
                    Color(0x00DAE2EB),
                  ],
                  stops: [0.0, 0.5, 1.0],
                ),
              ),
            ),
          ),

          // Background Rank Watermark (only if athlete has verified ranking)
          if (hasRank)
            Positioned(
              right: -4,
              bottom: -20,
              child: IgnorePointer(
                child: Text(
                  rank,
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
                // Gracefully rearrange when ultra-narrow or at extreme text scale
                // so the athlete's dossier never feels cramped.
                final isCompactStacked =
                    cardInnerWidth < 290.0 || textScale >= 1.65;
                final leftVisualStageWidth = (cardInnerWidth *
                        (textScale > 1.25 ? 0.36 : 0.45))
                    .clamp(96.0, 210.0);

                final credentialBadgesRow = Wrap(
                  alignment: WrapAlignment.start,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AthleteVerificationBadge.fromStatus(
                      key: const ValueKey('arena_hero_verification_badge'),
                      status: verificationStatus,
                      profileMap: profileMap,
                      isSelf: true,
                      compact: true,
                      onTap: onVerificationTap,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: ShapeDecoration(
                        color: Colors.transparent,
                        shape: BeveledRectangleBorder(
                          side: const BorderSide(
                            color: Color(0x73D4AF37),
                            width: 1.0,
                          ),
                          borderRadius: BorderRadius.circular(4.0),
                        ),
                      ),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.workspace_premium_rounded,
                                size: 12, color: AppTheme.goldPrimary),
                            SizedBox(width: 4),
                            Text(
                              'ARMSPHERE ATHLETE',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: AppTheme.goldPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (onQrTap != null)
                      Semantics(
                        button: true,
                        label: 'Open Official QR Pass',
                        child: GestureDetector(
                          onTap: onQrTap,
                          child: Container(
                            key: const ValueKey('arena_hero_qr_button'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.goldPrimary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: AppTheme.goldPrimary.withValues(alpha: 0.65),
                                width: 1.0,
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.qr_code_2_rounded,
                                  size: 13,
                                  color: AppTheme.goldPrimary,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'QR',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.6,
                                    color: AppTheme.goldPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );

                final dossierColumn = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 0. Credential Badges Row inside right 55% column (leaving left 45% silhouette 100% clear)
                    credentialBadgesRow,
                    const SizedBox(height: 8),

                    // 1. Athlete Name (Primary Hierarchy Anchor)
                    Text(
                      displayName,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                        color: AppTheme.textPure,
                        height: 1.10,
                        shadows: [
                          Shadow(
                            color: Color(0xCC000000),
                            blurRadius: 12,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),

                    // 2. Club / Team & Country Identity
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (country != null && country.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5.5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: Colors.transparent,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: const Color(0x26FFFFFF), width: 1.0),
                            ),
                            child: Text(
                              country,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10,
                                color: AppTheme.textPure,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        GestureDetector(
                          onTap: onTeamTap,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 4.0),
                                    child: Icon(
                                      hasTeamAffiliation
                                          ? Icons.groups_rounded
                                          : Icons.shield_outlined,
                                      size: 12,
                                      color: hasTeamAffiliation
                                          ? AppTheme.cyan
                                          : AppTheme.crimson.withValues(alpha: 0.9),
                                    ),
                                  ),
                                ),
                                TextSpan(
                                  text: clubName,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontBody,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                    color: hasTeamAffiliation
                                        ? AppTheme.cyan
                                        : AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // 3. Prominent Active-Arm ELO Rating Callout
                    _buildHeroEloCallout(
                      currentElo: currentElo,
                      eloDelta: eloDelta,
                      isRightArm: isRightArm,
                      isPodium: isPodium,
                    ),
                  ],
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Integrated Athlete Identity Composition (Tap -> Profile)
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
                                // Dedicated top visual breathing window on ultra-narrow
                                // or 2.0x text scale viewports so artwork and text
                                // never crowd one another.
                                const SizedBox(height: 52),
                                dossierColumn,
                              ],
                            )
                          : ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 138),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // Left 45% portion: Open visual stage letting the
                                  // athlete figure command presence in the card.
                                  SizedBox(
                                    width: leftVisualStageWidth,
                                    height: 138,
                                  ),
                                  const SizedBox(width: 8),
                                  // Right 55% portion: Structured Athlete Dossier
                                  Expanded(child: dossierColumn),
                                ],
                              ),
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Bottom 4-Stat Biometric & Performance Ribbon
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.only(top: 13),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Color(0x28D6DCE3), width: 1.0),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildBioStat('WORLD RANK', rank,
                                delta: rankDelta,
                                hasRank: hasRank,
                                isPodium: isPodium),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildBioStat('WEIGHT',
                                weightKg != null ? '$weightKg kg' : '--'),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildBioStat(
                                'WIN RATE', winRate != null ? '$winRate%' : '--',
                                isEmerald: winRate != null),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildBioStat(
                                'DISCIPLINE',
                                dominantArm != null
                                    ? _disciplineLabel(dominantArm)
                                    : '--'),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Prominent Active-Arm ELO Callout inside the right-hand athlete identity column.
  Widget _buildHeroEloCallout({
    required int? currentElo,
    required int? eloDelta,
    required bool isRightArm,
    required bool isPodium,
  }) {
    final armTag = isRightArm ? 'R-ARM RATING' : 'L-ARM RATING';
    final eloText = currentElo != null ? 'ELO $currentElo' : 'ELO UNRATED';
    final hasDelta = eloDelta != null && eloDelta != 0;
    final isPositive = (eloDelta ?? 0) > 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0x73D4AF37),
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
                  color: isPodium ? AppTheme.goldLight : AppTheme.goldPrimary,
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
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 8.0,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          eloText,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.2,
                            color: isPodium
                                ? AppTheme.goldLight
                                : AppTheme.textPure,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: hasDelta
                      ? (isPositive
                          ? const Color(0x6610B981)
                          : const Color(0x80E23B3B))
                      : const Color(0x73D4AF37),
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
                          color: isPositive ? AppTheme.emerald : AppTheme.crimson,
                        ),
                        Text(
                          '${isPositive ? '+' : ''}$eloDelta',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: isPositive
                                ? AppTheme.emerald
                                : AppTheme.crimson,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      currentElo != null ? 'ACTIVE' : 'PENDING',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: AppTheme.goldPrimary,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBioStat(String label, String value,
      {String? delta,
      bool isEmerald = false,
      bool hasRank = false,
      bool isPodium = false}) {
    final isRankStat = label == 'WORLD RANK';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 8.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: AppTheme.textMuted,
          ),
        ),
        const SizedBox(height: 3.5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: isEmerald
                      ? AppTheme.emerald
                      : (isRankStat && hasRank
                          ? (isPodium
                              ? AppTheme.goldLight
                              : AppTheme.textPrimary)
                          : AppTheme.textPrimary),
                  fontFeatures: const [FontFeature.tabularFigures()],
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
                        color: const Color(0x6610B981), width: 1.0),
                  ),
                  child: Text(
                    delta,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.emerald,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 2. Dual-Arm ELO & Combat Readiness Telemetry Rail
  // ---------------------------------------------------------------------------
  Widget _buildCombatTelemetryDual({
    required BuildContext context,
    required int? currentElo,
    required int? eloDelta,
    required AsyncValue<List<Map<String, dynamic>>> trainingLogsAsync,
    required String? myProfileId,
    int? otherArmElo,
    String otherArmLabel = 'LEFT',
  }) {
    void onRecoveryTap() {
      HapticFeedback.selectionClick();
      if (myProfileId != null) {
        context.push('/athlete/$myProfileId/training-log');
      } else {
        MainShellScope.goToMainTabByPath(context, '/athlete/profile');
      }
    }

    final String recoverySemanticsLabel = trainingLogsAsync.maybeWhen(
      data: (logs) {
        if (logs.isEmpty) {
          return 'Recovery data unavailable. Tap to log training.';
        }
        final latest = logs.first;
        final dateStr = latest['date'] ?? latest['createdAt'];
        final parsedDate = DateTime.tryParse(dateStr?.toString() ?? '');
        final daysAgo = parsedDate != null
            ? DateTime.now().difference(parsedDate).inDays
            : null;
        final sessionsCount = logs.length;
        final lastActivity = daysAgo == null
            ? 'Activity tracked.'
            : (daysAgo == 0 ? 'Today.' : '${daysAgo}d ago.');
        return 'Recovery status: $sessionsCount Logged. Last activity: $lastActivity Tap to view training log.';
      },
      orElse: () => 'Recovery data unavailable. Tap to log training.',
    );

    // IntrinsicHeight + stretch keeps both cards the same height now that the
    // arm selector lives inside the ELO card.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Dynamic ELO Card (1.2fr)
          Expanded(
            flex: 6,
            child: Container(
              decoration: AppTheme.machinedTitaniumDecoration(
                radius: 18,
                borderColor: AppTheme.borderTitanium,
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
                      const Text(
                        'DYNAMIC ELO',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: AppTheme.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Arm selector inside recessed obsidian well
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: AppTheme.recessedObsidianWellDecoration(radius: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildArmPill(
                              'RIGHT', 'Right arm', _isRightArm, () {
                            if (!_isRightArm) {
                              HapticFeedback.selectionClick();
                              setState(() => _isRightArm = true);
                              ref.read(rankingsArmProvider.notifier).state =
                                  'RIGHT';
                            }
                          }),
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: _buildArmPill('LEFT', 'Left arm', !_isRightArm,
                              () {
                            if (_isRightArm) {
                              HapticFeedback.selectionClick();
                              setState(() => _isRightArm = false);
                              ref.read(rankingsArmProvider.notifier).state =
                                  'LEFT';
                            }
                          }),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Wrap (not Row) so the delta badge drops below the rating at
                  // very large text scales instead of overflowing.
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: Offset(0, _isRightArm ? -0.18 : 0.18),
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: animation,
                                  curve: Curves.easeOutCubic,
                                ),
                              ),
                              child: child,
                            ),
                          ),
                          child: Text(
                            currentElo != null ? '$currentElo' : '--',
                            key: ValueKey<String>(
                              'elo_${_isRightArm ? 'R' : 'L'}_${currentElo ?? 'none'}',
                            ),
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 29,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.6,
                              color: AppTheme.textPure,
                              height: 1.0,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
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
                                      ? const Color(0x6610B981)
                                      : const Color(0x80E23B3B),
                                  width: 1.0,
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            // Icon (not a "▲" text glyph): renders identically
                            // on every device font.
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  eloDelta >= 0
                                      ? Icons.arrow_drop_up_rounded
                                      : Icons.arrow_drop_down_rounded,
                                  size: 14,
                                  color: eloDelta >= 0
                                      ? AppTheme.emerald
                                      : AppTheme.crimson,
                                ),
                                Text(
                                  '${eloDelta >= 0 ? '+' : ''}$eloDelta',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: eloDelta >= 0
                                        ? AppTheme.emerald
                                        : AppTheme.crimson,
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
                                side: const BorderSide(
                                    color: Color(0x26FFFFFF), width: 1.0),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            child: const Text(
                              'PROVISIONAL',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // The former cyan "sparkline" was a hard-coded rising curve
                  // with no data behind it (it showed an upward trend for every
                  // athlete). Replaced with the other arm's real rating.
                  if (otherArmElo != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.only(top: 8),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Color(0x1AFFFFFF), width: 1.0),
                        ),
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: otherArmLabel,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: AppTheme.textMuted,
                              ),
                            ),
                            TextSpan(
                              text: '  $otherArmElo',
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textSecondary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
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

          // Truthful Readiness / Training Recovery Card (0.8fr)
          Expanded(
            flex: 4,
            child: Semantics(
              container: true,
              button: true,
              label: recoverySemanticsLabel,
              onTap: onRecoveryTap,
              excludeSemantics: true,
              child: GestureDetector(
                onTap: onRecoveryTap,
                child: Container(
                  decoration: AppTheme.machinedTitaniumDecoration(
                    radius: 18,
                    borderColor: AppTheme.borderTitanium,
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
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(
                              Icons.fitness_center_outlined,
                              size: 12,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: trainingLogsAsync.when(
                            loading: () => const SizedBox(
                              height: 44,
                              child: Center(
                                child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppTheme.goldPrimary),
                                ),
                              ),
                            ),
                            error: (_, __) => _buildNeutralRecoveryView(),
                            data: (logs) {
                              if (logs.isEmpty) {
                                return _buildNeutralRecoveryView();
                              }
                              final latest = logs.first;
                              final dateStr =
                                  latest['date'] ?? latest['createdAt'];
                              final parsedDate =
                                  DateTime.tryParse(dateStr?.toString() ?? '');
                              final daysAgo = parsedDate != null
                                  ? DateTime.now().difference(parsedDate).inDays
                                  : null;
                              final sessionsCount = logs.length;
                              // At large text scales the ~50dp text column made
                              // "2 Logged" break mid-word ("Logge/d"); stack the
                              // icon above the text instead.
                              final stackRecovery =
                                  MediaQuery.textScalerOf(context).scale(12) /
                                          12 >=
                                      1.3;

                              return Flex(
                                direction: stackRecovery
                                    ? Axis.vertical
                                    : Axis.horizontal,
                                crossAxisAlignment: stackRecovery
                                    ? CrossAxisAlignment.start
                                    : CrossAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      color: Colors.transparent,
                                      border: Border.all(
                                          color: const Color(0x6610B981),
                                          width: 1.0),
                                    ),
                                    child: const Center(
                                      child: Icon(Icons.fitness_center,
                                          size: 18, color: AppTheme.emerald),
                                    ),
                                  ),
                                  const SizedBox(width: 8, height: 8),
                                  Flexible(
                                    fit: FlexFit.loose,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          '$sessionsCount Logged',
                                          style: const TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: AppTheme.textPure,
                                            height: 1.1,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          daysAgo != null
                                              ? (daysAgo == 0
                                                  ? 'Last: Today'
                                                  : 'Last: ${daysAgo}d ago')
                                              : 'Activity tracked',
                                          style: const TextStyle(
                                            fontSize: 9,
                                            color: AppTheme.textMuted,
                                            height: 1.1,
                                          ),
                                          maxLines: 2,
                                          softWrap: true,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            },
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

  Widget _buildNeutralRecoveryView() {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: Colors.transparent,
            border: Border.all(color: const Color(0x55D4AF37), width: 1.0),
          ),
          child: const Center(
            child: Icon(Icons.add, size: 18, color: AppTheme.goldPrimary),
          ),
        ),
        const SizedBox(width: 8),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '9 Armwrestling Lifts',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPure,
                  height: 1.1,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Log & track your 9 puller PRs',
                style: TextStyle(
                  fontSize: 9,
                  color: AppTheme.textMuted,
                  height: 1.1,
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

  Widget _buildArmPill(
      String label, String semanticsLabel, bool isActive, VoidCallback onTap) {
    // Active state mirrors the verified dock/deck standard: crimson tint +
    // crimson hairline, titanium-white label (cyan text is no longer used for
    // selection).
    return Semantics(
      button: true,
      selected: isActive,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 34),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: ShapeDecoration(
            color: Colors.transparent,
            shape: BeveledRectangleBorder(
              side: BorderSide(
                color: isActive
                    ? const Color(0x80E23B3B)
                    : const Color(0x2EFFFFFF),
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
                color: isActive ? AppTheme.textPrimary : AppTheme.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUpcomingSupermatchCard({
    required BuildContext context,
    required AsyncValue<List<Map<String, dynamic>>> matchesAsync,
    required String athleteName,
    required int? athleteElo,
  }) {
    return matchesAsync.when(
      loading: () => Container(
        height: 100,
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        ),
        child: const Center(
          child: CircularProgressIndicator(
              color: AppTheme.crimson, strokeWidth: 2),
        ),
      ),
      error: (_, __) => _buildNoUpcomingBoutsCard(context),
      data: (matches) {
        final upcomingMatches = matches.where((m) {
          final s = m['status']?.toString().toUpperCase() ?? '';
          return s == 'IN_PROGRESS' ||
              s == 'CALLED' ||
              s == 'READY' ||
              s == 'SCHEDULED';
        }).toList();

        if (upcomingMatches.isEmpty) {
          return _buildNoUpcomingBoutsCard(context);
        }

        final match = upcomingMatches.first;
        final aName = match['athleteAName']?.toString() ?? athleteName;
        final bName = match['athleteBName']?.toString() ?? 'Opponent';
        final statusKey =
            (match['status']?.toString() ?? 'SCHEDULED').toUpperCase();
        final statusText = statusKey.replaceAll('_', ' ');

        // The headline reflects the real status instead of claiming "LIVE" for
        // a scheduled bout. Only in-progress / called bouts get the crimson
        // live treatment.
        final bool isHot = statusKey == 'IN_PROGRESS' || statusKey == 'CALLED';
        final String headline = switch (statusKey) {
          'IN_PROGRESS' => 'LIVE NOW',
          'CALLED' => 'CALLED TO TABLE',
          'READY' => 'READY',
          _ => 'UPCOMING BOUT',
        };
        final Color headlineColor =
            isHot ? AppTheme.crimson : AppTheme.textSecondary;

        // Table / tournament line: real values only. No fabricated "Table 1"
        // default, and no doubled "Table Table 1" when the value already says
        // "Table".
        String? tableLabel(Object? raw) {
          final text = raw?.toString().trim() ?? '';
          final number = text
              .replaceFirst(RegExp(r'^table\s*', caseSensitive: false), '')
              .trim();
          return number.isEmpty ? null : 'Table $number';
        }

        final table = tableLabel(match['tableNumber'] ?? match['tableName']);
        final tournamentRaw = match['tournamentName']?.toString().trim();
        final tournament = (tournamentRaw == null || tournamentRaw.isEmpty)
            ? null
            : tournamentRaw;
        final metaLine = [table, tournament].whereType<String>().join(' • ');

        void openBracket() {
          HapticFeedback.mediumImpact();
          MainShellScope.goToMainTabByPath(context, '/tournaments');
        }

        // Two fighter plates side by side; stacked at large text scales so
        // names stay fully readable instead of truncating.
        final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
        final stackFighters = textScale >= 1.3;

        Widget fighterPlate(String name, Color accent,
            {required bool alignEnd}) {
          final bar = Container(
            width: 3,
            height: 32,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(2),
            ),
          );
          final label = Expanded(
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: alignEnd ? TextAlign.end : TextAlign.start,
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPure,
                height: 1.15,
              ),
            ),
          );
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: ShapeDecoration(
              color: Colors.transparent,
              shape: BeveledRectangleBorder(
                side: const BorderSide(
                    color: Color(0x38FFFFFF), width: 1.0),
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            child: Row(
              children: alignEnd
                  ? [label, const SizedBox(width: 8), bar]
                  : [bar, const SizedBox(width: 8), label],
            ),
          );
        }

        final vsBadge = Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: ShapeDecoration(
            color: Colors.transparent,
            shape: BeveledRectangleBorder(
              side:
                  const BorderSide(color: Color(0x38FFFFFF), width: 1.0),
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          child: const Text(
            'VS',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              color: AppTheme.textPure,
            ),
          ),
        );

        final Widget fighters = stackFighters
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  fighterPlate(aName, AppTheme.crimson, alignEnd: false),
                  const SizedBox(height: 6),
                  Center(child: vsBadge),
                  const SizedBox(height: 6),
                  fighterPlate(bName, AppTheme.cyan, alignEnd: false),
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Red Corner (x: 0%–32% left safe zone)
                    Expanded(
                      flex: 32,
                      child: fighterPlate(aName, AppTheme.crimson,
                          alignEnd: false),
                    ),
                    // Center Spotlighted Supermatch Table Safe Zone (x: 32%–68% kept open)
                    Expanded(
                      flex: 36,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: vsBadge,
                      ),
                    ),
                    // Blue Corner (x: 68%–100% right safe zone)
                    Expanded(
                      flex: 32,
                      child: fighterPlate(bName, AppTheme.cyan, alignEnd: true),
                    ),
                  ],
                ),
              );

        return Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: const Color(0x80E23B3B), width: 1.0),
            boxShadow: const [],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Per-card internal fight-stage imagery (`m1_card_supermatch_vs.webp` at 100% opacity
              // with pure-black edge-only readability vignette keeping center x: 32%–68% crystal clear)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: IgnorePointer(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const ArmSphereImage(
                          assetPath: ArmSphereAssets.cardSupermatchVs,
                          fit: BoxFit.cover,
                          alignment: Alignment(0.0, 0.15),
                          fallbackAsset: ArmSphereAssets.cardSupermatchVs,
                          excludeFromSemantics: true,
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              stops: [0.0, 0.32, 0.50, 0.68, 1.0],
                              colors: [
                                Color(0x80000000),
                                Color(0x00000000),
                                Color(0x00000000),
                                Color(0x00000000),
                                Color(0x80000000),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Specular top rim: same lighting language as the athlete banner.
              const Positioned(
                top: -15,
                left: -3,
                right: -3,
                height: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0x00DAE2EB),
                        Color(0x40DAE2EB),
                        Color(0x00DAE2EB),
                      ],
                      stops: [0.0, 0.5, 1.0],
                    ),
                  ),
                ),
              ),
              // stretch + a full-width Wrap: without these the header chips
              // shrink-wrap and centre together instead of spreading to the
              // edges (confirmed in the Stage 2 baseline capture).
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isHot
                                    ? AppTheme.crimson
                                    : AppTheme.textMuted,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              headline,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: headlineColor,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: ShapeDecoration(
                            color: Colors.transparent,
                            shape: BeveledRectangleBorder(
                              side: const BorderSide(
                                  color: Color(0x38FFFFFF), width: 1.0),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          child: Text(
                            statusText,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPure,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  fighters,
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.only(top: 10),
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: Color(0x1AFFFFFF), width: 1.0),
                      ),
                    ),
                    child: Wrap(
                      alignment: metaLine.isEmpty
                          ? WrapAlignment.end
                          : WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (metaLine.isNotEmpty)
                          Text(
                            metaLine,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        Semantics(
                          button: true,
                          label: 'View bracket',
                          onTap: openBracket,
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: openBracket,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 36),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              decoration: ShapeDecoration(
                                color: Colors.transparent,
                                shape: BeveledRectangleBorder(
                                  side: const BorderSide(
                                      color: Color(0x80E23B3B), width: 1.2),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                              child: const Center(
                                widthFactor: 1.0,
                                child: Text(
                                  'VIEW BRACKET',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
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
      },
    );
  }

  Widget _buildNoUpcomingBoutsCard(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final isExtremeScale = textScale >= 1.5;

    return Container(
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ArmSphereImage(
                      assetPath: ArmSphereAssets.cardStandbyTable,
                      fit: BoxFit.cover,
                      alignment: Alignment.centerRight,
                      excludeFromSemantics: true,
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          stops: [0.0, 0.55, 1.0],
                          colors: [
                            Color(0x80000000),
                            Color(0x00000000),
                            Color(0x00000000),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Constrain label, heading, subtitle, and button to the left 58% dark obsidian safe zone
            // so the spotlighted 3D table and coiled strap on the right (x: 58%–100%) remain clear.
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: isExtremeScale ? 1.0 : 0.58,
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.start,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.calendar_today_outlined,
                                    size: 13, color: AppTheme.goldPrimary),
                                SizedBox(width: 5),
                                Text(
                                  'ARENA SCHEDULE',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: AppTheme.goldPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: Colors.transparent,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                  color: const Color(0x38FFFFFF), width: 1.0),
                            ),
                            child: const Text(
                              'STANDBY',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'No Upcoming Bouts',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPure,
                          letterSpacing: 0.2,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 12),
                      CrystalActionButton(
                        label: 'BROWSE TOURNAMENTS',
                        icon: Icons.emoji_events_outlined,
                        expand: true,
                        onPressed: () {
                          MainShellScope.goToMainTabByPath(
                              context, '/tournaments');
                        },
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

  // ---------------------------------------------------------------------------
  // 4. Unified Intelligence Deck (Functional, Truthful Tabs)
  // ---------------------------------------------------------------------------
  Widget _buildIntelligenceDeck({
    required BuildContext context,
    required AsyncValue<List<Map<String, dynamic>>> matchesAsync,
    required AsyncValue<List<Map<String, dynamic>>> rankingsAsync,
    required String? myProfileId,
  }) {
    return Container(
      decoration: AppTheme.machinedTitaniumDecoration(
        radius: 18,
        borderColor: AppTheme.borderTitanium,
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
              // Specular top rim: same lighting language as the banner and fight card.
              const Positioned(
                top: -16,
                left: -3,
                right: -3,
                height: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0x00DAE2EB),
                        Color(0x40DAE2EB),
                        Color(0x00DAE2EB),
                      ],
                      stops: [0.0, 0.5, 1.0],
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Deck Navigation Tabs (WO-04: 2 truthful tabs — Recent Bouts & Global Top 3)
                  IntelligenceDeckTabBar(
                    labels: const ['Recent Bouts', 'Global Top 3'],
                    selectedIndex: _intelDeckTab.clamp(0, 1),
                    onSelected: (index) {
                      HapticFeedback.selectionClick();
                      setState(() => _intelDeckTab = index);
                    },
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
                  const SizedBox(height: 8),

                  // Deck Tab Content
                  if (_intelDeckTab == 0) ...[
                    matchesAsync.when(
                      loading: () => const Center(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(
                              color: AppTheme.crimson, strokeWidth: 2),
                        ),
                      ),
                      error: (err, _) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text('Could not load bouts: $err',
                            style: const TextStyle(
                                color: AppTheme.textMuted, fontSize: 11)),
                      ),
                      data: (matches) {
                        if (matches.isEmpty) {
                          return Container(
                            width: double.infinity,
                            decoration:
                                AppTheme.recessedObsidianWellDecoration(radius: 14),
                            child: CrystalSlashWrapper.sequentialRow(
                              rowIndex: 0,
                              borderRadius: BorderRadius.circular(14),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                    vertical: 18, horizontal: 14),
                                child: Column(
                                  children: [
                                    Icon(Icons.sports_kabaddi_outlined,
                                        color: AppTheme.textMuted, size: 24),
                                    SizedBox(height: 6),
                                    Text('No verified bouts yet',
                                        style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontWeight: FontWeight.bold,
                                            color: AppTheme.textSecondary,
                                            fontSize: 12)),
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
                            const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
                          _buildDynamicIntelRow(recent[i], myProfileId),
                        ],
                      ],
                    );
                  },
                ),
              ] else ...[
                rankingsAsync.when(
                  loading: () => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(
                          color: AppTheme.cyan, strokeWidth: 2),
                    ),
                  ),
                  error: (err, _) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text('Could not load rankings: $err',
                        style: const TextStyle(
                            color: AppTheme.textMuted, fontSize: 11)),
                  ),
                  data: (rankings) {
                    final hasArmSpecificElo = rankings.any((r) =>
                        r.containsKey('rightArmElo') ||
                        r.containsKey('leftArmElo'));

                    final List<Map<String, dynamic>> armRankings;
                    if (hasArmSpecificElo) {
                      int resolveArmElo(Map<String, dynamic> r) {
                        final raw = _isRightArm
                            ? (r['rightArmElo'] ?? r['eloRating'] ?? r['points'])
                            : (r['leftArmElo'] ?? r['eloRating'] ?? r['points']);
                        if (raw is num) return raw.toInt();
                        return int.tryParse(raw?.toString() ?? '') ?? 0;
                      }

                      armRankings = rankings.map((r) {
                        final copy = Map<String, dynamic>.from(r);
                        final resolved = _isRightArm
                            ? (r['rightArmElo'] ?? r['eloRating'] ?? r['points'])
                            : (r['leftArmElo'] ?? r['eloRating'] ?? r['points']);
                        if (resolved != null) {
                          copy['eloRating'] = resolved;
                        }
                        return copy;
                      }).toList()
                        ..sort(
                            (a, b) => resolveArmElo(b).compareTo(resolveArmElo(a)));
                    } else {
                      armRankings = rankings;
                    }

                    final top3 = armRankings.take(3).toList();
                    if (top3.isEmpty) {
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            vertical: 18, horizontal: 14),
                        decoration:
                            AppTheme.recessedObsidianWellDecoration(radius: 14),
                        child: Column(
                          children: const [
                            Icon(Icons.leaderboard_outlined,
                                color: AppTheme.textMuted, size: 24),
                            SizedBox(height: 6),
                            Text('Rankings data unavailable',
                                style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.textSecondary,
                                    fontSize: 12)),
                          ],
                        ),
                      );
                    }
                    return Column(
                      children: [
                        for (int i = 0; i < top3.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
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
    final name =
        r['athleteName'] ?? r['displayName'] ?? r['fullName'] ?? 'Competitor';
    // Only real values are shown: no invented "Independent" club and no
    // "-- ELO" placeholder when the rating is missing.
    final clubRaw = (r['clubName'] ?? r['province'])?.toString().trim();
    final club = (clubRaw == null || clubRaw.isEmpty) ? null : clubRaw;
    final eloRaw = (r['eloRating'] ?? r['points'])?.toString().trim();
    final elo = (eloRaw == null || eloRaw.isEmpty) ? null : eloRaw;
    final Color badgeColor = position == 1
        ? AppTheme.goldPrimary
        : (position == 2 ? const Color(0xFF94A3B8) : const Color(0xFFB45309));
    final stackElo = MediaQuery.textScalerOf(context).scale(12) / 12 >= 1.3;

    Widget eloBlock(CrossAxisAlignment align) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: align,
          children: [
            Text(
              elo!,
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const Text(
              'ELO',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 8,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: AppTheme.textMuted,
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
                  color: badgeColor.withValues(alpha: 0.5), width: 1.0),
            ),
            child: Center(
              child: Text(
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
                ChampionshipNameMarquee(
                  name: name.toString(),
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                if (club != null) ...[
                  const SizedBox(height: 1),
                  Text(
                    club,
                    style:
                        const TextStyle(fontSize: 9, color: AppTheme.textMuted),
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
        ],
      ),
    );
    return Semantics(
      container: true,
      label: [
        'Rank $position',
        name.toString(),
        if (club != null) club,
        if (elo != null) '$elo Elo',
      ].join(', '),
      child: ExcludeSemantics(child: row),
    );
  }

  Widget _buildDynamicIntelRow(
      Map<String, dynamic> match, String? myProfileId) {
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
        ? AppTheme.emerald
        : (isLoss ? AppTheme.crimson : AppTheme.textMuted);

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
    // Decided bouts show how they ended; pending ones show their real status
    // (instead of a generic "MATCH" placeholder). Nothing is invented.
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
    return _buildIntelRowItem(
      symbol: symbol,
      accentColor: accentColor,
      title: 'vs $opponent',
      subtitle: subtitle,
      tag: tag,
      isTagPositive: (eloDelta ?? 0) >= 0,
      semanticsLabel: [
        '$outcome versus $opponent',
        if (tag != null) tag,
        if (subtitle.isNotEmpty) subtitle,
      ].join(', '),
    );
  }

  Widget _buildIntelRowItem({
    required String symbol,
    Color? accentColor,
    required String title,
    required String subtitle,
    String? tag,
    bool isTagPositive = true,
    String? semanticsLabel,
  }) {
    final effectiveAccent = accentColor ?? AppTheme.textMuted;
    // At large text sizes the right-hand ELO tag used to steal the width the
    // opponent name needs ("vs Denis Cypl..."): drop it under the subtitle.
    final stackTag = MediaQuery.textScalerOf(context).scale(12) / 12 >= 1.3;
    final Widget? tagText = tag == null
        ? null
        : Text(
            tag,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
              color: isTagPositive ? AppTheme.emerald : AppTheme.crimson,
              fontFeatures: const [FontFeature.tabularFigures()],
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
                  color: effectiveAccent.withValues(alpha: 0.45),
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
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 9,
                      color: AppTheme.textMuted,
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
        ],
      ),
    );
    if (semanticsLabel == null) return row;
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: ExcludeSemantics(child: row),
    );
  }

  // ---------------------------------------------------------------------------
  // 5. Quick Commands Grid
  // ---------------------------------------------------------------------------
  Widget _buildQuickCommandsGrid(
      BuildContext context, bool isOfficial, String? myProfileId) {
    // When text scaling is >= 1.35x, adapt to a deliberate single-column layout
    // so command labels have ample horizontal space without clipping or hyphenation.
    // At nominal text scales (< 1.35x), retain the 2-column tactical grid.
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final isSingleColumn = textScale >= 1.35;
    final crossAxisCount = isSingleColumn ? 1 : 2;
    // Remove the artificial 2.0x ceiling; height scales smoothly with content.
    final tileExtent = isSingleColumn
        ? (56.0 + 16.0 * (textScale - 1.0))
        : (68.0 + 22.0 * (textScale - 1.0));

    final authState = ref.watch(authProvider);
    final bool hasCertifiedRefereeRole = authState.verifiedRoles
            .any((r) => r.trim().toUpperCase() == 'REFEREE') ||
        (authState.userProfile?['role']?.toString().trim().toUpperCase() ==
            'REFEREE');

    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: tileExtent,
      ),
      children: [
        _ShortcutButton(
          rowIndex: 0,
          icon: Icons.emoji_events_outlined,
          label: 'Tournaments',
          color: AppTheme.goldPrimary,
          onTap: () {
            HapticFeedback.selectionClick();
            MainShellScope.goToMainTabByPath(context, '/tournaments');
          },
        ),
        _ShortcutButton(
          rowIndex: 1,
          icon: Icons.fitness_center,
          label: 'Training Log',
          color: AppTheme.emerald,
          onTap: () {
            HapticFeedback.selectionClick();
            if (myProfileId != null) {
              context.push('/athlete/$myProfileId/training-log');
            } else {
              MainShellScope.goToMainTabByPath(context, '/athlete/profile');
            }
          },
        ),
        _ShortcutButton(
          rowIndex: 2,
          icon: Icons.group_outlined,
          label: 'Clubs & Teams',
          color: AppTheme.cyan,
          onTap: () {
            HapticFeedback.selectionClick();
            context.push('/teams');
          },
        ),
        _ShortcutButton(
          rowIndex: 3,
          icon: Icons.inbox_outlined,
          label: 'Messages',
          color: AppTheme.textSecondary,
          onTap: () {
            HapticFeedback.selectionClick();
            context.push('/messages');
          },
        ),
        if (hasCertifiedRefereeRole)
          _ShortcutButton(
            rowIndex: 4,
            icon: Icons.swap_horiz_rounded,
            label: 'Switch to Referee Mode',
            color: AppTheme.goldPrimary,
            onTap: () async {
              HapticFeedback.selectionClick();
              try {
                await ref
                    .read(authProvider.notifier)
                    .switchActiveRole('REFEREE');
                if (context.mounted) {
                  context.go('/home');
                }
              } catch (_) {
                if (context.mounted) {
                  context.push('/settings/roles');
                }
              }
            },
          ),
      ],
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

  static String _disciplineLabel(String arm) {
    return _normalizeArmDiscipline(arm) ?? arm;
  }

  static String _prettyExercise(String? raw) {
    if (raw == null || raw.isEmpty) return 'Exercise';
    return raw
        .toLowerCase()
        .split('_')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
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

/// Helper Shortcut Button with ElevatedActionCard styling & Tactile Feedback
class _ShortcutButton extends StatelessWidget {
  final int rowIndex;
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ShortcutButton({
    this.rowIndex = 0,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedActionCard(
      onTap: onTap,
      slashVariant: CrystalSlashVariant.sequentialRow(rowIndex),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: color.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w700,
                fontSize: 12,
                color: AppTheme.textPrimary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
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
                border: Border.all(color: const Color(0x73D4AF37), width: 1.0),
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
                        ? const Color(0x73D4AF37)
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
    final mergedProfile = <String, dynamic>{
      ...authProfile,
      if (profileAsync.value != null) ...profileAsync.value!,
    };

    final displayName = (mergedProfile['displayName']?.toString().isNotEmpty == true)
        ? mergedProfile['displayName'].toString()
        : (authProfile['fullName']?.toString() ?? 'Athlete');
    final email = authProfile['email']?.toString() ?? mergedProfile['email']?.toString() ?? '';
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
        profileAsync.value?['id']?.toString() ?? authProfile['id']?.toString();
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

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: CrystalBackButton.maybeForInnerScreen(context),
        title: const Text(
          'Passport',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
            fontSize: 18,
          ),
        ),
        actions: [
          CrystalHeaderActionPill(
            label: 'QR Pass',
            icon: Icons.qr_code_2_rounded,
            accentColor: AppTheme.goldPrimary,
            onTap: () => OfficialQrPassSheet.show(context: context, ref: ref),
          ),
          if (myProfileId != null && myProfileId.isNotEmpty)
            CrystalIconPillButton(
              icon: Icons.edit_outlined,
              iconColor: AppTheme.goldPrimary,
              tooltip: 'Edit Profile & Biometrics',
              onPressed: () {
                HapticFeedback.selectionClick();
                _showEditProfileSheet(context, ref, mergedProfile, myProfileId);
              },
            ),
          CrystalIconPillButton(
            icon: Icons.settings_outlined,
            iconColor: AppTheme.textSecondary,
            tooltip: 'Settings',
            onPressed: () {
              HapticFeedback.selectionClick();
              context.push('/settings');
            },
          ),
          if (!MainShellScope.isInsideShell(context)) const CrystalHomeButton(),
          const SizedBox(width: 6),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.passport),
          ),
          SafeArea(
            bottom: false,
            child: CrystalVaporDissolve(
              bottomMargin: MainShellScope.isInsideShell(context)
                  ? (kFloatingDockTotalHeight - 34.0)
                  : 0.0,
              child: SingleChildScrollView(
                key: const PageStorageKey<String>('athlete_profile_scroll_view'),
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  MainShellScope.isInsideShell(context)
                      ? (66.0 + MediaQuery.paddingOf(context).bottom)
                      : kFloatingDockTotalHeight +
                          MediaQuery.paddingOf(context).bottom +
                          44,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
            // 1. Top Sanctuary & Trophy Hall Header (height: 300px) aligned with the overhead arch
            // and hanging 24k gold medals on m1_stage_passport_vault_9x16.webp so they crown the avatar
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 300),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 38),
                  // Circular Athlete Avatar (112x112) crowned by the overhead arch and hanging 24k gold medals
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFD4AF37), // #D4AF37 Championship Gold
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.65),
                          blurRadius: 20,
                          spreadRadius: 2,
                        ),
                        BoxShadow(
                          color: const Color(0xFF94A3B8).withValues(alpha: 0.22),
                          blurRadius: 10,
                          spreadRadius: 0.5,
                        ),
                      ],
                    ),
                    child: ArmSphereImage.avatar(
                      imageUrl: visualPrefs.customPortraitImage ??
                          (mergedProfile['profilePhoto'] ??
                                  mergedProfile['avatarUrl'])
                              ?.toString(),
                      initial: displayName,
                      size: 112,
                      fallbackAsset: ArmSphereAssets.avatarNeutralDark,
                      semanticLabel: 'Athlete Avatar for $displayName',
                    ),
                  ),
                  const SizedBox(height: 20),
                  // Athlete full name in 22sp bold white (maxLines: 2, centered, never truncated with ...)
                  Text(
                    displayName,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    softWrap: true,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w800,
                      fontSize: 22,
                      color: AppTheme.textPure,
                      height: 1.15,
                      shadows: [
                        Shadow(
                          color: Color(0xE6000000),
                          blurRadius: 12,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Role & location subtitle + compact SYSTEM ADMIN / CERTIFIED OFFICIAL pill badge in gold/crimson
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Text(
                        [
                          if (clubName != null && clubName.isNotEmpty) clubName,
                          if (location.isNotEmpty) location,
                          if ((clubName == null || clubName.isEmpty) &&
                              location.isEmpty)
                            (email.isEmpty ? 'Federation Member' : email),
                        ].join(' • '),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isOfficial
                                ? const Color(0x80E23B3B)
                                : const Color(0x73D4AF37),
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isOfficial
                                  ? Icons.verified_user_rounded
                                  : Icons.workspace_premium_rounded,
                              size: 12,
                              color: isOfficial
                                  ? AppTheme.crimson
                                  : AppTheme.goldPrimary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              ArmSphereFormatters.formatRoleLabel(role),
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: isOfficial
                                    ? AppTheme.crimson
                                    : AppTheme.goldPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _buildRadarPrivacyBadge(context, mergedProfile),
                      if (primaryTeamName.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            context.push('/teams');
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.cyan.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppTheme.cyan.withValues(alpha: 0.5),
                                width: 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.groups_rounded,
                                  size: 12,
                                  color: AppTheme.cyan,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  primaryTeamName,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.cyan,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatHonestAthleteVerificationLabel(
                      isOfficial: isOfficial,
                      verificationStatus:
                          ref.watch(verificationStatusProvider).valueOrNull,
                      weightClass: mergedProfile['weightClass']?.toString(),
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.goldPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Official Weigh-In QR Pass Hero Strip (accessible offline in 1 tap)
            ElevatedActionCard(
              key: const ValueKey('passport_official_qr_pass_strip'),
              borderColor: AppTheme.goldPrimary.withValues(alpha: 0.55),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              onTap: () => OfficialQrPassSheet.show(context: context, ref: ref),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppTheme.goldPrimary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: AppTheme.goldPrimary.withValues(alpha: 0.5),
                      ),
                    ),
                    child: const Icon(
                      Icons.qr_code_2_rounded,
                      color: AppTheme.goldPrimary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Official Weigh-In Pass',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPure,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Tap to present offline QR at venue gate & table',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.goldPrimary,
                    size: 20,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (!isOfficial) ...[
              const AthletePassportVerificationCard(),
              const SizedBox(height: 16),
            ],

            // 2. Competitive ELO Rating with Arm-Switch Flip (SIG-4 & SIG-3)
            const Text(
              'COMPETITIVE ELO RATING',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                fontSize: 11,
                color: AppTheme.textMuted,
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
                const Text(
                  'BIOMETRICS & SPECIFICATIONS',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    color: AppTheme.textMuted,
                  ),
                ),
                if (myProfileId != null && myProfileId.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _showEditProfileSheet(context, ref, mergedProfile, myProfileId);
                    },
                    child: const Text(
                      'EDIT METRICS',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.goldPrimary,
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
                onEditTap: myProfileId != null && myProfileId.isNotEmpty
                    ? () {
                        HapticFeedback.selectionClick();
                        _showEditProfileSheet(
                          context,
                          ref,
                          mergedProfile,
                          myProfileId,
                        );
                      }
                    : null,
              ),
              data: (p) => _buildBiometricsCard(
                context,
                ref,
                p,
                onEditTap: myProfileId != null && myProfileId.isNotEmpty
                    ? () {
                        HapticFeedback.selectionClick();
                        _showEditProfileSheet(context, ref, p, myProfileId);
                      }
                    : null,
              ),
            ),
            const SizedBox(height: 22),

            // 4b. Organization-Issued Referee Certifications (only real DB records)
            if (mergedProfile['refereeCertifications'] is List &&
                (mergedProfile['refereeCertifications'] as List).isNotEmpty) ...[
              const Text(
                'REFEREE CERTIFICATIONS',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  color: AppTheme.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              ...(mergedProfile['refereeCertifications'] as List)
                  .whereType<Map>()
                  .map((raw) {
                final cert = Map<String, dynamic>.from(raw);
                final level = (cert['certificationLevel'] ?? 'CERTIFIED OFFICIAL')
                    .toString();
                final issuer = (cert['issuingOrganizationName'] ??
                        cert['issuingBody'] ??
                        'ArmSphere Verified Organization')
                    .toString();
                final status = (cert['status'] ?? 'ACTIVE').toString().toUpperCase();
                final issuedAt = cert['issuedAt']?.toString();
                final issuedDate = (issuedAt != null && issuedAt.isNotEmpty && issuedAt != 'null')
                    ? issuedAt.split('T').first
                    : null;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ElevatedActionCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.verified_rounded,
                          color: AppTheme.goldPrimary,
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                level,
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                  color: AppTheme.textPure,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Issued by: $issuer',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.goldPrimary,
                                ),
                              ),
                              if (issuedDate != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  'Issued $issuedDate',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.textMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        StatusChip(
                          label: status,
                          color: status == 'ACTIVE' ? AppTheme.emerald : AppTheme.crimson,
                        ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 12),
            ],

            // 5. Account & Federation Workspaces
            const Text(
              'ACCOUNT & FEDERATION WORKSPACES',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                fontSize: 11,
                color: AppTheme.textMuted,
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
                      iconColor: AppTheme.emerald,
                      title: 'My Competitions',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/athlete/competitions');
                      },
                    ),
                    const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
                    _WorkspaceTile(
                      rowIndex: 1,
                      icon: Icons.radar_rounded,
                      iconColor: AppTheme.crimson,
                      title: 'My Radar & Beacons',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/radar?scope=mine');
                      },
                    ),
                    const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
                    _WorkspaceTile(
                      rowIndex: 1,
                      icon: Icons.fitness_center,
                      iconColor: AppTheme.goldPrimary,
                      title: 'Training Log & PRs',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push(myProfileId != null
                            ? '/athlete/$myProfileId/training-log'
                            : '/settings');
                      },
                    ),
                    const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
                    _WorkspaceTile(
                      rowIndex: 2,
                      icon: Icons.military_tech_outlined,
                      iconColor: AppTheme.goldPrimary,
                      title: 'Athletic Honors',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/athlete/achievements');
                      },
                    ),
                    const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
                    _WorkspaceTile(
                      rowIndex: 3,
                      icon: Icons.groups_outlined,
                      iconColor: AppTheme.cyan,
                      title: 'Teams & Clubs',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/teams');
                      },
                    ),
                    const Divider(height: 1, thickness: 1, color: Color(0x22FFFFFF)),
                    _WorkspaceTile(
                      rowIndex: 4,
                      icon: Icons.emoji_events_outlined,
                      iconColor: AppTheme.goldPrimary,
                      title: 'Championship Titles',
                      subtitle: null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        context.push('/championship/titles');
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRadarPrivacyBadge(
    BuildContext context,
    Map<String, dynamic> profile,
  ) {
    final mode =
        (profile['locationVisibility']?.toString() ?? 'AREA').toUpperCase();
    final IconData icon;
    final String label;
    final Color accent;
    if (mode == 'GHOST') {
      icon = Icons.visibility_off_rounded;
      label = 'GHOST MODE';
      accent = AppTheme.textMuted;
    } else if (mode == 'TRAVEL_ONLY') {
      icon = Icons.flight_takeoff_rounded;
      label = 'TRAVEL ONLY';
      accent = AppTheme.goldPrimary;
    } else {
      icon = Icons.radar_rounded;
      label = 'AREA RADAR';
      accent = AppTheme.cyan;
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
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: accent.withValues(alpha: 0.48),
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: accent),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.65,
                color: accent,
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
  }) {
    final unitSystem = ref.watch(measurementUnitProvider);
    final pendingSyncAsync = ref.watch(pendingBiometricsSyncProvider);
    final pendingItems = pendingSyncAsync.valueOrNull ?? const <Map<String, dynamic>>[];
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
        Row(
          children: [
            _buildUnitToggleChip(ref, unitSystem),
            const Spacer(),
            if (athleteId.isNotEmpty)
              TextButton.icon(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  _showBiometricsHistorySheet(context, ref, athleteId);
                },
                icon: const Icon(
                  Icons.history_rounded,
                  size: 14,
                  color: AppTheme.goldPrimary,
                ),
                label: const Text(
                  'TAPE HISTORY',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: AppTheme.goldPrimary,
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
          ],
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
                            final queueId = conflictItem['id']?.toString() ?? '';
                            await ref
                                .read(athleteProfileProvider.notifier)
                                .resolveBiometricsConflictKeepServer(queueId);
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
                            final queueId = conflictItem['id']?.toString() ?? '';
                            final rawPayload = conflictItem['payload'];
                            final localBio = rawPayload is Map
                                ? Map<String, dynamic>.from(rawPayload)
                                : <String, dynamic>{};
                            await ref
                                .read(athleteProfileProvider.notifier)
                                .resolveBiometricsConflictUseLocal(
                                  queueId: queueId,
                                  localBiometricsPayload: localBio,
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
                        final synced = await ref
                            .read(athleteProfileProvider.notifier)
                            .retryPendingBiometricsSync();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            CrystalSnackBar(
                              content: Text(
                                synced
                                    ? 'Pending biometrics synced with server.'
                                    : 'Still offline — measurements remain safely queued.',
                              ),
                              backgroundColor:
                                  synced ? AppTheme.success : AppTheme.warning,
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
            label: 'METRIC (cm / kg)',
            selected: currentUnit == MeasurementUnitSystem.metric,
            onTap: () {
              HapticFeedback.selectionClick();
              ref.read(measurementUnitProvider.notifier).state =
                  MeasurementUnitSystem.metric;
            },
          ),
          _buildUnitChipOption(
            label: 'IMPERIAL (in / lbs)',
            selected: currentUnit == MeasurementUnitSystem.imperial,
            onTap: () {
              HapticFeedback.selectionClick();
              ref.read(measurementUnitProvider.notifier).state =
                  MeasurementUnitSystem.imperial;
            },
          ),
        ],
      ),
    );
  }

  Widget _buildUnitChipOption({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.goldPrimary.withValues(alpha: 0.22)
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
            color: selected ? AppTheme.goldPrimary : AppTheme.textSecondary,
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
            final unitSystem = sheetRef.watch(measurementUnitProvider);
            final historyAsync =
                sheetRef.watch(biometricsHistoryProvider(athleteId));

            return CrystalModalSheet(
              title: 'BIOMETRIC MEASUREMENT HISTORY',
              subtitle:
                  'Audit trail of self-reported edits & official tape verifications',
              headerIcon: Icons.history_edu_rounded,
              secondaryActionLabel: 'Close',
              child: SizedBox(
                height: 360,
                child: historyAsync.when(
                  loading: () => const Center(
                    child: CircularProgressIndicator(
                      color: AppTheme.goldPrimary,
                    ),
                  ),
                  error: (err, _) => Center(
                    child: Text(
                      'Could not load measurement history: $err',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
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
                            apiKey: entry.fieldName,
                            label: entry.fieldName,
                            shortLabel: entry.fieldName.toUpperCase(),
                            minCm: 1,
                            maxCm: 300,
                            maxExpectedCm: 100,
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
                            entry.verificationStatus == 'OFFICIALLY_VERIFIED';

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
                                _fmtDate(entry.createdAt.toIso8601String()),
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
    String athleteId,
  ) async {
    final measurements = profile['measurements'] as Map<String, dynamic>?;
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

    String recommendDivisionForWeight(double weightKg) {
      if (weightKg <= 65) return '65kg';
      if (weightKg <= 75) return '75kg';
      if (weightKg <= 85) return '85kg';
      if (weightKg <= 95) return '95kg';
      if (weightKg <= 105) return '105kg';
      return '105kg+';
    }

    const weightClasses = ['65kg', '75kg', '85kg', '95kg', '105kg', '105kg+'];
    const weightClassLabels = <String, String>{
      '65kg': '65kg (≤ 65 kg)',
      '75kg': '75kg (≤ 75 kg)',
      '85kg': '85kg (≤ 85 kg)',
      '95kg': '95kg (≤ 95 kg)',
      '105kg': '105kg (≤ 105 kg)',
      '105kg+': '105kg+ (> 105 kg)',
    };

    String selectedWeightClass = profile['weightClass']?.toString() ?? '85kg';
    if (!weightClasses.contains(selectedWeightClass)) {
      selectedWeightClass = '85kg';
    }
    if (initialWeightKg != null && initialWeightKg > 0) {
      selectedWeightClass = recommendDivisionForWeight(initialWeightKg);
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
    String selectedProvince = profile['province']?.toString() ?? 'Punjab';
    double? selectedLat = (profile['latitude'] as num?)?.toDouble();
    double? selectedLng = (profile['longitude'] as num?)?.toDouble();
    String? resolvedAddress = selectedCity.trim().isNotEmpty
        ? '$selectedCity, $selectedProvince'
        : null;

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
                'weightClass': selectedWeightClass,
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
                case BiometricsSaveStatus.validationError:
                case BiometricsSaveStatus.error:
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
              title: 'EDIT PROFILE & BIOMETRICS',
              subtitle: 'Official Competitor Dossier & Scale Measurements',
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
                  const Text(
                    'COMPETITOR IDENTITY & DIVISION',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                      color: AppTheme.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    onTapOutside: (_) =>
                        CrystalModalSheet.unfocusActiveInput(ctx),
                    style: const TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 15,
                      color: AppTheme.textPrimary,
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
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedWeightClass,
                          isExpanded: true,
                          dropdownColor: const Color(0xF50E1525),
                          onTap: () =>
                              CrystalModalSheet.unfocusActiveInput(ctx),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'Competition Division',
                          ),
                          items: weightClasses
                              .map(
                                (wc) => DropdownMenuItem(
                                  value: wc,
                                  child: Text(
                                    weightClassLabels[wc] ?? wc,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            CrystalModalSheet.unfocusActiveInput(ctx);
                            if (v != null) {
                              setSheetState(() => selectedWeightClass = v);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 5,
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedArm,
                          isExpanded: true,
                          dropdownColor: const Color(0xF50E1525),
                          onTap: () =>
                              CrystalModalSheet.unfocusActiveInput(ctx),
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
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'SCALE & ANTHROPOMETRIC BIOMETRICS',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.goldPrimary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppTheme.goldPrimary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          'Bracket: $selectedWeightClass',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontMono,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.goldPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Text(
                        'Input Units:',
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 11.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('Metric (cm / kg)'),
                        selected: activeUnit == MeasurementUnitSystem.metric,
                        onSelected: (_) => switchEditorUnits(
                          MeasurementUnitSystem.metric,
                          setSheetState,
                        ),
                      ),
                      const SizedBox(width: 6),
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
                          onTapOutside: (_) =>
                              CrystalModalSheet.unfocusActiveInput(ctx),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (val) {
                            if (fieldErrors.containsKey('weight')) {
                              setSheetState(() => fieldErrors.remove('weight'));
                            }
                            final parsed = double.tryParse(val.trim());
                            final canonicalKg = parsed != null
                                ? PhysicalUnitConverter.inputToCanonicalKg(
                                    parsed,
                                    activeUnit,
                                  )
                                : null;
                            if (canonicalKg != null && canonicalKg > 0) {
                              final recommended =
                                  recommendDivisionForWeight(canonicalKg);
                              if (recommended != selectedWeightClass) {
                                setSheetState(
                                  () => selectedWeightClass = recommended,
                                );
                              }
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
                        }
                        selectedProvince = ArmSphereMapConfig.normalizeProvince(
                          picked.province,
                          fallbackCity: picked.city,
                        );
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
                    dropdownColor: const Color(0xF50E1525),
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
    );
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
  late Animation<double> _flipAnimation;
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

    _flipAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _flipController,
        curve: Curves.easeInOutCubic,
      ),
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
    if (_flipController.isAnimating) return;

    if (_flipController.isCompleted) {
      _flipController.reverse();
    } else {
      _flipController.forward();
    }

    setState(() {
      _isRightArm = selectRight;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profileData;
    final rightElo = (p['rightArmElo'] as num?)?.toInt() ??
        (p['eloRating'] as num?)?.toInt() ??
        1000;
    final leftElo = (p['leftArmElo'] as num?)?.toInt() ??
        (p['eloRating'] as num?)?.toInt() ??
        1000;
    final weightClass = p['weightClass']?.toString();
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
            // Top Row: Division Chip + Tactical Arm Switch Pills
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: AppTheme.recessedObsidianWellDecoration(radius: 10),
                  child: Text(
                    weightClass == null || weightClass.isEmpty
                        ? '$division • Open'
                        : '$division • $weightClass',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textSecondary,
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

            // Active ELO Display with 3D Flip Transform (SIG-4 & SIG-3)
            AnimatedBuilder(
              animation: _flipAnimation,
              builder: (context, child) {
                final angle = _flipAnimation.value * math.pi;
                // Avoid rendering reversed mirror text during flip
                final isUnder = angle > (math.pi / 2);

                return Transform(
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0015)
                    ..rotateY(angle),
                  alignment: Alignment.center,
                  child: isUnder
                      ? Transform(
                          transform: Matrix4.identity()..rotateY(math.pi),
                          alignment: Alignment.center,
                          child: _buildEloDisplayContent(
                            activeElo,
                            activeArmLabel,
                            activeAccentColor,
                          ),
                        )
                      : _buildEloDisplayContent(
                          activeElo,
                          activeArmLabel,
                          activeAccentColor,
                        ),
                );
              },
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
                  Row(
                    children: [
                      Icon(
                        Icons.swap_horiz,
                        size: 15,
                        color:
                            _isRightArm ? AppTheme.info : AppTheme.goldPrimary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Switch to $alternateArmLabel',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _isRightArm
                              ? AppTheme.info
                              : AppTheme.goldPrimary,
                        ),
                      ),
                    ],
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
        borderColor: const Color(0x73D4AF37),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$elo',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  color: accentColor,
                  letterSpacing: -0.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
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
    final athleteName = profileAsync.value?['displayName']?.toString();

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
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
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.paddingOf(context).top + kToolbarHeight + 12,
              16,
              MediaQuery.paddingOf(context).bottom + 36,
            ),
            child: Column(
              children: [
                AchievementsSection(athleteData: profileAsync.value),
                const SizedBox(height: 24),
                ElevatedActionCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.verified_outlined,
                              size: 18, color: AppTheme.goldPrimary),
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
        ],
      ),
    );
  }
}
