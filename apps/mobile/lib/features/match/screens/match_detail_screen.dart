import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/cache/mythic_swr_cache.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/motion/armsphere_motion.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/discover_provider.dart';
import '../../../core/providers/live_matches_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/services/sensory_feedback_service.dart';
import '../../../core/storage/hive_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/match_result_semantics.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/hold_to_peek_text.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_swr_banner.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../auth/providers/auth_provider.dart';
import '../../community/screens/video_player_modal.dart';
import '../../sharing/models/share_card_models.dart';
import '../../sharing/widgets/share_card_preview_sheet.dart';
import '../../sharing/widgets/shareable_official_result_card_widget.dart';
import '../models/match_dossier_models.dart';

class MatchDetailScreen extends ConsumerStatefulWidget {
  final String matchId;
  final Map<String, dynamic>? initialMatchData;

  const MatchDetailScreen({
    super.key,
    required this.matchId,
    this.initialMatchData,
  });

  @override
  ConsumerState<MatchDetailScreen> createState() => _MatchDetailScreenState();
}

class _MatchDetailScreenState extends ConsumerState<MatchDetailScreen> {
  bool _isActionLoading = false;
  String? _celebrationEvalKey;
  bool _allowEloReveal = false;
  final Set<String> _markedCelebrationKeys = <String>{};

  @override
  void didUpdateWidget(covariant MatchDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.matchId != widget.matchId) {
      _celebrationEvalKey = null;
      _allowEloReveal = false;
    }
  }

  Future<void> _refreshMatch() async {
    await ref
        .read(matchDetailProvider(widget.matchId).notifier)
        .refresh(forceRefresh: true);
    ref.invalidate(discoverFeedProvider);
    ref.invalidate(liveMatchesProvider);
  }

  String _formatDateTime(dynamic rawDate) {
    if (rawDate == null) return 'Official Federation Record';
    final parsed = DateTime.tryParse(rawDate.toString());
    if (parsed == null) return rawDate.toString();
    final local = parsed.toLocal();
    const months = <String>[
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
    final month = months[local.month - 1];
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$month ${local.day}, ${local.year} • $hour12:$minute $period';
  }

  bool _resolveAnimateEloReveal({
    required BuildContext context,
    required BoutDossierPresentation presentation,
    required String userScope,
  }) {
    final reducedMotion = ReducedMotion.isReduced(context);
    if (!presentation.isCelebrationEligibleBase || reducedMotion) {
      return false;
    }

    final evalKey = '$userScope::${widget.matchId}';
    if (_celebrationEvalKey == evalKey) {
      return _allowEloReveal;
    }

    HiveStorage? hive;
    try {
      hive = ref.read(hiveStorageProvider);
    } catch (_) {}

    final tracker = BoutCelebrationTracker(hiveStorage: hive);
    final shouldAnimate = tracker.shouldAnimateReveal(
      userScope: userScope,
      matchId: widget.matchId,
      presentation: presentation,
      reducedMotion: reducedMotion,
    );

    _celebrationEvalKey = evalKey;
    _allowEloReveal = shouldAnimate;

    if (shouldAnimate && !_markedCelebrationKeys.contains(evalKey)) {
      _markedCelebrationKeys.add(evalKey);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          SensoryFeedbackService.instance.triggerHaptic(
            HapticFeedbackType.heavy,
          );
        }
        tracker.markSeen(
          userScope: userScope,
          matchId: widget.matchId,
        );
      });
    }

    return shouldAnimate;
  }

  Future<void> _handleVerifyMatch(Map<String, dynamic> matchData) async {
    if (_isActionLoading) return;
    final tokens = ArmSphereThemeTokens.of(context);
    setState(() => _isActionLoading = true);
    try {
      await ref.read(matchRepositoryProvider).verifyMatch(widget.matchId);
      await ref
          .read(matchDetailProvider(widget.matchId).notifier)
          .refresh(forceRefresh: true);
      ref.invalidate(discoverFeedProvider);
      ref.invalidate(liveMatchesProvider);
      ref.invalidate(adminMatchesProvider);
      ref.invalidate(athleteProfileProvider);

      if (mounted) {
        SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.heavy);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Match officially verified and ELO ratings updated.',
            ),
            backgroundColor: tokens.semanticEmerald,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.toString().replaceAll('Exception: ', ''),
            ),
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isActionLoading = false);
      }
    }
  }

  Future<void> _showDisputeSheet(Map<String, dynamic> matchData) async {
    final tokens = ArmSphereThemeTokens.of(context);
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _DisputeReasonSheet(),
    );

    if (reason != null && reason.length >= 5) {
      setState(() => _isActionLoading = true);
      try {
        await ref.read(matchRepositoryProvider).disputeMatch(
              widget.matchId,
              reason,
            );
        await ref
            .read(matchDetailProvider(widget.matchId).notifier)
            .refresh(forceRefresh: true);
        ref.invalidate(discoverFeedProvider);
        ref.invalidate(liveMatchesProvider);
        ref.invalidate(adminMatchesProvider);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Official match dispute submitted for Federation review.',
              ),
              backgroundColor: tokens.primaryAccent,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceAll('Exception: ', '')),
              backgroundColor: tokens.combatCrimson,
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() => _isActionLoading = false);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final detailAsync = ref.watch(matchDetailProvider(widget.matchId));
    final swrMeta = ref.watch(matchDetailSwrMetaProvider(widget.matchId));
    final authState = ref.watch(authProvider);

    final activeRole = (authState.activeRole ??
            authState.userProfile?['role']?.toString() ??
            'ATHLETE')
        .toUpperCase();
    final allRoles = <String>{
      ...authState.verifiedRoles.map((r) => r.toUpperCase()),
      activeRole,
    };
    final canVerifyOrOfficiate = allRoles.any(
      (r) =>
          r == 'REFEREE' ||
          r == 'SYSTEM_ADMIN' ||
          r == 'NATIONAL_DIRECTOR' ||
          r == 'PROVINCIAL_DIRECTOR',
    );

    final userScope = MythicSwrStore.normalizeScope(
      (authState.userProfile?['id'] ?? authState.userProfile?['userId'])
          ?.toString(),
    );

    final Map<String, dynamic> matchData = <String, dynamic>{
      ...?widget.initialMatchData,
      ...(detailAsync.valueOrNull ?? const <String, dynamic>{}),
    };

    final isInitialLoading = detailAsync.isLoading && matchData.isEmpty;
    final hasFatalError = detailAsync.hasError && matchData.isEmpty;

    final shortRef = widget.matchId.length > 8
        ? widget.matchId.substring(0, 8).toUpperCase()
        : widget.matchId.toUpperCase();

    final BoutDossierPresentation? presentation =
        matchData.isNotEmpty ? resolveBoutDossierPresentation(matchData) : null;
    final ShareableOfficialResultCardData? resultCardData = matchData.isNotEmpty
        ? ShareableOfficialResultCardData.fromMatch(
            matchId: widget.matchId,
            matchData: matchData,
          )
        : null;
    final bool animateEloReveal = presentation != null &&
        _resolveAnimateEloReveal(
          context: context,
          presentation: presentation,
          userScope: userScope,
        );

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.taleOfTapeRift,
      enableEmberVignette: true,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(),
        title: 'OFFICIAL BOUT DOSSIER',
        subtitle: 'REF #$shortRef',
        actions: [
          if (resultCardData != null && resultCardData.canShareVerifiedResult)
            CrystalIconPillButton(
              key: const ValueKey<String>('bout_appbar_share_result_btn'),
              tooltip: 'Share Official Result Card',
              onPressed: () => _openShareOfficialResultSheet(resultCardData),
              icon: Icons.ios_share_rounded,
              iconColor: tokens.primaryAccent,
              borderColor: tokens.primaryAccent.withValues(alpha: 0.45),
            ),
          CrystalIconPillButton(
            tooltip: 'Refresh Bout Telemetry',
            onPressed: _refreshMatch,
            icon: Icons.refresh_rounded,
            iconColor: tokens.textPrimary,
            borderColor: tokens.cardBorder,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: isInitialLoading
          ? Center(
              child: CircularProgressIndicator(color: tokens.primaryAccent),
            )
          : hasFatalError
              ? _buildErrorState(detailAsync.error, tokens)
              : RefreshIndicator(
                  color: tokens.primaryAccent,
                  backgroundColor: tokens.modalSurface,
                  onRefresh: _refreshMatch,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                    children: [
                      if (swrMeta.isRefreshing || swrMeta.hasStaleError) ...[
                        MythicSwrStatusBanner(
                          meta: swrMeta,
                          onRetry: _refreshMatch,
                        ),
                        const SizedBox(height: 8),
                      ],
                      _buildEventOrSanctionBanner(matchData, tokens),
                      const SizedBox(height: 14),
                      _buildFaceOffHeroCard(
                        matchData,
                        presentation!,
                        tokens,
                        animateEloReveal: animateEloReveal,
                      ),
                      const SizedBox(height: 16),
                      _buildBoutMomentumBar(matchData, presentation, tokens),
                      if (presentation.showPinDominanceModule) ...[
                        const SizedBox(height: 16),
                        _buildPinDominanceCard(
                          matchData,
                          presentation,
                          tokens,
                        ),
                      ],
                      const SizedBox(height: 16),
                      _buildOfficialTelemetryGrid(matchData, tokens),
                      if ((matchData['evidenceUrl']?.toString() ?? '')
                          .trim()
                          .isNotEmpty) ...[
                        const SizedBox(height: 16),
                        _buildEvidenceVideoCard(matchData, tokens),
                      ],
                      const SizedBox(height: 18),
                      _buildConnectedActionsSection(
                        matchData,
                        tokens,
                        canVerifyOrOfficiate: canVerifyOrOfficiate,
                        resultCardData: resultCardData,
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildErrorState(Object? error, ArmSphereThemeTokens tokens) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: tokens.cardSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: tokens.combatCrimson.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: tokens.combatCrimson,
                size: 36,
              ),
              const SizedBox(height: 12),
              Text(
                'Unable to Load Match Dossier',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  color: tokens.textPure,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                error?.toString().replaceAll('Exception: ', '') ??
                    'The requested match record could not be retrieved.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTheme.fontBody,
                  color: tokens.textSecondary,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/home');
                      }
                    },
                    icon: const Icon(Icons.arrow_back_rounded, size: 16),
                    label: const Text('Back'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: tokens.textPure,
                      side: BorderSide(color: tokens.cardBorder),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _refreshMatch,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Retry'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent,
                      foregroundColor: tokens.canvas,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEventOrSanctionBanner(
    Map<String, dynamic> data,
    ArmSphereThemeTokens tokens,
  ) {
    final eventName =
        (data['eventName'] ?? data['tournamentName'])?.toString().trim();
    final eventId = data['eventId']?.toString().trim();
    final isEventMatch = data['isEventMatch'] == true ||
        (eventName != null && eventName.isNotEmpty);
    final round = data['round'];
    final tableName = data['tableName']?.toString().trim();
    final accentColor =
        isEventMatch ? tokens.primaryAccent : tokens.combatSteelBlue;

    return GestureDetector(
      onTap: isEventMatch && eventId != null && eventId.isNotEmpty
          ? () => context.push('/tournament/$eventId')
          : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[
              accentColor.withValues(alpha: 0.16),
              tokens.cardSurface,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: accentColor.withValues(alpha: 0.42),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isEventMatch
                    ? Icons.emoji_events_rounded
                    : Icons.verified_user_rounded,
                color: accentColor,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isEventMatch
                        ? 'OFFICIAL TOURNAMENT BOUT'
                        : 'SANCTIONED FEDERATION BOUT',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      color: accentColor,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  HoldToPeekText(
                    isEventMatch
                        ? ((eventName != null && eventName.isNotEmpty)
                            ? eventName
                            : 'Official Tournament Event')
                        : 'Sanctioned Open / Independent Match',
                    label: 'Event',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      color: tokens.textPure,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (isEventMatch &&
                      (round != null ||
                          (tableName != null && tableName.isNotEmpty))) ...[
                    const SizedBox(height: 2),
                    Text(
                      <String>[
                        if (round != null) 'Round $round',
                        if (tableName != null && tableName.isNotEmpty)
                          tableName,
                      ].join(' • '),
                      style: TextStyle(
                        fontFamily: AppTheme.fontBody,
                        color: tokens.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (isEventMatch && eventId != null && eventId.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: tokens.primaryAccent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'EVENT',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        color: tokens.primaryAccent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: tokens.primaryAccent,
                      size: 14,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFaceOffHeroCard(
    Map<String, dynamic> data,
    BoutDossierPresentation presentation,
    ArmSphereThemeTokens tokens, {
    required bool animateEloReveal,
  }) {
    final athleteAId =
        (data['athleteAId'] ?? data['challengerId'] ?? '').toString();
    final athleteBId =
        (data['athleteBId'] ?? data['opponentId'] ?? '').toString();

    final rawNameA =
        (data['athleteAName'] ?? data['challengerName'] ?? '').toString().trim();
    final rawNameB =
        (data['athleteBName'] ?? data['opponentName'] ?? '').toString().trim();
    final athleteAName = rawNameA.isNotEmpty ? rawNameA : 'Challenger';
    final athleteBName = rawNameB.isNotEmpty ? rawNameB : 'Opponent';

    final avatarA =
        (data['athleteAAvatar'] ?? data['challengerAvatar'])?.toString();
    final avatarB =
        (data['athleteBAvatar'] ?? data['opponentAvatar'])?.toString();

    final teamA = (data['athleteATeamName'] ??
            data['challengerTeamName'] ??
            data['athleteAClubName'])
        ?.toString()
        .trim();
    final teamB = (data['athleteBTeamName'] ??
            data['opponentTeamName'] ??
            data['athleteBClubName'])
        ?.toString()
        .trim();

    final weightA = (data['athleteAWeightClass'] ??
            data['challengerWeightClass'] ??
            data['weightClass'])
        ?.toString()
        .trim();
    final weightB = (data['athleteBWeightClass'] ??
            data['opponentWeightClass'] ??
            data['weightClass'])
        ?.toString()
        .trim();

    final semantics = presentation.semantics;
    final scoreA = semantics.parsedScoreA;
    final scoreB = semantics.parsedScoreB;

    final isAWinner = presentation.isAWinner;
    final isBWinner = presentation.isBWinner;

    final status = presentation.statusUpper;
    final arm = (data['arm'] ?? 'RIGHT').toString().toUpperCase();
    final division =
        (data['division'] ?? data['weightClass'] ?? weightA ?? weightB ?? 'Open')
            .toString();

    final eloA = data['challengerNewElo'] ?? data['challengerElo'];
    final eloB = data['opponentNewElo'] ?? data['opponentElo'];
    final deltaA = presentation.eloDeltaA;
    final deltaB = presentation.eloDeltaB;

    final verificationTier =
        (data['verificationTier'] ?? '').toString().trim().toUpperCase();
    final isPeer = data['isPeerUnverified'] == true ||
        verificationTier == 'PEER_UNVERIFIED' ||
        status == 'CONFIRMED_PEER' ||
        status == 'PENDING_OPPONENT_CONFIRMATION' ||
        status == 'COUNTER_PROPOSED';

    final Color statusColor;
    final String statusLabel;
    if (presentation.isArchived) {
      statusColor = tokens.textMuted;
      statusLabel = 'ARCHIVED • RECORD';
    } else if (isPeer) {
      switch (status) {
        case 'CONFIRMED_PEER':
          statusColor = tokens.combatSteelBlue;
          statusLabel = 'PEER • CONFIRMED';
          break;
        case 'COUNTER_PROPOSED':
          statusColor = tokens.semanticAmber;
          statusLabel = 'PEER • COUNTERED';
          break;
        case 'CANCELLED_OR_DECLINED':
          statusColor = tokens.textMuted;
          statusLabel = 'PEER • DECLINED';
          break;
        case 'EXPIRED':
          statusColor = tokens.textMuted;
          statusLabel = 'PEER • EXPIRED';
          break;
        default:
          statusColor = tokens.semanticAmber;
          statusLabel = 'PEER • PENDING';
      }
    } else {
      switch (status) {
        case 'VERIFIED':
        case 'COMPLETED':
          if (semantics.hasScoreConflict) {
            statusColor = tokens.semanticAmber;
            statusLabel = 'SCORE UNDER REVIEW';
          } else {
            statusColor = tokens.semanticEmerald;
            statusLabel = 'FINAL • VERIFIED';
          }
          break;
        case 'LIVE':
        case 'IN_PROGRESS':
          statusColor = tokens.combatCrimson;
          statusLabel = 'LIVE ON TABLE';
          break;
        case 'DISPUTED':
          statusColor = tokens.semanticAmber;
          statusLabel = 'UNDER DISPUTE';
          break;
        case 'VOID':
          statusColor = tokens.textMuted;
          statusLabel = 'VOIDED';
          break;
        case 'SCHEDULED':
          statusColor = tokens.combatSteelBlue;
          statusLabel = 'SCHEDULED';
          break;
        default:
          statusColor = tokens.semanticAmber;
          statusLabel = 'PENDING VERIFICATION';
      }
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isPeer
              ? tokens.combatSteelBlue.withValues(alpha: 0.45)
              : (presentation.canHighlightWinner
                  ? tokens.primaryAccent.withValues(alpha: 0.36)
                  : tokens.cardBorder),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: tokens.canvas.withValues(alpha: 0.52),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        children: [
          // Top Status & Arm / Weight Class Bar
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border:
                      Border.all(color: statusColor.withValues(alpha: 0.45)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        color: statusColor,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: tokens.primaryAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: tokens.primaryAccent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      ArmSphereFormatters.formatArmLabel(arm, uppercase: true),
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        color: tokens.primaryAccent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: tokens.cardBorder.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: tokens.cardBorder),
                    ),
                    child: Text(
                      division.toUpperCase(),
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        color: tokens.textSecondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (isPeer) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('bout_peer_banner'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: tokens.combatSteelBlue.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: tokens.combatSteelBlue.withValues(alpha: 0.38),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.handshake_outlined,
                    size: 14,
                    color: tokens.combatSteelBlue,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Peer-Confirmed • No Referee • Overall ELO Only',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),

          // Red Corner vs Scoreboard vs Blue Corner
          Builder(
            builder: (context) {
              final ringA = resolveAvatarRingState(
                isVerifiedAthlete: data['athleteAIsVerified'] == true ||
                    data['challengerIsVerified'] == true,
                isCertifiedReferee: data['athleteAIsCertifiedReferee'] == true ||
                    data['challengerIsCertifiedReferee'] == true,
                isRefereeOnlyOfficial:
                    data['athleteAIsRefereeOnlyOfficial'] == true ||
                        data['challengerIsRefereeOnlyOfficial'] == true,
              );
              final ringB = resolveAvatarRingState(
                isVerifiedAthlete: data['athleteBIsVerified'] == true ||
                    data['opponentIsVerified'] == true,
                isCertifiedReferee: data['athleteBIsCertifiedReferee'] == true ||
                    data['opponentIsCertifiedReferee'] == true,
                isRefereeOnlyOfficial:
                    data['athleteBIsRefereeOnlyOfficial'] == true ||
                        data['opponentIsRefereeOnlyOfficial'] == true,
              );
              return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildAthleteCornerColumn(
                  tokens: tokens,
                  athleteId: athleteAId,
                  name: athleteAName,
                  avatarUrl: avatarA,
                  teamName: teamA,
                  weightClass: weightA,
                  cornerLabel: 'RED CORNER',
                  cornerColor: tokens.combatCrimson,
                  isWinner: isAWinner,
                  elo: eloA,
                  eloDelta: deltaA,
                  animateEloReveal: animateEloReveal,
                  ringState: ringA,
                ),
              ),
              // Scoreboard yields to the corner columns under tight widths /
              // large text scales: it caps at its flex share and scales its
              // content down uniformly instead of squeezing the corners to
              // unusable widths (which made the affiliation chip overflow).
              Expanded(
                flex: 2,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[
                            tokens.cardSurface,
                            tokens.modalSurface,
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: semantics.hasScoreConflict
                              ? tokens.semanticAmber.withValues(alpha: 0.65)
                              : tokens.primaryAccent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: semantics.hasConsistentNumericScore
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TabularMetricText(
                                  '$scoreA',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    color: isAWinner
                                        ? tokens.primaryAccent
                                        : tokens.textPure,
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  child: Text(
                                    ':',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      color: tokens.textMuted,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                TabularMetricText(
                                  '$scoreB',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    color: isBWinner
                                        ? tokens.primaryAccent
                                        : tokens.textPure,
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            )
                          : Text(
                              MatchResultSemanticsHelper.formatMethodLabel(
                                semantics,
                                compact: true,
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                color: semantics.hasScoreConflict
                                    ? tokens.semanticAmber
                                    : tokens.primaryAccent,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      semantics.hasConsistentNumericScore
                          ? 'BOUT SCORE'
                          : (semantics.hasScoreConflict
                              ? 'SCORE UNDER REVIEW'
                              : MatchResultSemanticsHelper.formatMethodLabel(
                                  semantics,
                                ).toUpperCase()),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        color: semantics.hasScoreConflict
                            ? tokens.semanticAmber
                            : tokens.textMuted,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ],
                  ),
                ),
              ),
              ),
              Expanded(
                child: _buildAthleteCornerColumn(
                  tokens: tokens,
                  athleteId: athleteBId,
                  name: athleteBName,
                  avatarUrl: avatarB,
                  teamName: teamB,
                  weightClass: weightB,
                  cornerLabel: 'BLUE CORNER',
                  cornerColor: tokens.combatSteelBlue,
                  isWinner: isBWinner,
                  elo: eloB,
                  eloDelta: deltaB,
                  animateEloReveal: animateEloReveal,
                  ringState: ringB,
                ),
              ),
            ],
          );
            },
          ),

          if (presentation.showWinnerBanner) ...[
            const SizedBox(height: 16),
            Container(
              key: const ValueKey<String>('bout_official_winner_banner'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[
                    tokens.primaryAccent.withValues(alpha: 0.18),
                    tokens.primaryAccent.withValues(alpha: 0.05),
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: tokens.primaryAccent.withValues(alpha: 0.38),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.military_tech_rounded,
                    color: tokens.primaryAccent,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'OFFICIAL WINNER: ${(isAWinner ? athleteAName : athleteBName).toUpperCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        color: tokens.primaryAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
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
  }

  Widget _buildAthleteCornerColumn({
    required ArmSphereThemeTokens tokens,
    required String athleteId,
    required String name,
    required String? avatarUrl,
    required String? teamName,
    required String? weightClass,
    required String cornerLabel,
    required Color cornerColor,
    required bool isWinner,
    required dynamic elo,
    required num? eloDelta,
    required bool animateEloReveal,
    required ArmSphereAvatarRingState ringState,
  }) {
    final hasTeam = teamName != null && teamName.isNotEmpty;
    final affiliationText = hasTeam
        ? teamName
        : (weightClass != null && weightClass.isNotEmpty
            ? 'Independent • $weightClass'
            : 'Independent • Open');

    final initials = name.trim().isNotEmpty
        ? name
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((e) => e.isNotEmpty ? e[0].toUpperCase() : '')
            .join()
        : 'A';

    final trimmedUrl = avatarUrl?.trim();
    final hasRemoteAvatar = trimmedUrl != null && trimmedUrl.isNotEmpty;

    return GestureDetector(
      onTap:
          athleteId.isNotEmpty ? () => context.push('/athlete/$athleteId') : null,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: cornerColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: cornerColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              cornerLabel,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                color: cornerColor,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const SizedBox(height: 10),
          TweenAnimationBuilder<double>(
            key: ValueKey<String>(
              'pin_slam_${widget.matchId}_${isWinner && animateEloReveal ? 'slam' : 'static'}',
            ),
            tween: Tween<double>(
              begin: isWinner && animateEloReveal ? -4.0 : 0.0,
              end: 0.0,
            ),
            duration: isWinner && animateEloReveal
                ? ArmSphereMotion.pinPadSlam
                : Duration.zero,
            curve: ArmSphereMotion.deadStopCurve,
            builder: (_, dy, child) => Transform.translate(
              offset: Offset(0, dy),
              child: child,
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                MythicFighterAvatar(
                  imageUrl: hasRemoteAvatar ? trimmedUrl : null,
                  initial: initials,
                  size: 62,
                  ringState: ringState,
                  boxShadow: isWinner
                      ? [
                          BoxShadow(
                            color: tokens.primaryAccent.withValues(alpha: 0.30),
                            blurRadius: 14,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                  semanticLabel: '$cornerLabel athlete avatar for $name',
                  enableFullScreenViewer: true,
                  fullScreenTitle: name,
                ),
                if (isWinner)
                  Positioned(
                    key: const ValueKey<String>('bout_winner_crown_badge'),
                    top: -8,
                    child: SpecularCatchlightPass(
                      enabled: animateEloReveal,
                      borderRadius: BorderRadius.circular(8),
                      duration: const Duration(milliseconds: 520),
                      delay: const Duration(milliseconds: 140),
                      child: Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: tokens.primaryAccent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.military_tech_rounded,
                          size: 12,
                          color: tokens.canvas,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          StaticSafeNameText(
            name,
            maxLines: 2,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              color: tokens.textPure,
              fontSize: 14.5,
              height: 1.2,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
            decoration: BoxDecoration(
              color: hasTeam
                  ? tokens.primaryAccent.withValues(alpha: 0.12)
                  : tokens.modalSurface.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: hasTeam
                    ? tokens.primaryAccent.withValues(alpha: 0.35)
                    : tokens.cardBorder,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  hasTeam ? Icons.shield_outlined : Icons.how_to_reg_rounded,
                  size: 11,
                  color: hasTeam ? tokens.primaryAccent : tokens.textSecondary,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: HoldToPeekText(
                    affiliationText,
                    label: 'Club / Affiliation',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      color:
                          hasTeam ? tokens.primaryAccent : tokens.textSecondary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (elo != null || eloDelta != null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (elo != null)
                  TabularMetricText(
                    '$elo ELO',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      color: tokens.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (eloDelta != null)
                  TweenAnimationBuilder<double>(
                    key: ValueKey<String>(
                      'elo_delta_${widget.matchId}_${animateEloReveal ? 'reveal' : 'static'}_$eloDelta',
                    ),
                    tween: Tween<double>(
                      begin: animateEloReveal ? 0.0 : 1.0,
                      end: 1.0,
                    ),
                    duration: animateEloReveal
                        ? const Duration(milliseconds: 420)
                        : Duration.zero,
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) {
                      final shownDelta = (eloDelta * t).round();
                      final deltaColor = eloDelta >= 0
                          ? tokens.semanticEmerald
                          : tokens.combatCrimson;
                      return Opacity(
                        opacity: t.clamp(0.0, 1.0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: deltaColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: TabularMetricText(
                            '${shownDelta >= 0 ? '+' : ''}$shownDelta',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              color: deltaColor,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBoutMomentumBar(
    Map<String, dynamic> data,
    BoutDossierPresentation presentation,
    ArmSphereThemeTokens tokens,
  ) {
    final semantics = presentation.semantics;

    // Hide misleading score breakdowns when the record has a historical
    // score/winner conflict, missing scoreline, or non-numeric result method.
    if (!semantics.hasConsistentNumericScore) {
      if (semantics.hasScoreConflict) {
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.cardSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: tokens.semanticAmber.withValues(alpha: 0.42),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: tokens.semanticAmber,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Official winner confirmed. Recorded scoreline is flagged for administrative review.',
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    color: tokens.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final scoreA = semantics.parsedScoreA!;
    final scoreB = semantics.parsedScoreB!;
    final total = (scoreA + scoreB) > 0 ? (scoreA + scoreB) : 1;
    final ratioA = (scoreA + scoreB) > 0 ? scoreA / total : 0.5;

    final rawNameA =
        (data['athleteAName'] ?? data['challengerName'] ?? 'Red Corner')
            .toString();
    final rawNameB =
        (data['athleteBName'] ?? data['opponentName'] ?? 'Blue Corner')
            .toString();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              'BOUT SCORE BREAKDOWN',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                color: tokens.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TabularMetricText(
                  '$rawNameA ($scoreA pts)',
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    color: tokens.combatCrimson,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TabularMetricText(
                  '$rawNameB ($scoreB pts)',
                  maxLines: 1,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    color: tokens.combatSteelBlue,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: Row(
                children: [
                  Expanded(
                    flex: (ratioA * 100).round().clamp(10, 90),
                    child: Container(color: tokens.combatCrimson),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    flex: ((1 - ratioA) * 100).round().clamp(10, 90),
                    child: Container(color: tokens.combatSteelBlue),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Centered 2-row Pin Dominance module rendered STRICTLY when canonical
  /// telemetry verifies `pinDominanceAvailable == true` with real pin counts.
  Widget _buildPinDominanceCard(
    Map<String, dynamic> data,
    BoutDossierPresentation presentation,
    ArmSphereThemeTokens tokens,
  ) {
    final pinA = presentation.pinCountA ?? 0;
    final pinB = presentation.pinCountB ?? 0;
    final total = (pinA + pinB) > 0 ? (pinA + pinB) : 1;
    final flexA = (pinA + pinB) > 0
        ? ((pinA / total) * 100).round().clamp(10, 90)
        : 50;
    final flexB = (pinA + pinB) > 0
        ? ((pinB / total) * 100).round().clamp(10, 90)
        : 50;

    return Container(
      key: const ValueKey<String>('pin_dominance_module'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.cardBorder),
      ),
      child: Column(
        children: [
          // Row 1: Centered Header
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.push_pin_rounded,
                size: 13,
                color: tokens.primaryAccent,
              ),
              const SizedBox(width: 6),
              Text(
                'PIN DOMINANCE',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  color: tokens.primaryAccent,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Row 2: Symmetrical Red vs Blue integer pin counts + bar
          Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    TabularMetricText(
                      '$pinA PINS',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        color: tokens.combatCrimson,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'VS',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  color: tokens.textMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TabularMetricText(
                      '$pinB PINS',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        color: tokens.combatSteelBlue,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: Row(
                children: [
                  Expanded(
                    flex: flexA,
                    child: Container(color: tokens.combatCrimson),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    flex: flexB,
                    child: Container(color: tokens.combatSteelBlue),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfficialTelemetryGrid(
    Map<String, dynamic> data,
    ArmSphereThemeTokens tokens,
  ) {
    final dateStr = _formatDateTime(data['verifiedAt'] ?? data['createdAt']);
    final venueName =
        (data['venueName'] ?? 'Sanctioned Championship Arena').toString();
    final city = (data['city'] ?? data['province'] ?? 'Pakistan').toString();
    final refereeName =
        (data['refereeName'] ?? 'Certified Official').toString();
    final refereeRole =
        (data['refereeRole'] ?? 'REFEREE').toString().replaceAll('_', ' ');
    final eventName =
        (data['eventName'] ?? data['tournamentName'])?.toString().trim();
    final tableName = data['tableName']?.toString().trim();
    final round = data['round'];

    final eventDisplay = (eventName != null && eventName.isNotEmpty)
        ? <String>[
            eventName,
            if (round != null) 'Round $round',
            if (tableName != null && tableName.isNotEmpty) tableName,
          ].join(' • ')
        // Keep distinct from the header banner's fallback so the canonical
        // string renders exactly once per screen.
        : 'Independent / Open Sanctioned Bout';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.assignment_turned_in_rounded,
                color: tokens.primaryAccent,
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'OFFICIAL BOUT TELEMETRY & DOSSIER',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    color: tokens.textPure,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildTelemetryRow(
            tokens: tokens,
            icon: Icons.calendar_today_rounded,
            iconColor: tokens.primaryAccent,
            label: 'DATE & OFFICIAL TIMESTAMP',
            value: dateStr,
          ),
          Divider(color: tokens.cardBorder, height: 20),
          _buildTelemetryRow(
            tokens: tokens,
            icon: Icons.location_on_rounded,
            iconColor: tokens.combatSteelBlue,
            label: 'ARENA VENUE & LOCATION',
            value: '$venueName • $city',
          ),
          Divider(color: tokens.cardBorder, height: 20),
          _buildTelemetryRow(
            tokens: tokens,
            icon: Icons.gavel_rounded,
            iconColor: tokens.semanticEmerald,
            label: 'OFFICIATING HEAD REFEREE',
            value: '$refereeName ($refereeRole)',
          ),
          Divider(color: tokens.cardBorder, height: 20),
          _buildTelemetryRow(
            tokens: tokens,
            icon: Icons.emoji_events_rounded,
            iconColor: tokens.primaryAccent,
            label: 'EVENT / TOURNAMENT CLASSIFICATION',
            value: eventDisplay,
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryRow({
    required ArmSphereThemeTokens tokens,
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: iconColor, size: 16),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  color: tokens.textMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: TextStyle(
                  fontFamily: AppTheme.fontBody,
                  color: tokens.textPure,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEvidenceVideoCard(
    Map<String, dynamic> data,
    ArmSphereThemeTokens tokens,
  ) {
    final evidenceUrl = data['evidenceUrl']!.toString().trim();
    final nameA =
        (data['athleteAName'] ?? data['challengerName'] ?? 'Athlete A')
            .toString();
    final nameB =
        (data['athleteBName'] ?? data['opponentName'] ?? 'Athlete B')
            .toString();

    return GestureDetector(
      onTap: () {
        VideoPlayerModal.show(
          context,
          videoUrl: evidenceUrl,
          title: '$nameA vs $nameB — Official Bout Footage',
        );
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: tokens.combatSteelBlue.withValues(alpha: 0.38),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.combatSteelBlue.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.play_circle_fill_rounded,
                color: tokens.combatSteelBlue,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'OFFICIAL BOUT VIDEO EVIDENCE',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      color: tokens.combatSteelBlue,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Watch verified table recording in ArmSphere Player',
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      color: tokens.textPure,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.open_in_new_rounded,
              color: tokens.combatSteelBlue,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  void _openShareOfficialResultSheet(ShareableOfficialResultCardData cardData) {
    if (!cardData.canShareVerifiedResult) return;
    HapticFeedback.selectionClick();
    final publicUrl =
        PublicShareLinkConfig.active.buildOfficialResultUrl(cardData.matchId);
    final summaryLine = cardData.winnerDisplayName != null
        ? '${cardData.winnerDisplayName} won (${cardData.scoreDisplay}) — ${cardData.eventName} on ArmSphere'
        : '${cardData.redCornerName} vs ${cardData.blueCornerName} (${cardData.scoreDisplay}) — ArmSphere Official Result';
    ShareCardPreviewSheet.show(
      context: context,
      sheetTitle: 'SHARE OFFICIAL RESULT',
      fileBaseName: 'armsphere_result_${cardData.matchId}',
      shareCaption: summaryLine,
      copyableUrl: publicUrl,
      fallbackCopyLabel: 'Copy Result',
      fallbackCopyText: summaryLine,
      cardBuilder: (style) => ShareableOfficialResultCardWidget(
        data: cardData,
        style: style,
      ),
    );
  }

  Widget _buildConnectedActionsSection(
    Map<String, dynamic> data,
    ArmSphereThemeTokens tokens, {
    required bool canVerifyOrOfficiate,
    ShareableOfficialResultCardData? resultCardData,
  }) {
    final athleteAId =
        (data['athleteAId'] ?? data['challengerId'] ?? '').toString();
    final athleteBId =
        (data['athleteBId'] ?? data['opponentId'] ?? '').toString();
    final status = (data['status'] ?? 'VERIFIED').toString().toUpperCase();
    final isPeer = data['isPeerUnverified'] == true ||
        data['verificationTier']?.toString().toUpperCase() ==
            'PEER_UNVERIFIED' ||
        status == 'CONFIRMED_PEER' ||
        status == 'PENDING_OPPONENT_CONFIRMATION' ||
        status == 'COUNTER_PROPOSED';
    final isPending = status == 'PENDING_VERIFICATION';
    final canDispute = !isPeer &&
        (status == 'VERIFIED' || status == 'PENDING_VERIFICATION');
    final canShareOfficialResult = !isPeer &&
        resultCardData != null &&
        resultCardData.canShareVerifiedResult;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tale of the Tape (Head-to-Head Compare)
        SizedBox(
          height: 50,
          child: ElevatedButton.icon(
            onPressed: () {
              final query = Uri(
                queryParameters: <String, String>{
                  'matchId': widget.matchId,
                  if (athleteAId.isNotEmpty) 'athleteId1': athleteAId,
                  if (athleteBId.isNotEmpty) 'athleteId2': athleteBId,
                },
              ).query;
              context.push('/matches/head-to-head?$query', extra: data);
            },
            icon: const Icon(Icons.sports_kabaddi_rounded, size: 18),
            label: Text(
              'TALE OF THE TAPE (HEAD-TO-HEAD)',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
                letterSpacing: 0.8,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.primaryAccent,
              foregroundColor: tokens.canvas,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),

        if (canShareOfficialResult) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 46,
            child: OutlinedButton.icon(
              key: const ValueKey<String>('bout_share_official_result_btn'),
              onPressed: () => _openShareOfficialResultSheet(resultCardData),
              icon: const Icon(Icons.ios_share_rounded, size: 17),
              label: Text(
                'SHARE OFFICIAL RESULT CARD',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  letterSpacing: 0.7,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: tokens.semanticEmerald,
                side: BorderSide(
                  color: tokens.semanticEmerald.withValues(alpha: 0.55),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],

        if (isPending && canVerifyOrOfficiate) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed:
                  _isActionLoading ? null : () => _handleVerifyMatch(data),
              icon: _isActionLoading
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.canvas,
                      ),
                    )
                  : const Icon(Icons.check_circle_rounded, size: 18),
              label: Text(
                'VERIFY RESULT & COMMIT ELO',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                  letterSpacing: 0.8,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: tokens.semanticEmerald,
                foregroundColor: tokens.canvas,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],

        if (canDispute) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 46,
            child: OutlinedButton.icon(
              onPressed:
                  _isActionLoading ? null : () => _showDisputeSheet(data),
              icon: const Icon(Icons.flag_rounded, size: 16),
              label: Text(
                'CHALLENGE / DISPUTE MATCH RESULT',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  letterSpacing: 0.7,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: tokens.primaryAccent,
                side: BorderSide(
                  color: tokens.primaryAccent.withValues(alpha: 0.45),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DisputeReasonSheet extends StatefulWidget {
  const _DisputeReasonSheet();

  @override
  State<_DisputeReasonSheet> createState() => _DisputeReasonSheetState();
}

class _DisputeReasonSheetState extends State<_DisputeReasonSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        decoration: BoxDecoration(
          color: tokens.modalSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(
            color: tokens.primaryAccent.withValues(alpha: 0.35),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: tokens.primaryAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.security_update_warning_rounded,
                    color: tokens.primaryAccent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'File Official Match Dispute',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      color: tokens.textPure,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(
                    Icons.close_rounded,
                    color: tokens.textSecondary,
                    size: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Provide technical grounds for challenging this bout result (e.g. missed elbow foul, false start, or scoreline discrepancy).',
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                color: tokens.textSecondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _controller,
              maxLines: 3,
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                color: tokens.textPure,
                fontSize: 13.5,
              ),
              decoration: InputDecoration(
                hintText:
                    'Describe the official reason for dispute (minimum 5 characters)...',
                hintStyle: TextStyle(
                  fontFamily: AppTheme.fontBody,
                  color: tokens.textMuted,
                  fontSize: 12.5,
                ),
                filled: true,
                fillColor: tokens.canvas.withValues(alpha: 0.65),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: tokens.cardBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: tokens.cardBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: tokens.primaryAccent),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () {
                  final text = _controller.text.trim();
                  if (text.length < 5) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text(
                          'Please enter at least 5 characters explaining the dispute.',
                        ),
                        backgroundColor: tokens.combatCrimson,
                      ),
                    );
                    return;
                  }
                  Navigator.of(context).pop(text);
                },
                icon: const Icon(Icons.flag_rounded, size: 16),
                label: Text(
                  'SUBMIT TO GOVERNANCE BOARD',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    letterSpacing: 0.8,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: tokens.primaryAccent,
                  foregroundColor: tokens.canvas,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
