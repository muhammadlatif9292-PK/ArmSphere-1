import 'dart:math' as math;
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
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/messaging_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/services/sensory_feedback_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/full_screen_media_viewer.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_swr_banner.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../athlete/models/physical_biometrics.dart';
import '../../auth/providers/auth_provider.dart';
import '../../sharing/models/share_card_models.dart';
import '../../sharing/widgets/share_card_preview_sheet.dart';
import '../../sharing/widgets/shareable_matchup_card_widget.dart';
import '../models/match_dossier_models.dart';

/// Pure descriptor for a single Tale of the Tape bilateral biometric metric (WO-08).
class TapeMetricRow {
  final String label;
  final double? redVal;
  final double? blueVal;
  final String unit;
  final double maxExpected;
  final bool isInteger;
  final bool isPhysical;

  const TapeMetricRow({
    required this.label,
    required this.redVal,
    required this.blueVal,
    required this.unit,
    required this.maxExpected,
    this.isInteger = false,
    this.isPhysical = true,
  });

  bool get hasAnyRecordedValue {
    final redSet = redVal != null && (!isPhysical || redVal! > 0.0);
    final blueSet = blueVal != null && (!isPhysical || blueVal! > 0.0);
    return redSet || blueSet;
  }
}

/// Partitions Tape metrics into populated rows (shown immediately) and
/// unrecorded rows (both athletes null/0 -> collapsed behind disclosure).
({List<TapeMetricRow> populated, List<TapeMetricRow> unrecorded})
    partitionTapeMetrics(List<TapeMetricRow> rows) {
  final populated = <TapeMetricRow>[];
  final unrecorded = <TapeMetricRow>[];
  for (final row in rows) {
    if (row.hasAnyRecordedValue) {
      populated.add(row);
    } else {
      unrecorded.add(row);
    }
  }
  return (populated: populated, unrecorded: unrecorded);
}

/// Canary 5: Head-to-Head Comparison Screen (`/matches/head-to-head`) — MYTH-04
///
/// Competitive truth first, dual-theme presentation second:
/// - Renders seamlessly under both `classicArena` and `forgedMythic` themes via
///   [MythicBackdropScaffold] (`ArmSphereVisualSlot.taleOfTapeRift`) and
///   [ArmSphereThemeTokens.of].
/// - Symmetrical exact-tie favorability & bilateral bars (`EVEN MATCHUP • DEAD HEAT`).
/// - Null-safe biometrics sorting populated fields first, collapsing unrecorded rows.
/// - Responsive 2-line static contender names ([StaticSafeNameText]) & tabular numerals.
/// - Cancellation-safe walkout entrance, ReducedMotion compliance, Swap Red/Blue,
///   and direct Message Opponent flow.
class HeadToHeadScreen extends ConsumerStatefulWidget {
  final String? matchId;
  final String? athleteId1;
  final String? athleteId2;
  final Map<String, dynamic>? initialMatchData;

  const HeadToHeadScreen({
    super.key,
    this.matchId,
    this.athleteId1,
    this.athleteId2,
    this.initialMatchData,
  });

  @override
  ConsumerState<HeadToHeadScreen> createState() => _HeadToHeadScreenState();
}

class _HeadToHeadScreenState extends ConsumerState<HeadToHeadScreen>
    with TickerProviderStateMixin {
  late AnimationController _walkoutController;
  late Animation<double> _redSlideAnim;
  late Animation<double> _blueSlideAnim;
  late Animation<double> _laserLineAnim;
  late Animation<double> _vsLockAnim;
  late Animation<double> _barsGrowthAnim;

  late AnimationController _armMorphController;
  late Animation<double> _armPulseAnim;

  bool _isRightArm = true;
  bool _showUnrecordedMetrics = false;
  bool _didStartWalkout = false;
  bool _didTriggerMidHaptic = false;
  bool _didTriggerLockHaptic = false;
  bool _isOpeningChat = false;
  String? _selectedAthleteId1;
  String? _selectedAthleteId2;
  String? _focusedTapeLabel;

  @override
  void initState() {
    super.initState();
    _selectedAthleteId1 = widget.athleteId1;
    _selectedAthleteId2 = widget.athleteId2;

    _walkoutController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addListener(_handleWalkoutTick);

    // Restrained entrance reveal without jarring off-screen overshoots.
    _redSlideAnim = Tween<double>(begin: -0.24, end: 0.0).animate(
      CurvedAnimation(
        parent: _walkoutController,
        curve: const Interval(0.0, 0.42, curve: Curves.easeOutCubic),
      ),
    );
    _blueSlideAnim = Tween<double>(begin: 0.24, end: 0.0).animate(
      CurvedAnimation(
        parent: _walkoutController,
        curve: const Interval(0.0, 0.42, curve: Curves.easeOutCubic),
      ),
    );
    _laserLineAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _walkoutController,
        curve: const Interval(0.35, 0.72, curve: Curves.easeInOutCubic),
      ),
    );
    _vsLockAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _walkoutController,
        curve: const Interval(0.62, 1.00, curve: ArmSphereMotion.deadStopCurve),
      ),
    );
    _barsGrowthAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _walkoutController,
        curve: const Interval(0.45, 1.00, curve: Curves.easeOutCubic),
      ),
    );

    _armMorphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1.0,
    );
    _armPulseAnim = CurvedAnimation(
      parent: _armMorphController,
      curve: Curves.easeOutCubic,
    );
  }

  void _handleWalkoutTick() {
    if (!mounted) return;
    final v = _walkoutController.value;
    if (!_didTriggerMidHaptic && v >= 0.40) {
      _didTriggerMidHaptic = true;
    }
    if (!_didTriggerLockHaptic && v >= 0.72) {
      _didTriggerLockHaptic = true;
      SensoryFeedbackService.instance.triggerHaptic(
        HapticFeedbackType.selection,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didStartWalkout) return;
    _didStartWalkout = true;
    if (ReducedMotion.isReduced(context)) {
      _didTriggerMidHaptic = true;
      _didTriggerLockHaptic = true;
      _walkoutController.value = 1.0;
      _armMorphController.value = 1.0;
      return;
    }
    _walkoutController.forward();
  }

  @override
  void didUpdateWidget(covariant HeadToHeadScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.athleteId1 != oldWidget.athleteId1 && widget.athleteId1 != null) {
      _selectedAthleteId1 = widget.athleteId1;
    }
    if (widget.athleteId2 != oldWidget.athleteId2 && widget.athleteId2 != null) {
      _selectedAthleteId2 = widget.athleteId2;
    }
  }

  @override
  void dispose() {
    _walkoutController.removeListener(_handleWalkoutTick);
    _walkoutController.dispose();
    _armMorphController.dispose();
    super.dispose();
  }

  void _selectArm(bool rightArm) {
    if (_isRightArm == rightArm) return;
    HapticFeedback.selectionClick();
    setState(() => _isRightArm = rightArm);
    if (ReducedMotion.isReduced(context)) {
      _armMorphController.value = 1.0;
    } else {
      _armMorphController.forward(from: 0.72);
    }
  }

  Map<String, dynamic> _extractAthleteMetrics(
    Map<String, dynamic> a, {
    required String? fallbackId,
    required String defaultName,
    required String defaultNickname,
    required String defaultRank,
    required String defaultInitial,
  }) {
    final measurements = a['measurements'] as Map<String, dynamic>?;
    final baseElo = (a['eloRating'] as num?)?.toInt() ?? 1000;
    final eloRight = (a['rightArmElo'] as num?)?.toInt() ?? baseElo;
    final eloLeft = (a['leftArmElo'] as num?)?.toInt() ?? baseElo;

    final rawWins = (a['wins'] as num?)?.toInt() ?? 0;
    final rawLosses = (a['losses'] as num?)?.toInt() ?? 0;
    final rawRightWins = (a['rightArmWins'] as num?)?.toInt() ?? 0;
    final rawRightLosses = (a['rightArmLosses'] as num?)?.toInt() ?? 0;
    final rawLeftWins = (a['leftArmWins'] as num?)?.toInt() ?? 0;
    final rawLeftLosses = (a['leftArmLosses'] as num?)?.toInt() ?? 0;

    final dominant = (a['dominantArm']?.toString() ?? 'RIGHT').toUpperCase();

    int rightWins = rawRightWins;
    int leftWins = rawLeftWins;
    int rightLosses = rawRightLosses;
    int leftLosses = rawLeftLosses;
    if (rightWins == 0 && leftWins == 0 && rawWins > 0) {
      if (dominant == 'LEFT') {
        leftWins = rawWins;
      } else {
        rightWins = rawWins;
      }
    }
    if (rightLosses == 0 && leftLosses == 0 && rawLosses > 0) {
      if (dominant == 'LEFT') {
        leftLosses = rawLosses;
      } else {
        rightLosses = rawLosses;
      }
    }

    final totalWins = math.max(rawWins, rightWins + leftWins);
    final totalLosses = math.max(rawLosses, rightLosses + leftLosses);
    final careerRate = (totalWins + totalLosses) > 0
        ? (totalWins / (totalWins + totalLosses)) * 100.0
        : 0.0;
    final rightTotal = rightWins + rightLosses;
    final leftTotal = leftWins + leftLosses;
    final computedRightRate =
        rightTotal > 0 ? (rightWins / rightTotal) * 100.0 : 0.0;
    final computedLeftRate =
        leftTotal > 0 ? (leftWins / leftTotal) * 100.0 : 0.0;

    final rawRightRate = (a['winRateRight'] as num?)?.toDouble();
    final rawLeftRate = (a['winRateLeft'] as num?)?.toDouble();
    final winRateRight = (rawRightRate != null && rawRightRate > 0.0)
        ? rawRightRate
        : (rightTotal > 0 ? computedRightRate : careerRate);
    final winRateLeft = (rawLeftRate != null && rawLeftRate > 0.0)
        ? rawLeftRate
        : (leftTotal > 0 ? computedLeftRate : careerRate);

    final bioRecord = PhysicalBiometricsRecord.fromProfileMap(a);
    final latestWeighIn = OfficialWeighInRecord.tryFromDynamic(
      a['latestOfficialWeighIn'],
    );

    double? parsePositiveNullable(dynamic v) {
      if (v == null) return null;
      if (v is num) {
        final d = v.toDouble();
        return d.isFinite && d > 0 ? d : null;
      }
      final parsed = double.tryParse(v.toString().trim());
      return (parsed != null && parsed.isFinite && parsed > 0) ? parsed : null;
    }

    // Legacy profiles keep canonical measurements under `measurements` instead
    // of `biometrics`; fall back to it before treating a row as unrecorded.
    double? measurementFallback(String key) =>
        parsePositiveNullable(measurements?[key]);

    final double? forearmCm = bioRecord.forearmCircumference ??
        measurementFallback('forearmCircumference');
    final double? bicepCm = bioRecord.bicepCircumference ??
        measurementFallback('bicepCircumference');
    final double? handLengthCm =
        bioRecord.handLength ?? measurementFallback('handLength');
    final double? handWidthCm =
        bioRecord.handWidth ?? measurementFallback('handWidth');
    final double? palmLengthCm =
        bioRecord.palmLength ?? measurementFallback('palmLength');
    final double? armSpanCm =
        bioRecord.armSpan ?? measurementFallback('armSpan');
    final double? reachCm = parsePositiveNullable(
      a['reachCm'] ?? a['reach'] ?? measurements?['reach'],
    );
    final double? weightKg = parsePositiveNullable(
      a['weightKg'] ?? a['weight'] ?? measurements?['weight'],
    );

    final name = a['displayName']?.toString() ?? defaultName;

    return {
      'id': a['id']?.toString() ?? a['athleteId']?.toString() ?? fallbackId,
      'userId': a['userId']?.toString(),
      'name': name,
      'nickname': defaultNickname,
      'club': a['clubName']?.toString() ??
          (a['club'] is Map ? a['club']['name']?.toString() : null) ??
          'Independent',
      'province': a['province']?.toString() ?? 'Pakistan',
      'countryCode': 'PK',
      'rank': defaultRank,
      'weightClass': a['weightClass']?.toString() ?? 'OPEN',
      'avatar': (a['avatarUrl']?.toString().isNotEmpty == true)
          ? a['avatarUrl']
          : (name.isNotEmpty ? name[0].toUpperCase() : defaultInitial),
      'avatarUrl': (a['avatarUrl'] ?? a['profilePhoto'])?.toString(),
      'eloRight': eloRight,
      'eloLeft': eloLeft,
      'winRateRight': winRateRight,
      'winRateLeft': winRateLeft,
      'wins': totalWins,
      'losses': totalLosses,
      'rightArmWins': rightWins,
      'rightArmLosses': rawRightLosses,
      'leftArmWins': leftWins,
      'leftArmLosses': rawLeftLosses,
      'forearmCm': forearmCm,
      'bicepCm': bicepCm,
      'handLengthCm': handLengthCm,
      'handWidthCm': handWidthCm,
      'palmLengthCm': palmLengthCm,
      'armSpanCm': armSpanCm,
      'reachCm': reachCm,
      'weightKg': weightKg,
      'biometricsVerified': bioRecord.isOfficiallyVerified,
      'biometricsVerificationStatus': bioRecord.verificationStatus.apiValue,
      'latestOfficialWeighIn': latestWeighIn,
      'isVerifiedAthlete': a['isVerifiedAthlete'],
      'isVerified': a['isVerified'],
      'officialEventEligible': a['officialEventEligible'],
      'phoneVerificationStatus': a['phoneVerificationStatus'],
      'identityVerificationStatus': a['identityVerificationStatus'],
      'verificationStatus': a['verificationStatus'],
      'isCertifiedReferee': a['isCertifiedReferee'],
      'isRefereeOnlyOfficial': a['isRefereeOnlyOfficial'],
      'verifiedRoles': a['verifiedRoles'],
      'userRole': a['userRole'] ?? a['role'],
      'refereeCertifications': a['refereeCertifications'],
      'pullStyle': dominant == 'LEFT'
          ? 'OUTSIDE TOP-ROLL (LEFT)'
          : (dominant == 'AMBIDEXTROUS'
              ? 'VERSATILE DUAL-ARM'
              : 'INSIDE HOOK & TOP-ROLL'),
    };
  }

  Map<String, dynamic> _resolveRedAthlete([
    Map<String, dynamic>? comparisonData,
    Map<String, dynamic>? redCornerProfile,
  ]) {
    if (comparisonData != null && comparisonData['athlete1'] is Map) {
      return _extractAthleteMetrics(
        Map<String, dynamic>.from(comparisonData['athlete1'] as Map),
        fallbackId: _selectedAthleteId1 ?? widget.athleteId1,
        defaultName: 'Athlete 1',
        defaultNickname: 'CONTENDER',
        defaultRank: 'RED CORNER',
        defaultInitial: 'R',
      );
    }
    if (redCornerProfile != null && redCornerProfile.isNotEmpty) {
      return _extractAthleteMetrics(
        redCornerProfile,
        fallbackId: redCornerProfile['id']?.toString() ?? _selectedAthleteId1,
        defaultName: 'Red Corner Contender',
        defaultNickname: 'RED CORNER',
        defaultRank: 'RED CORNER',
        defaultInitial: 'R',
      );
    }
    return {
      'id': _selectedAthleteId1 ?? widget.athleteId1,
      'userId': null,
      'name': 'Red Corner Contender',
      'nickname': 'RED CORNER',
      'club': 'Tap to Select Athlete',
      'province': 'Pakistan',
      'countryCode': 'PK',
      'rank': 'CONTENDER',
      'weightClass': 'OPEN',
      'avatar': 'R',
      'avatarUrl': null,
      'eloRight': 1500,
      'eloLeft': 1500,
      'winRateRight': 0.0,
      'winRateLeft': 0.0,
      'wins': 0,
      'losses': 0,
      'rightArmWins': 0,
      'rightArmLosses': 0,
      'leftArmWins': 0,
      'leftArmLosses': 0,
      'forearmCm': null,
      'bicepCm': null,
      'handLengthCm': null,
      'handWidthCm': null,
      'palmLengthCm': null,
      'armSpanCm': null,
      'reachCm': null,
      'weightKg': null,
      'biometricsVerified': false,
      'pullStyle': 'UNSPECIFIED',
    };
  }

  Map<String, dynamic> _resolveBlueAthlete([
    Map<String, dynamic>? comparisonData,
    Map<String, dynamic>? blueCornerProfile,
  ]) {
    if (comparisonData != null && comparisonData['athlete2'] is Map) {
      return _extractAthleteMetrics(
        Map<String, dynamic>.from(comparisonData['athlete2'] as Map),
        fallbackId: _selectedAthleteId2 ?? widget.athleteId2,
        defaultName: 'Athlete 2',
        defaultNickname: 'RIVAL',
        defaultRank: 'BLUE CORNER',
        defaultInitial: 'B',
      );
    }
    if (blueCornerProfile != null && blueCornerProfile.isNotEmpty) {
      return _extractAthleteMetrics(
        blueCornerProfile,
        fallbackId: blueCornerProfile['id']?.toString() ?? _selectedAthleteId2,
        defaultName: 'Blue Corner Contender',
        defaultNickname: 'BLUE CORNER',
        defaultRank: 'BLUE CORNER',
        defaultInitial: 'B',
      );
    }
    return {
      'id': _selectedAthleteId2 ?? widget.athleteId2,
      'userId': null,
      'name': 'Blue Corner Contender',
      'nickname': 'BLUE CORNER',
      'club': 'Tap to Select Opponent',
      'province': 'Pakistan',
      'countryCode': 'PK',
      'rank': 'CONTENDER',
      'weightClass': 'OPEN',
      'avatar': 'B',
      'avatarUrl': null,
      'eloRight': 1500,
      'eloLeft': 1500,
      'winRateRight': 0.0,
      'winRateLeft': 0.0,
      'wins': 0,
      'losses': 0,
      'rightArmWins': 0,
      'rightArmLosses': 0,
      'leftArmWins': 0,
      'leftArmLosses': 0,
      'forearmCm': null,
      'bicepCm': null,
      'handLengthCm': null,
      'handWidthCm': null,
      'palmLengthCm': null,
      'armSpanCm': null,
      'reachCm': null,
      'weightKg': null,
      'biometricsVerified': false,
      'pullStyle': 'UNSPECIFIED',
    };
  }

  void _openShareMatchupCard({
    required Map<String, dynamic> red,
    required Map<String, dynamic> blue,
    required int redElo,
    required int blueElo,
    required double redWinRate,
    required double blueWinRate,
    required TapeComparisonFavorability favorability,
  }) {
    HapticFeedback.selectionClick();
    final unitSystem = ref.read(measurementUnitProvider);
    final lenUnit = PhysicalUnitConverter.lengthUnitLabel(unitSystem);
    final wtUnit = PhysicalUnitConverter.weightUnitLabel(unitSystem);

    String fmtMeasure(dynamic raw, {required bool isWeight}) {
      final numVal = (raw as num?)?.toDouble();
      if (numVal == null || numVal <= 0) return '—';
      final converted = isWeight
          ? PhysicalUnitConverter.kgToDisplay(numVal, unitSystem)
          : PhysicalUnitConverter.cmToDisplay(numVal, unitSystem);
      if (converted == null || converted <= 0) return '—';
      return '${converted.toStringAsFixed(1)} ${isWeight ? wtUnit : lenUnit}';
    }

    final metrics = <MatchupCardMetricRow>[];
    if (redWinRate > 0 || blueWinRate > 0) {
      metrics.add(
        MatchupCardMetricRow(
          label: 'WIN RATE',
          redValue: '${redWinRate.toStringAsFixed(0)}%',
          blueValue: '${blueWinRate.toStringAsFixed(0)}%',
        ),
      );
    }

    void addPhysicalIfPresent(
      String label,
      String key, {
      bool isWeight = false,
    }) {
      final r = (red[key] as num?)?.toDouble();
      final b = (blue[key] as num?)?.toDouble();
      if ((r != null && r > 0) || (b != null && b > 0)) {
        metrics.add(
          MatchupCardMetricRow(
            label: label,
            redValue: fmtMeasure(r, isWeight: isWeight),
            blueValue: fmtMeasure(b, isWeight: isWeight),
          ),
        );
      }
    }

    addPhysicalIfPresent('FOREARM', 'forearmCm');
    addPhysicalIfPresent('BICEP', 'bicepCm');
    addPhysicalIfPresent('HAND LENGTH', 'handLengthCm');
    addPhysicalIfPresent('BODY WEIGHT', 'weightKg', isWeight: true);

    final redName = red['name']?.toString().trim() ?? 'Red Corner';
    final blueName = blue['name']?.toString().trim() ?? 'Blue Corner';
    final redId = red['id']?.toString().trim();
    final blueId = blue['id']?.toString().trim();
    final armLabel = _isRightArm ? 'RIGHT ARM' : 'LEFT ARM';
    final divisionLabel =
        (widget.matchId != null && widget.matchId!.trim().isNotEmpty)
            ? 'OFFICIAL MATCH'
            : 'OPEN';

    final cardData = ShareableMatchupCardData(
      matchId: widget.matchId,
      redAthleteId: (redId != null && redId.isNotEmpty) ? redId : null,
      blueAthleteId: (blueId != null && blueId.isNotEmpty) ? blueId : null,
      redName: redName,
      blueName: blueName,
      redPhotoUrl: red['avatarUrl']?.toString().trim(),
      bluePhotoUrl: blue['avatarUrl']?.toString().trim(),
      redClubOrRegion: ArmSphereFormatters.formatCompactRegion(
        red['province']?.toString(),
      ),
      blueClubOrRegion: ArmSphereFormatters.formatCompactRegion(
        blue['province']?.toString(),
      ),
      armLabel: armLabel,
      divisionLabel: divisionLabel,
      redElo: redElo,
      blueElo: blueElo,
      favorabilityHeadline: favorability.isEven
          ? 'EVEN MATCHUP'
          : '${favorability.headline} +${favorability.eloDiff} ELO',
      metrics: metrics.take(4).toList(),
    );

    final publicUrl = PublicShareLinkConfig.active.buildMatchupUrl(
      matchId: cardData.matchId,
      athleteId1: cardData.redAthleteId,
      athleteId2: cardData.blueAthleteId,
    );
    final caption =
        '$redName vs $blueName • $divisionLabel $armLabel Tale of the Tape on ArmSphere';

    ShareCardPreviewSheet.show(
      context: context,
      sheetTitle: 'SHARE MATCHUP CARD',
      fileBaseName: 'armsphere_matchup_${redName}_vs_$blueName',
      shareCaption: caption,
      copyableUrl: publicUrl,
      fallbackCopyLabel: 'Copy Link',
      fallbackCopyText: caption,
      showCopyAction: false,
      cardBuilder: (style) => ShareableMatchupCardWidget(
        data: cardData,
        style: style,
      ),
    );
  }

  Future<void> _messageOpponent(Map<String, dynamic> opponent) async {
    final targetUserId = opponent['userId']?.toString().trim() ?? '';
    final tokens = ArmSphereThemeTokens.of(context);
    if (targetUserId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Messaging is available once an opponent is selected.'),
          backgroundColor: tokens.semanticAmber,
        ),
      );
      return;
    }
    if (_isOpeningChat) return;
    setState(() => _isOpeningChat = true);
    try {
      final conversation = await ref
          .read(conversationsProvider.notifier)
          .getOrCreateConversation(targetUserId);
      if (!mounted) return;
      final convId = conversation?['id']?.toString().trim() ?? '';
      if (convId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('Could not start conversation'),
            backgroundColor: tokens.combatCrimson,
          ),
        );
        return;
      }
      final recipientName = opponent['name']?.toString().trim() ?? 'Opponent';
      context.push(
        '/messages/$convId',
        extra: {'recipientName': recipientName},
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('Could not start conversation'),
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isOpeningChat = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final authState = ref.watch(authProvider);
    final selfUserId = (authState.userProfile?['id'] ??
            authState.userProfile?['userId'])
        ?.toString()
        .trim();
    final selfProfile = ref.watch(athleteProfileProvider).valueOrNull;
    final effectiveId1 = _selectedAthleteId1 ??
        widget.athleteId1 ??
        selfProfile?['id']?.toString();
    final effectiveId2 = _selectedAthleteId2 ?? widget.athleteId2;

    final headToHeadSwrMeta = ref.watch(headToHeadSwrMetaProvider);
    final comparisonArgs = (effectiveId1 != null &&
            effectiveId1.isNotEmpty &&
            effectiveId2 != null &&
            effectiveId2.isNotEmpty)
        ? (athlete1Id: effectiveId1, athlete2Id: effectiveId2)
        : null;
    final comparisonAsync = comparisonArgs != null
        ? ref.watch(athleteComparisonProvider(comparisonArgs))
        : null;
    final singleRedProfile = (comparisonAsync?.valueOrNull == null &&
            effectiveId1 != null &&
            effectiveId1.isNotEmpty &&
            effectiveId1 != selfProfile?['id']?.toString())
        ? ref.watch(publicAthleteProfileProvider(effectiveId1)).valueOrNull
        : selfProfile;
    final singleBlueProfile = (comparisonAsync?.valueOrNull == null &&
            effectiveId2 != null &&
            effectiveId2.isNotEmpty)
        ? ref.watch(publicAthleteProfileProvider(effectiveId2)).valueOrNull
        : null;
    final red = _resolveRedAthlete(comparisonAsync?.valueOrNull, singleRedProfile);
    final blue = _resolveBlueAthlete(comparisonAsync?.valueOrNull, singleBlueProfile);
    final headToHead =
        comparisonAsync?.valueOrNull?['headToHead'] as Map<String, dynamic>?;
    // Federation win-odds projection shipped with the comparison payload
    // (athlete1 = red corner, athlete2 = blue corner).
    final winProbabilityPayload =
        comparisonAsync?.valueOrNull?['winProbability'] as Map<String, dynamic>?;
    final double? redWinOdds =
        (winProbabilityPayload?['athlete1'] as num?)?.toDouble();
    final double? blueWinOdds =
        (winProbabilityPayload?['athlete2'] as num?)?.toDouble();

    final redElo = (_isRightArm ? red['eloRight'] : red['eloLeft']) as int;
    final blueElo = (_isRightArm ? blue['eloRight'] : blue['eloLeft']) as int;
    final redWinRate =
        (_isRightArm ? red['winRateRight'] : red['winRateLeft']) as double;
    final blueWinRate =
        (_isRightArm ? blue['winRateRight'] : blue['winRateLeft']) as double;

    final favorability = resolveTapeComparisonFavorability(
      redElo: redElo,
      blueElo: blueElo,
      redName: red['name']?.toString() ?? 'Red Corner',
      blueName: blue['name']?.toString() ?? 'Blue Corner',
    );

    final double armSwitchDurationScale =
        ReducedMotion.isReduced(context) ? 0.0 : 1.0;

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.taleOfTapeRift,
      enableEmberVignette: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 4,
        leading: const CrystalBackButton(),
        flexibleSpace: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.72, 1.0],
              colors: [
                tokens.scrimBase.withValues(alpha: 0.78),
                tokens.scrimBase.withValues(alpha: 0.42),
                tokens.scrimBase.withValues(alpha: 0.0),
              ],
            ),
            border: Border(
              bottom: BorderSide(color: tokens.cardBorder, width: 1.0),
            ),
          ),
        ),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ArmSphereImage(
                assetPath: ArmSphereAssets.sealFed,
                width: 16,
                height: 16,
                semanticLabel: 'Official Federation Sanctioned Match',
              ),
              const SizedBox(width: 6),
              Text(
                'TALE OF THE TAPE',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  color: tokens.textPure,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(26),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            alignment: Alignment.center,
            child: Text(
              '${(widget.matchId != null && widget.matchId!.trim().isNotEmpty) ? 'OFFICIAL MATCH' : 'OPEN'} • ${_isRightArm ? 'RIGHT ARM' : 'LEFT ARM'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: tokens.textSecondary,
              ),
            ),
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: Semantics(
                button: true,
                label:
                    'Switch arm comparison. Currently ${_isRightArm ? "Right Arm" : "Left Arm"} selected.',
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: tokens.cardSurface.withValues(alpha: 0.90),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: tokens.cardBorder,
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _selectArm(true),
                        child: AnimatedContainer(
                          duration: Duration(
                            milliseconds: (180 * armSwitchDurationScale).round(),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _isRightArm
                                ? tokens.primaryAccent.withValues(alpha: 0.16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _isRightArm
                                  ? tokens.primaryAccent.withValues(alpha: 0.72)
                                  : Colors.transparent,
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.pan_tool_alt_rounded,
                                size: 12,
                                color: _isRightArm
                                    ? tokens.combatCrimson
                                    : tokens.textMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'RIGHT',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: _isRightArm
                                      ? tokens.primaryAccentLight
                                      : tokens.textSecondary,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _selectArm(false),
                        child: AnimatedContainer(
                          duration: Duration(
                            milliseconds: (180 * armSwitchDurationScale).round(),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: !_isRightArm
                                ? tokens.primaryAccent.withValues(alpha: 0.16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: !_isRightArm
                                  ? tokens.primaryAccent.withValues(alpha: 0.72)
                                  : Colors.transparent,
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.pan_tool_alt_rounded,
                                size: 12,
                                color: !_isRightArm
                                    ? tokens.combatSteelBlue
                                    : tokens.textMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'LEFT',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: !_isRightArm
                                      ? tokens.primaryAccentLight
                                      : tokens.textSecondary,
                                  letterSpacing: 0.5,
                                ),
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
          const CrystalHomeButton(),
        ],
      ),
      body: (comparisonAsync != null &&
              comparisonAsync.isLoading &&
              !comparisonAsync.hasValue)
          ? const CrystalScreenLoadingView(
              itemCount: 4,
              cardHeight: 112,
            )
          : (comparisonAsync != null &&
                  comparisonAsync.hasError &&
                  !comparisonAsync.hasValue)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: tokens.cardSurface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: tokens.combatCrimson.withValues(alpha: 0.42),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 44,
                            color: tokens.combatCrimson,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'FAILED TO LOAD MATCHUP',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            comparisonAsync.error
                                .toString()
                                .replaceAll('Exception: ', ''),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: tokens.primaryAccent,
                              foregroundColor: Colors.black,
                            ),
                            onPressed: () {
                              if (comparisonArgs != null) {
                                ref.invalidate(
                                  athleteComparisonProvider(comparisonArgs),
                                );
                              } else {
                                ref.invalidate(athleteComparisonProvider);
                              }
                            },
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('RETRY'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : RepaintBoundary(
                  child: ListView(
                    padding: EdgeInsets.only(
                      top: 12,
                      bottom: MediaQuery.paddingOf(context).bottom + 96,
                    ),
                    children: [
                      if (comparisonArgs != null)
                        MythicSwrStatusBanner(
                          meta: headToHeadSwrMeta,
                          refreshingLabel:
                              'Refreshing Tale of the Tape metrics…',
                          errorLabel:
                              'Showing cached comparison · Refresh failed',
                          onRetry: () => ref
                              .read(athleteComparisonProvider(comparisonArgs)
                                  .notifier)
                              .refresh(),
                        ),
                      if (effectiveId1 == null || effectiveId2 == null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: tokens.cardSurface.withValues(alpha: 0.90),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: tokens.cardBorder,
                              width: 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.sports_mma_outlined,
                                size: 16,
                                color: tokens.primaryAccent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Select contenders to load live federation Tale of the Tape metrics.',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: tokens.primaryAccentLight,
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () => _showAthletePickerSheet(
                                    isRedCorner: effectiveId1 == null),
                                icon: const Icon(Icons.person_search_outlined,
                                    size: 15),
                                label: const Text(
                                  'PICK OPPONENT',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      FadeTransition(
                        opacity: _armPulseAnim,
                        child: _buildWalkoutHeroStage(
                          tokens: tokens,
                          red: red,
                          blue: blue,
                          redElo: redElo,
                          blueElo: blueElo,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildTacticalMatchBanner(tokens, favorability),
                      _buildWinOddsStrip(
                        tokens,
                        redOdds: redWinOdds,
                        blueOdds: blueWinOdds,
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: _buildBiometricsComparisonPlane(
                          tokens: tokens,
                          red: red,
                          blue: blue,
                          redWinRate: redWinRate,
                          blueWinRate: blueWinRate,
                          redElo: redElo,
                          blueElo: blueElo,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: _buildTacticalStyleCard(tokens, red, blue),
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: _buildSeriesAndActionsCard(
                          tokens: tokens,
                          red: red,
                          blue: blue,
                          headToHead: headToHead,
                          selfUserId: selfUserId,
                          redElo: redElo,
                          blueElo: blueElo,
                          redWinRate: redWinRate,
                          blueWinRate: blueWinRate,
                          favorability: favorability,
                          hasPairedAthletes: effectiveId1 != null &&
                              effectiveId1.isNotEmpty &&
                              effectiveId2 != null &&
                              effectiveId2.isNotEmpty,
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
    );
  }

  Widget _buildWalkoutHeroStage({
    required ArmSphereThemeTokens tokens,
    required Map<String, dynamic> red,
    required Map<String, dynamic> blue,
    required int redElo,
    required int blueElo,
  }) {
    final defaultFighterAsset = ArmSphereAssetResolver.resolve(
      ArmSphereVisualSlot.defaultFighterAvatar,
      tokens.visualTheme,
    );
    final redUrl = red['avatarUrl']?.toString().trim();
    final blueUrl = blue['avatarUrl']?.toString().trim();
    final bool hasRedPhoto = redUrl != null && redUrl.isNotEmpty;
    final bool hasBluePhoto = blueUrl != null && blueUrl.isNotEmpty;

    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double cornerPad = (screenWidth * 0.50) + 22.0;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 244),
      child: SizedBox(
        height: 256,
        width: double.infinity,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Symmetrical fight-night split arena background (replaces flat red/blue fills)
            Positioned.fill(
              child: Image.asset(
                ArmSphereAssets.bgTaleOfTapeArenaSplit,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                excludeFromSemantics: true,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
            // Soft readability vignette leaving the crimson-vs-cobalt center table glowing
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.42),
                      Colors.black.withValues(alpha: 0.24),
                      tokens.canvas.withValues(alpha: 0.78),
                    ],
                    stops: const [0.0, 0.48, 1.0],
                  ),
                ),
              ),
            ),
            // Red Corner Panel
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _redSlideAnim,
                builder: (context, _) {
                  return Transform.translate(
                    offset: Offset(_redSlideAnim.value * screenWidth, 0),
                    child: ClipPath(
                      clipper: _LeftDiagonalClipper(),
                      child: Padding(
                          padding: EdgeInsets.only(
                            left: 16,
                            top: 16,
                            right: cornerPad.clamp(140.0, screenWidth - 130.0),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildCornerPill(
                                  'RED CORNER', tokens.combatCrimson),
                              const SizedBox(height: 10),
                              TactilePressWrapper(
                                onTap: () {
                                  final athleteId =
                                      red['id']?.toString() ?? widget.athleteId1;
                                  final redDisplayName =
                                      red['name']?.toString() ?? 'Red Corner';
                                  FullScreenMediaViewer.show(
                                    context,
                                    imageUrl: hasRedPhoto ? redUrl : null,
                                    assetPath: hasRedPhoto
                                        ? null
                                        : defaultFighterAsset,
                                    title: redDisplayName,
                                    fallbackMonogram:
                                        red['avatar']?.toString() ?? 'R',
                                    actionLabel: (athleteId != null &&
                                            athleteId.isNotEmpty)
                                        ? 'View Passport'
                                        : null,
                                    onActionPressed: (athleteId != null &&
                                            athleteId.isNotEmpty)
                                        ? () =>
                                            context.push('/athlete/$athleteId')
                                        : null,
                                  );
                                },
                                child: Tooltip(
                                  message: 'View ${red['name']} Passport',
                                  child: MythicFighterAvatar(
                                    imageUrl: hasRedPhoto ? redUrl : null,
                                    assetPath: hasRedPhoto
                                        ? null
                                        : defaultFighterAsset,
                                    initial: red['avatar']?.toString() ??
                                        (red['name']?.toString().isNotEmpty ==
                                                true
                                            ? red['name'].toString()[0]
                                            : 'R'),
                                    size: 56,
                                    ringState:
                                        resolveAvatarRingState(profileMap: red),
                                    semanticLabel:
                                        'Red corner competitor avatar for ${red['name']}',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              StaticSafeNameText(
                                red['name']?.toString() ?? 'Red Corner Contender',
                                maxLines: 2,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                  color: tokens.textPure,
                                  height: 1.18,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${red['rank']} • ${red['province']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10,
                                  color: tokens.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 5),
                              TweenAnimationBuilder<double>(
                                tween: Tween<double>(
                                  end: redElo.toDouble(),
                                ),
                                duration: ReducedMotion.duration(
                                  context,
                                  const Duration(milliseconds: 300),
                                ),
                                curve: Curves.easeOutCubic,
                                builder: (context, val, _) => TabularMetricText(
                                  '${val.round()} ELO',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 17.5,
                                    color: tokens.combatCrimson,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ),
                  );
                },
              ),
            ),

            // Blue Corner Panel
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _blueSlideAnim,
                builder: (context, _) {
                  return Transform.translate(
                    offset: Offset(_blueSlideAnim.value * screenWidth, 0),
                    child: ClipPath(
                      clipper: _RightDiagonalClipper(),
                      child: Padding(
                          padding: EdgeInsets.only(
                            right: 16,
                            top: 16,
                            left: cornerPad.clamp(140.0, screenWidth - 130.0),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              _buildCornerPill(
                                  'BLUE CORNER', tokens.combatSteelBlue),
                              const SizedBox(height: 10),
                              TactilePressWrapper(
                                onTap: () {
                                  final athleteId = blue['id']?.toString() ??
                                      widget.athleteId2;
                                  final blueDisplayName =
                                      blue['name']?.toString() ?? 'Blue Corner';
                                  FullScreenMediaViewer.show(
                                    context,
                                    imageUrl: hasBluePhoto ? blueUrl : null,
                                    assetPath: hasBluePhoto
                                        ? null
                                        : defaultFighterAsset,
                                    title: blueDisplayName,
                                    fallbackMonogram:
                                        blue['avatar']?.toString() ?? 'B',
                                    actionLabel: (athleteId != null &&
                                            athleteId.isNotEmpty)
                                        ? 'View Passport'
                                        : null,
                                    onActionPressed: (athleteId != null &&
                                            athleteId.isNotEmpty)
                                        ? () =>
                                            context.push('/athlete/$athleteId')
                                        : null,
                                  );
                                },
                                child: Tooltip(
                                  message: 'View ${blue['name']} Passport',
                                  child: MythicFighterAvatar(
                                    imageUrl: hasBluePhoto ? blueUrl : null,
                                    assetPath: hasBluePhoto
                                        ? null
                                        : defaultFighterAsset,
                                    initial: blue['avatar']?.toString() ??
                                        (blue['name']?.toString().isNotEmpty ==
                                                true
                                            ? blue['name'].toString()[0]
                                            : 'B'),
                                    size: 56,
                                    ringState:
                                        resolveAvatarRingState(profileMap: blue),
                                    semanticLabel:
                                        'Blue corner competitor avatar for ${blue['name']}',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              StaticSafeNameText(
                                blue['name']?.toString() ??
                                    'Blue Corner Contender',
                                maxLines: 2,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                  color: tokens.textPure,
                                  height: 1.18,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${blue['rank']} • ${blue['province']}',
                                textAlign: TextAlign.right,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10,
                                  color: tokens.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 5),
                              TweenAnimationBuilder<double>(
                                tween: Tween<double>(
                                  end: blueElo.toDouble(),
                                ),
                                duration: ReducedMotion.duration(
                                  context,
                                  const Duration(milliseconds: 300),
                                ),
                                curve: Curves.easeOutCubic,
                                builder: (context, val, _) => TabularMetricText(
                                  '${val.round()} ELO',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 17.5,
                                    color: tokens.combatSteelBlue,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ),
                  );
                },
              ),
            ),

            // 15° Gold Shear Divider Line
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _laserLineAnim,
                builder: (context, _) {
                  if (_laserLineAnim.value <= 0.0) {
                    return const SizedBox.shrink();
                  }
                  return CustomPaint(
                    painter: _LaserDividerPainter(
                      progress: _laserLineAnim.value,
                      laserColor: tokens.primaryAccent,
                    ),
                  );
                },
              ),
            ),

            // Central VS Medallion
            Center(
              child: AnimatedBuilder(
                animation: _vsLockAnim,
                builder: (context, _) {
                  final scale = _vsLockAnim.value.clamp(0.0, 1.0);
                  return Transform.scale(
                    scale: scale,
                    child: SpecularCatchlightPass(
                      borderRadius: BorderRadius.circular(22),
                      duration: ArmSphereMotion.faceOffSignature,
                      delay: const Duration(milliseconds: 220),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tokens.canvas,
                          border: Border.all(
                            color: tokens.primaryAccent,
                            width: 2.0,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'VS',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w900,
                            fontSize: 15.5,
                            color: tokens.primaryAccentLight,
                            letterSpacing: 0.8,
                          ),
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
  }

  Widget _buildCornerPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.58), width: 1.0),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: AppTheme.fontDisplay,
          fontWeight: FontWeight.w900,
          fontSize: 8.5,
          color: color,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  /// Compact federation win-odds strip beneath the tactical banner. Rendered
  /// only when the comparison payload ships a `winProbability` projection so
  /// equal matchups can display their symmetric odds (e.g. `50% • 50%`).
  Widget _buildWinOddsStrip(
    ArmSphereThemeTokens tokens, {
    required double? redOdds,
    required double? blueOdds,
  }) {
    if (redOdds == null || blueOdds == null) return const SizedBox.shrink();
    final String oddsLabel =
        '${redOdds.round()}% • ${blueOdds.round()}%';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.cardSurface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.cardBorder,
          width: 1.0,
        ),
      ),
      child: Row(
        children: [
          Text(
            'WIN ODDS',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontWeight: FontWeight.w800,
              fontSize: 9.5,
              color: tokens.textMuted,
              letterSpacing: 0.5,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              oddsLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w900,
                fontSize: 11,
                color: tokens.primaryAccentLight,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTacticalMatchBanner(
    ArmSphereThemeTokens tokens,
    TapeComparisonFavorability favorability,
  ) {
    final Color favoredColor = favorability.isEven
        ? tokens.primaryAccentLight
        : (favorability.redFavored
            ? tokens.combatCrimson
            : tokens.combatSteelBlue);

    return Container(
      key: const ValueKey('tape_favorability_banner'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: favorability.isEven
              ? tokens.primaryAccent.withValues(alpha: 0.52)
              : tokens.cardBorder,
          width: 1.0,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(
                  favorability.isEven
                      ? Icons.balance_rounded
                      : Icons.bolt_rounded,
                  size: 16,
                  color: tokens.primaryAccent,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    favorability.isEven ? 'LINE:' : 'FAVORED:',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w800,
                      fontSize: 9.5,
                      color: tokens.textMuted,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    favorability.headline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                      color: favoredColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
            decoration: BoxDecoration(
              color: favorability.isEven
                  ? tokens.primaryAccent.withValues(alpha: 0.16)
                  : favoredColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: favorability.isEven
                    ? tokens.primaryAccent.withValues(alpha: 0.55)
                    : favoredColor.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            child: TabularMetricText(
              favorability.badgeLabel,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w900,
                fontSize: 9,
                color: favorability.isEven
                    ? tokens.primaryAccentLight
                    : favoredColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBiometricsComparisonPlane({
    required ArmSphereThemeTokens tokens,
    required Map<String, dynamic> red,
    required Map<String, dynamic> blue,
    required double redWinRate,
    required double blueWinRate,
    required int redElo,
    required int blueElo,
  }) {
    final unitSystem = ref.watch(measurementUnitProvider);
    final lenUnit = PhysicalUnitConverter.lengthUnitLabel(unitSystem);
    final wtUnit = PhysicalUnitConverter.weightUnitLabel(unitSystem);

    double? convertCm(dynamic rawCm) => PhysicalUnitConverter.cmToDisplay(
          (rawCm as num?)?.toDouble(),
          unitSystem,
        );
    double? convertKg(dynamic rawKg) => PhysicalUnitConverter.kgToDisplay(
          (rawKg as num?)?.toDouble(),
          unitSystem,
        );
    double convertMaxCm(double cm) =>
        PhysicalUnitConverter.cmToDisplay(cm, unitSystem) ?? cm;
    double convertMaxKg(double kg) =>
        PhysicalUnitConverter.kgToDisplay(kg, unitSystem) ?? kg;

    final bool redVerified = red['biometricsVerified'] == true;
    final bool blueVerified = blue['biometricsVerified'] == true;
    final OfficialWeighInRecord? redWeighIn =
        red['latestOfficialWeighIn'] is OfficialWeighInRecord
            ? red['latestOfficialWeighIn'] as OfficialWeighInRecord
            : OfficialWeighInRecord.tryFromDynamic(
                red['latestOfficialWeighIn'],
              );
    final OfficialWeighInRecord? blueWeighIn =
        blue['latestOfficialWeighIn'] is OfficialWeighInRecord
            ? blue['latestOfficialWeighIn'] as OfficialWeighInRecord
            : OfficialWeighInRecord.tryFromDynamic(
                blue['latestOfficialWeighIn'],
              );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.cardBorder, width: 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'RED CORNER',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 10,
                    color: tokens.combatCrimson,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  'BIOMETRICS COMPARISON',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w900,
                    fontSize: 10.5,
                    color: tokens.textPure,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  'BLUE CORNER',
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 10,
                    color: tokens.combatSteelBlue,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  redVerified ? 'OFFICIALLY VERIFIED' : 'SELF-REPORTED',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: redVerified
                        ? tokens.semanticEmerald
                        : tokens.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  blueVerified ? 'OFFICIALLY VERIFIED' : 'SELF-REPORTED',
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: blueVerified
                        ? tokens.semanticEmerald
                        : tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (redWeighIn != null || blueWeighIn != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    redWeighIn != null
                        ? 'EVENT WEIGH-IN: ${PhysicalUnitConverter.formatWeight(redWeighIn.weightKg, unitSystem)}'
                        : 'NO EVENT WEIGH-IN',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.primaryAccent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    blueWeighIn != null
                        ? 'EVENT WEIGH-IN: ${PhysicalUnitConverter.formatWeight(blueWeighIn.weightKg, unitSystem)}'
                        : 'NO EVENT WEIGH-IN',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.primaryAccent,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Divider(color: tokens.cardBorder, height: 1, thickness: 1),
          const SizedBox(height: 12),

          ...() {
            final redArmWins = (_isRightArm
                ? (red['rightArmWins'] as int? ?? 0)
                : (red['leftArmWins'] as int? ?? 0));
            final blueArmWins = (_isRightArm
                ? (blue['rightArmWins'] as int? ?? 0)
                : (blue['leftArmWins'] as int? ?? 0));
            final redCareerWins =
                redArmWins > 0 ? redArmWins : ((red['wins'] as int?) ?? 0);
            final blueCareerWins =
                blueArmWins > 0 ? blueArmWins : ((blue['wins'] as int?) ?? 0);
            final maxWins = math.max(
              5.0,
              math.max(redCareerWins, blueCareerWins).toDouble() * 1.25,
            );

            final physicalMetrics = <TapeMetricRow>[
              TapeMetricRow(
                label: 'FOREARM CIRCUMFERENCE',
                redVal: convertCm(red['forearmCm']),
                blueVal: convertCm(blue['forearmCm']),
                unit: lenUnit,
                maxExpected: convertMaxCm(50.0),
              ),
              TapeMetricRow(
                label: 'BICEP CIRCUMFERENCE',
                redVal: convertCm(red['bicepCm']),
                blueVal: convertCm(blue['bicepCm']),
                unit: lenUnit,
                maxExpected: convertMaxCm(55.0),
              ),
              TapeMetricRow(
                label: 'HAND LENGTH',
                redVal: convertCm(red['handLengthCm']),
                blueVal: convertCm(blue['handLengthCm']),
                unit: lenUnit,
                maxExpected: convertMaxCm(26.0),
              ),
              TapeMetricRow(
                label: 'HAND WIDTH',
                redVal: convertCm(red['handWidthCm']),
                blueVal: convertCm(blue['handWidthCm']),
                unit: lenUnit,
                maxExpected: convertMaxCm(16.0),
              ),
              TapeMetricRow(
                label: 'PALM LENGTH',
                redVal: convertCm(red['palmLengthCm']),
                blueVal: convertCm(blue['palmLengthCm']),
                unit: lenUnit,
                maxExpected: convertMaxCm(16.0),
              ),
              TapeMetricRow(
                label: 'ARM SPAN',
                redVal: convertCm(red['armSpanCm']),
                blueVal: convertCm(blue['armSpanCm']),
                unit: lenUnit,
                maxExpected: convertMaxCm(225.0),
              ),
              TapeMetricRow(
                label: 'STANDING REACH',
                redVal: convertCm(red['reachCm']),
                blueVal: convertCm(blue['reachCm']),
                unit: lenUnit,
                maxExpected: convertMaxCm(220.0),
              ),
              TapeMetricRow(
                label: 'BODY WEIGHT',
                redVal: convertKg(red['weightKg']),
                blueVal: convertKg(blue['weightKg']),
                unit: wtUnit,
                maxExpected: convertMaxKg(130.0),
              ),
            ];

            final competitiveMetrics = <TapeMetricRow>[
              TapeMetricRow(
                label: 'ELO SCORE',
                redVal: redElo.toDouble(),
                blueVal: blueElo.toDouble(),
                unit: 'pts',
                maxExpected: 2200.0,
                isInteger: true,
                isPhysical: false,
              ),
              TapeMetricRow(
                label: 'VERIFIED WINS',
                redVal: redCareerWins.toDouble(),
                blueVal: blueCareerWins.toDouble(),
                unit: 'wins',
                maxExpected: maxWins,
                isInteger: true,
                isPhysical: false,
              ),
              TapeMetricRow(
                label: 'WIN RATE',
                redVal: redWinRate,
                blueVal: blueWinRate,
                unit: '%',
                maxExpected: 100.0,
                isPhysical: false,
              ),
            ];

            final partitioned = partitionTapeMetrics(physicalMetrics);
            final primaryRows = <TapeMetricRow>[
              ...partitioned.populated,
              ...competitiveMetrics,
            ];

            Widget renderMetricRow(TapeMetricRow m, int rowIndex) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildBilateralBar(
                    tokens: tokens,
                    label: m.label,
                    redVal: m.redVal,
                    blueVal: m.blueVal,
                    unit: m.unit,
                    maxExpected: m.maxExpected,
                    isInteger: m.isInteger,
                    isPhysical: m.isPhysical,
                    rowIndex: rowIndex,
                  ),
                );

            final selfId = (ref.watch(authProvider).userProfile?['id'] ??
                        ref.watch(authProvider).userProfile?['userId'])
                    ?.toString()
                    .trim() ??
                '';
            final redUserId =
                (red['userId'] ?? red['id'] ?? '').toString().trim();
            final blueUserId =
                (blue['userId'] ?? blue['id'] ?? '').toString().trim();
            final bool selfIsRed = selfId.isNotEmpty && selfId == redUserId;
            final bool selfIsBlue = selfId.isNotEmpty && selfId == blueUserId;

            String formatCaliperTitle(String rawLabel) {
              return rawLabel
                  .toLowerCase()
                  .split(RegExp(r'\s+'))
                  .where((w) => w.isNotEmpty)
                  .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
                  .join(' ');
            }

            String formatCaliperValue(double? val, TapeMetricRow m) {
              if (val == null || val <= 0) return '—';
              final numStr = m.isInteger
                  ? val.round().toString()
                  : val.toStringAsFixed(1);
              return '$numStr ${m.unit}';
            }

            final reduceMotion =
                MediaQuery.maybeOf(context)?.disableAnimations ?? false;

            return <Widget>[
              for (int i = 0; i < primaryRows.length; i++)
                renderMetricRow(primaryRows[i], i),
              if (partitioned.unrecorded.isNotEmpty) ...[
                const SizedBox(height: 2),
                Container(
                  key: const ValueKey('tape_unrecorded_drawer'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.canvas.withValues(alpha: 0.76),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _showUnrecordedMetrics
                          ? tokens.primaryAccent.withValues(alpha: 0.42)
                          : tokens.cardBorder,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        key: const ValueKey('tape_unrecorded_toggle'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _showUnrecordedMetrics =
                              !_showUnrecordedMetrics);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Icon(
                                Icons.straighten_rounded,
                                size: 15,
                                color: tokens.primaryAccentLight,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${partitioned.unrecorded.length} Unrecorded Measurements',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                _showUnrecordedMetrics ? 'HIDE' : 'EXPAND',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: tokens.primaryAccent,
                                ),
                              ),
                              const SizedBox(width: 4),
                              AnimatedRotation(
                                turns: _showUnrecordedMetrics ? 0.5 : 0.0,
                                duration: reduceMotion
                                    ? Duration.zero
                                    : const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                child: Icon(
                                  Icons.expand_more_rounded,
                                  size: 18,
                                  color: tokens.primaryAccent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Skip AnimatedSize under reduced motion: Flutter 3.50's
                      // RenderAnimatedSize with Duration.zero completes
                      // synchronously inside performLayout and asserts.
                      () {
                        final Widget drawerBody = _showUnrecordedMetrics
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SizedBox(height: 10),
                                  Container(
                                    height: 1,
                                    color: tokens.primaryAccent
                                        .withValues(alpha: 0.25),
                                  ),
                                  const SizedBox(height: 8),
                                  for (int i = 0;
                                      i < partitioned.unrecorded.length;
                                      i++) ...[
                                    () {
                                      final m = partitioned.unrecorded[i];
                                      final bool canSelfAdd = (selfIsRed &&
                                              (m.redVal == null ||
                                                  m.redVal! <= 0)) ||
                                          (selfIsBlue &&
                                              (m.blueVal == null ||
                                                  m.blueVal! <= 0));
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    formatCaliperTitle(m.label),
                                                    style: TextStyle(
                                                      fontFamily:
                                                          AppTheme.fontDisplay,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: tokens.textPrimary,
                                                    ),
                                                  ),
                                                ),
                                                if (canSelfAdd) ...[
                                                  const SizedBox(width: 8),
                                                  InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                    onTap: () {
                                                      HapticFeedback
                                                          .selectionClick();
                                                      context.go(
                                                          '/athlete/profile');
                                                    },
                                                    child: Padding(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                      child: Text(
                                                        '+ Add',
                                                        style: TextStyle(
                                                          fontFamily: AppTheme
                                                              .fontDisplay,
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: tokens
                                                              .primaryAccentLight,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    'Red: ${formatCaliperValue(m.redVal, m)}',
                                                    style: TextStyle(
                                                      fontFamily:
                                                          AppTheme.fontMono,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: tokens.combatCrimson
                                                          .withValues(
                                                              alpha: 0.85),
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    'Blue: ${formatCaliperValue(m.blueVal, m)}',
                                                    textAlign: TextAlign.right,
                                                    style: TextStyle(
                                                      fontFamily:
                                                          AppTheme.fontMono,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: tokens
                                                          .combatSteelBlue
                                                          .withValues(
                                                              alpha: 0.9),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      );
                                    }(),
                                    if (i < partitioned.unrecorded.length - 1)
                                      Divider(
                                        color: tokens.cardBorder
                                            .withValues(alpha: 0.55),
                                        height: 1,
                                      ),
                                  ],
                                ],
                              )
                            : const SizedBox.shrink();
                        if (reduceMotion) return drawerBody;
                        return AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: drawerBody,
                        );
                      }(),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          key: const ValueKey('tape_complete_profile_cta'),
                          style: TextButton.styleFrom(
                            foregroundColor: tokens.primaryAccentLight,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            context.go('/athlete/profile');
                          },
                          icon: const Icon(Icons.edit_outlined, size: 14),
                          label: const Text(
                            'Complete Your Tape',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ];
          }(),
        ],
      ),
    );
  }

  Widget _buildBilateralBar({
    required ArmSphereThemeTokens tokens,
    required String label,
    required double? redVal,
    required double? blueVal,
    required String unit,
    required double maxExpected,
    bool isInteger = false,
    bool isPhysical = true,
    int rowIndex = 0,
  }) {
    final dom = resolveBilateralBarDominance(
      redVal: redVal,
      blueVal: blueVal,
      isPhysical: isPhysical,
    );

    final double safeRed = dom.hasRed ? redVal! : 0.0;
    final double safeBlue = dom.hasBlue ? blueVal! : 0.0;
    final double redRatio =
        dom.hasRed ? (safeRed / maxExpected).clamp(0.0, 1.0) : 0.0;
    final double blueRatio =
        dom.hasBlue ? (safeBlue / maxExpected).clamp(0.0, 1.0) : 0.0;

    String formatUnitFor(double v) =>
        (unit == 'wins' && v.round() == 1) ? 'win' : unit;

    final String redStr = !dom.hasRed
        ? 'Not set'
        : (isInteger
            ? '${safeRed.toInt()} ${formatUnitFor(safeRed)}'
            : '${safeRed.toStringAsFixed(1)} $unit');
    final String blueStr = !dom.hasBlue
        ? 'Not set'
        : (isInteger
            ? '${safeBlue.toInt()} ${formatUnitFor(safeBlue)}'
            : '${safeBlue.toStringAsFixed(1)} $unit');

    final bool isFocused = _focusedTapeLabel == label;
    final String? deltaLabel = (isFocused && dom.hasRed && dom.hasBlue)
        ? (() {
            final diff = (safeRed - safeBlue).abs();
            if (diff < 0.001) return 'TIED';
            final formatted = isInteger
                ? diff.toInt().toString()
                : diff.toStringAsFixed(1);
            return dom.redLeads
                ? 'RED +$formatted $unit'
                : 'BLUE +$formatted $unit';
          })()
        : null;

    return AnimatedBuilder(
      animation: _barsGrowthAnim,
      builder: (context, _) {
        final double start = (rowIndex * 0.08).clamp(0.0, 0.56);
        final double end = (start + 0.44).clamp(0.0, 1.0);
        final double rawT = _barsGrowthAnim.value;
        final double staggered = ReducedMotion.isReduced(context)
            ? rawT
            : Curves.easeOutCubic.transform(
                ((rawT - start) / (end - start)).clamp(0.0, 1.0),
              );
        final animatedRedRatio = redRatio * staggered;
        final animatedBlueRatio = blueRatio * staggered;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            SensoryFeedbackService.instance
                .triggerHaptic(HapticFeedbackType.selection);
            setState(() {
              _focusedTapeLabel = isFocused ? null : label;
            });
          },
          child: AnimatedContainer(
            duration: ReducedMotion.duration(
              context,
              const Duration(milliseconds: 180),
            ),
            curve: ArmSphereMotion.knuckleAlignCurve,
            padding: EdgeInsets.symmetric(
              horizontal: isFocused ? 8 : 0,
              vertical: isFocused ? 6 : 0,
            ),
            decoration: BoxDecoration(
              color: isFocused
                  ? tokens.cardSurface.withValues(alpha: 0.72)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isFocused
                    ? tokens.primaryAccent.withValues(alpha: 0.45)
                    : Colors.transparent,
                width: 1.0,
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TabularMetricText(
                        redStr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight:
                              dom.redLeads ? FontWeight.w900 : FontWeight.w600,
                          fontSize: isFocused ? 13 : 12,
                          color: !dom.hasRed
                              ? tokens.textMuted
                              : (dom.redLeads
                                  ? tokens.combatCrimson
                                  : tokens.textSecondary),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 2,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: isFocused
                                  ? tokens.primaryAccent
                                  : tokens.textMuted,
                              letterSpacing: 0.5,
                            ),
                          ),
                          if (deltaLabel != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: TabularMetricText(
                                deltaLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: dom.isTie
                                      ? tokens.primaryAccentLight
                                      : (dom.redLeads
                                          ? tokens.combatCrimson
                                          : tokens.combatSteelBlue),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TabularMetricText(
                        blueStr,
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight:
                              dom.blueLeads ? FontWeight.w900 : FontWeight.w600,
                          fontSize: isFocused ? 13 : 12,
                          color: !dom.hasBlue
                              ? tokens.textMuted
                              : (dom.blueLeads
                                  ? tokens.combatSteelBlue
                                  : tokens.textSecondary),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FractionallySizedBox(
                      widthFactor:
                          dom.hasRed ? animatedRedRatio.clamp(0.02, 1.0) : 0.0,
                      child: Container(
                        height: 7,
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(3),
                          ),
                          gradient: LinearGradient(
                            colors: [
                              tokens.combatCrimson.withValues(alpha: 0.65),
                              tokens.combatCrimson,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 2,
                  height: 12,
                  color: dom.isTie
                      ? tokens.primaryAccentLight
                      : tokens.primaryAccent,
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: dom.hasBlue
                          ? animatedBlueRatio.clamp(0.02, 1.0)
                          : 0.0,
                      child: Container(
                        height: 7,
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(3),
                          ),
                          gradient: LinearGradient(
                            colors: [
                              tokens.combatSteelBlue,
                              tokens.combatSteelBlue.withValues(alpha: 0.65),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTacticalStyleCard(
    ArmSphereThemeTokens tokens,
    Map<String, dynamic> red,
    Map<String, dynamic> blue,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.cardBorder, width: 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.psychology_outlined,
                  size: 16, color: tokens.primaryAccent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'TACTICAL COMBAT ANALYSIS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                    color: tokens.primaryAccent,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'RED STRATEGY',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: tokens.combatCrimson,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      red['pullStyle']?.toString() ?? 'UNSPECIFIED',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                        color: tokens.textPure,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'BLUE STRATEGY',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: tokens.combatSteelBlue,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      blue['pullStyle']?.toString() ?? 'UNSPECIFIED',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                        color: tokens.textPure,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const ChalkTraceDivider(
            thickness: 0.9,
            delay: Duration(milliseconds: 140),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 28,
            width: double.infinity,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(
                begin: ReducedMotion.isReduced(context) ? 1.0 : 0.0,
                end: 1.0,
              ),
              duration: ArmSphereMotion.resolve(
                context,
                ArmSphereMotion.chalkTrace,
              ),
              curve: ArmSphereMotion.torqueMassCurve,
              builder: (_, progress, __) => CustomPaint(
                painter: _TacticalArchetypeIndicatorPainter(
                  progress: progress,
                  redStyle: red['pullStyle']?.toString(),
                  blueStyle: blue['pullStyle']?.toString(),
                  redColor: tokens.combatCrimson,
                  blueColor: tokens.combatSteelBlue,
                  axisColor: tokens.cardBorder,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              'DECLARED STYLE LANE • NOT MEASURED FORCE',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: tokens.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSeriesAndActionsCard({
    required ArmSphereThemeTokens tokens,
    required Map<String, dynamic> red,
    required Map<String, dynamic> blue,
    required Map<String, dynamic>? headToHead,
    required String? selfUserId,
    required int redElo,
    required int blueElo,
    required double redWinRate,
    required double blueWinRate,
    required TapeComparisonFavorability favorability,
    required bool hasPairedAthletes,
  }) {
    final totalEncounters =
        (headToHead?['totalEncounters'] as num?)?.toInt() ?? 0;
    final h2hRedWins = (_isRightArm
            ? ((headToHead?['rightArmAthlete1Wins'] as num?)?.toInt() ??
                (headToHead?['athlete1Wins'] as num?)?.toInt())
            : ((headToHead?['leftArmAthlete1Wins'] as num?)?.toInt() ??
                (headToHead?['athlete1Wins'] as num?)?.toInt())) ??
        0;
    final h2hBlueWins = (_isRightArm
            ? ((headToHead?['rightArmAthlete2Wins'] as num?)?.toInt() ??
                (headToHead?['athlete2Wins'] as num?)?.toInt())
            : ((headToHead?['leftArmAthlete2Wins'] as num?)?.toInt() ??
                (headToHead?['athlete2Wins'] as num?)?.toInt())) ??
        0;

    final redArmWins = _isRightArm
        ? ((red['rightArmWins'] as int?) ?? 0)
        : ((red['leftArmWins'] as int?) ?? 0);
    final blueArmWins = _isRightArm
        ? ((blue['rightArmWins'] as int?) ?? 0)
        : ((blue['leftArmWins'] as int?) ?? 0);

    final redCareerWins =
        redArmWins > 0 ? redArmWins : ((red['wins'] as int?) ?? 0);
    final blueCareerWins =
        blueArmWins > 0 ? blueArmWins : ((blue['wins'] as int?) ?? 0);
    final redCareerLosses = (red['losses'] as int?) ?? 0;
    final blueCareerLosses = (blue['losses'] as int?) ?? 0;

    final int shownRedWins = totalEncounters > 0 ? h2hRedWins : redCareerWins;
    final int shownBlueWins =
        totalEncounters > 0 ? h2hBlueWins : blueCareerWins;

    final blueUserId = blue['userId']?.toString().trim() ?? '';
    final canMessageOpponent =
        blueUserId.isNotEmpty && blueUserId != (selfUserId ?? '');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.cardBorder, width: 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(Icons.history_edu_outlined,
                        size: 16, color: tokens.primaryAccent),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'OFFICIAL SERIES LEDGER',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 11,
                          color: tokens.primaryAccent,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TabularMetricText(
                '$totalEncounters ENCOUNTER${totalEncounters == 1 ? '' : 'S'}',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: tokens.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TabularMetricText(
                      '$shownRedWins WIN${shownRedWins == 1 ? '' : 'S'}',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: tokens.combatCrimson,
                      ),
                    ),
                    const SizedBox(height: 2),
                    TabularMetricText(
                      'CAREER: ${redCareerWins}W - ${redCareerLosses}L',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      totalEncounters == 0 ? 'FIRST ENCOUNTER' : 'SERIES RECORD',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: tokens.textSecondary,
                        letterSpacing: 0.5,
                      ),
                    ),
                    if (totalEncounters > 0) ...[
                      const SizedBox(height: 2),
                      TabularMetricText(
                        'H2H: $h2hRedWins - $h2hBlueWins',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.primaryAccentLight,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    TabularMetricText(
                      '$shownBlueWins WIN${shownBlueWins == 1 ? '' : 'S'}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: tokens.combatSteelBlue,
                      ),
                    ),
                    const SizedBox(height: 2),
                    TabularMetricText(
                      'CAREER: ${blueCareerWins}W - ${blueCareerLosses}L',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(color: tokens.cardBorder, height: 1, thickness: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('tape_swap_red_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.combatCrimson,
                    side: BorderSide(
                      color: tokens.combatCrimson.withValues(alpha: 0.48),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: () => _showAthletePickerSheet(isRedCorner: true),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                  label: const Text(
                    'SWAP RED',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('tape_swap_blue_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.combatSteelBlue,
                    side: BorderSide(
                      color: tokens.combatSteelBlue.withValues(alpha: 0.48),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: () => _showAthletePickerSheet(isRedCorner: false),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                  label: const Text(
                    'SWAP BLUE',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (hasPairedAthletes) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey<String>('tape_share_matchup_card_btn'),
              style: OutlinedButton.styleFrom(
                foregroundColor: tokens.primaryAccent,
                side: BorderSide(
                  color: tokens.primaryAccent.withValues(alpha: 0.55),
                ),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
              onPressed: () => _openShareMatchupCard(
                red: red,
                blue: blue,
                redElo: redElo,
                blueElo: blueElo,
                redWinRate: redWinRate,
                blueWinRate: blueWinRate,
                favorability: favorability,
              ),
              icon: const Icon(Icons.ios_share_rounded, size: 16),
              label: const Text(
                'SHARE MATCHUP CARD',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
          if (canMessageOpponent) ...[
            const SizedBox(height: 10),
            CrystalActionButton(
              key: const ValueKey('tape_message_opponent_button'),
              label: _isOpeningChat ? 'OPENING CHAT...' : 'MESSAGE OPPONENT',
              icon: Icons.mail_outline_rounded,
              accentColor: tokens.primaryAccent,
              expand: true,
              isLoading: _isOpeningChat,
              onPressed: () => _messageOpponent(blue),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showAthletePickerSheet({required bool isRedCorner}) async {
    HapticFeedback.selectionClick();
    final tokens = ArmSphereThemeTokens.of(context);
    final selfId = ref.read(athleteProfileProvider).valueOrNull?['id']?.toString();
    final oppositeCornerId = isRedCorner
        ? (_selectedAthleteId2 ?? widget.athleteId2)
        : (_selectedAthleteId1 ?? widget.athleteId1 ?? selfId);

    final selectedId = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: tokens.modalSurface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: tokens.cardBorder, width: 1.0),
      ),
      builder: (_) => _AthletePickerModalSheet(
        isRedCorner: isRedCorner,
        oppositeCornerId: oppositeCornerId,
      ),
    );

    if (!mounted || selectedId == null || selectedId.isEmpty) return;
    setState(() {
      if (isRedCorner) {
        _selectedAthleteId1 = selectedId;
      } else {
        _selectedAthleteId2 = selectedId;
      }
    });
  }
}

class _AthletePickerModalSheet extends ConsumerStatefulWidget {
  final bool isRedCorner;
  final String? oppositeCornerId;

  const _AthletePickerModalSheet({
    required this.isRedCorner,
    required this.oppositeCornerId,
  });

  @override
  ConsumerState<_AthletePickerModalSheet> createState() =>
      _AthletePickerModalSheetState();
}

class _AthletePickerModalSheetState
    extends ConsumerState<_AthletePickerModalSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() => _runSearch(''));
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final list =
          await ref.read(athleteRepositoryProvider).searchAthletes(query.trim());
      if (mounted) {
        setState(() {
          _results = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final cornerLabel = widget.isRedCorner ? 'RED CORNER' : 'BLUE CORNER';
    final cornerColor =
        widget.isRedCorner ? tokens.combatCrimson : tokens.combatSteelBlue;
    final defaultFighterAsset = ArmSphereAssetResolver.resolve(
      ArmSphereVisualSlot.defaultFighterAvatar,
      tokens.visualTheme,
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => CrystalModalSheet.unfocusActiveInput(context),
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SizedBox(
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'SELECT $cornerLabel CONTENDER',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: cornerColor,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, size: 18, color: tokens.textMuted),
                    onPressed: () {
                      CrystalModalSheet.unfocusActiveInput(context);
                      Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _searchCtrl,
                onTapOutside: (_) =>
                    CrystalModalSheet.unfocusActiveInput(context),
                onChanged: _runSearch,
                decoration: CrystalModalSheet.inputDecoration(
                  labelText: 'Search Athlete',
                  hintText: 'Search federation athletes by name...',
                  prefixIcon: Icons.search,
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _loading
                    ? Center(
                        child: CircularProgressIndicator(
                          color: tokens.primaryAccent,
                        ),
                      )
                    : _results.isEmpty
                        ? Center(
                            child: Text(
                              'No matching athletes found',
                              style: TextStyle(
                                color: tokens.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _results.length,
                            separatorBuilder: (_, __) => Divider(
                              height: 1,
                              color: tokens.cardBorder,
                            ),
                            itemBuilder: (_, idx) {
                              final item = _results[idx];
                              final id = item['id']?.toString() ??
                                  item['athleteId']?.toString() ??
                                  '';
                              final name = item['displayName']?.toString() ??
                                  'Athlete';
                              final wc =
                                  item['weightClass']?.toString() ?? 'Open';
                              final prov = item['province']?.toString() ?? '';
                              final rElo =
                                  (item['rightArmElo'] as num?)?.toInt() ??
                                      (item['eloRating'] as num?)?.toInt() ??
                                      1000;
                              final rawUrl =
                                  (item['profilePhoto'] ?? item['avatarUrl'])
                                      ?.toString()
                                      .trim();
                              final hasUrl =
                                  rawUrl != null && rawUrl.isNotEmpty;
                              return ListTile(
                                dense: true,
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                leading: ArmSphereImage.avatar(
                                  imageUrl: hasUrl ? rawUrl : null,
                                  assetPath:
                                      hasUrl ? null : defaultFighterAsset,
                                  initial: name,
                                  size: 36,
                                  fallbackAsset: ArmSphereAssets.defaultAvatar,
                                  semanticLabel: name,
                                ),
                                title: StaticSafeNameText(
                                  name,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: tokens.textPure,
                                  ),
                                ),
                                subtitle: Text(
                                  [wc, if (prov.isNotEmpty) prov].join(' • '),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                                trailing: TabularMetricText(
                                  '$rElo ELO',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                    color: cornerColor,
                                  ),
                                ),
                                onTap: () {
                                  if (id.isEmpty) return;
                                  if (widget.oppositeCornerId != null &&
                                      widget.oppositeCornerId == id) {
                                    SensoryFeedbackService.instance
                                        .triggerHaptic(HapticFeedbackType.heavy);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      CrystalSnackBar(
                                        content: const Text(
                                          'Select a different athlete than the opposite corner contender.',
                                        ),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                    return;
                                  }
                                  SensoryFeedbackService.instance
                                      .triggerHaptic(HapticFeedbackType.medium);
                                  Navigator.of(context).pop(id);
                                },
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LeftDiagonalClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.moveTo(0, 0);
    path.lineTo(size.width * 0.58, 0);
    path.lineTo(size.width * 0.42, size.height);
    path.lineTo(0, size.height);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _RightDiagonalClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.moveTo(size.width * 0.58, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width, size.height);
    path.lineTo(size.width * 0.42, size.height);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _LaserDividerPainter extends CustomPainter {
  final double progress;
  final Color laserColor;

  _LaserDividerPainter({required this.progress, required this.laserColor});

  @override
  void paint(Canvas canvas, Size size) {
    final start = Offset(size.width * 0.58, 0);
    final end = Offset(size.width * 0.42, size.height);

    final currentEnd = Offset(
      start.dx + (end.dx - start.dx) * progress,
      start.dy + (end.dy - start.dy) * progress,
    );

    final bloomPaint = Paint()
      ..color = laserColor.withValues(alpha: 0.45)
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(start, currentEnd, bloomPaint);

    final corePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(start, currentEnd, corePaint);
  }

  @override
  bool shouldRepaint(covariant _LaserDividerPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.laserColor != laserColor;
  }
}

/// Categorical stance-lane diagram strictly representing each athlete's
/// **declared pull style** (`OUTSIDE` / `INSIDE` / `DIRECT` / `OPEN` / unset).
/// Does NOT draw curved magnitudes or imply measured table force.
class _TacticalArchetypeIndicatorPainter extends CustomPainter {
  final double progress;
  final String? redStyle;
  final String? blueStyle;
  final Color redColor;
  final Color blueColor;
  final Color axisColor;

  const _TacticalArchetypeIndicatorPainter({
    required this.progress,
    required this.redStyle,
    required this.blueStyle,
    required this.redColor,
    required this.blueColor,
    required this.axisColor,
  });

  /// Returns discrete categorical lane offset: -1 (outside/high), +1 (inside/low),
  /// 0 (center/direct or unspecified).
  int _laneForStyle(String? style) {
    final s = (style ?? '').trim().toUpperCase();
    if (s.contains('TOPROLL') || s.contains('TOP ROLL') || s.contains('POST') || s.contains('KING') || s.contains('OPEN')) {
      return -1;
    }
    if (s.contains('HOOK') || s.contains('SUPINAT')) {
      return 1;
    }
    return 0;
  }

  bool _isSpecified(String? style) {
    final s = (style ?? '').trim().toUpperCase();
    return s.isNotEmpty && s != 'UNSPECIFIED' && s != 'UNKNOWN';
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final p = progress.clamp(0.0, 1.0);
    final midX = size.width * 0.5;
    final midY = size.height * 0.5;

    final axisPaint = Paint()
      ..color = axisColor.withValues(alpha: 0.6)
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), axisPaint);

    // Subtle center fulcrum tick
    canvas.drawLine(
      Offset(midX, midY - 5),
      Offset(midX, midY + 5),
      Paint()
        ..color = axisColor.withValues(alpha: 0.9)
        ..strokeWidth = 1.4,
    );

    void drawMarker({
      required bool isLeft,
      required String? style,
      required Color color,
    }) {
      final known = _isSpecified(style);
      final lane = known ? _laneForStyle(style) : 0;
      final markerY = midY + lane * (size.height * 0.28);
      final edgeX = isLeft ? 8.0 : size.width - 8.0;
      final targetX = isLeft ? midX - 24.0 : midX + 24.0;
      final currentX = edgeX + (targetX - edgeX) * p;

      final linePaint = Paint()
        ..color = color.withValues(alpha: known ? 0.72 : 0.28)
        ..strokeWidth = known ? 1.6 : 1.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(edgeX, markerY), Offset(currentX, markerY), linePaint);

      final dotPaint = Paint()
        ..color = color.withValues(alpha: known ? 0.95 : 0.35)
        ..style = known ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 1.2;
      canvas.drawCircle(Offset(currentX, markerY), 3.0, dotPaint);
    }

    drawMarker(isLeft: true, style: redStyle, color: redColor);
    drawMarker(isLeft: false, style: blueStyle, color: blueColor);
  }

  @override
  bool shouldRepaint(covariant _TacticalArchetypeIndicatorPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.redStyle != redStyle ||
      oldDelegate.blueStyle != blueStyle ||
      oldDelegate.redColor != redColor ||
      oldDelegate.blueColor != blueColor;
}
