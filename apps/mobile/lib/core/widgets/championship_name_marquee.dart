import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../features/athlete/models/physical_biometrics.dart';
import '../theme/app_theme.dart';
import 'crystal_slash_painter.dart';

/// Broadcast Nameplate for Athlete & Event Titles (WO-07 Anti-Marquee).
///
/// Renders crisp, static responsive typography without horizontal auto-scrolling
/// ticker loops, timers, or per-row GPU shader masks. Preserves the legacy
/// constructor parameters (`velocityPxPerSecond`, `startPause`, `endPause`) for
/// drop-in compatibility across existing call sites.
class ChampionshipNameMarquee extends StatelessWidget {
  final String text;
  final TextStyle style;
  final TextAlign textAlign;
  final int maxLines;
  final double velocityPxPerSecond;
  final Duration startPause;
  final Duration endPause;

  ChampionshipNameMarquee({
    super.key,
    String? text,
    String? name,
    required this.style,
    this.textAlign = TextAlign.start,
    this.maxLines = 1,
    this.velocityPxPerSecond = 26.0,
    this.startPause = const Duration(milliseconds: 1800),
    this.endPause = const Duration(milliseconds: 1400),
  })  : text = text ?? name ?? '',
        assert(text != null || name != null,
            'Either text or name must be provided');

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: style,
      maxLines: maxLines,
      softWrap: maxLines > 1,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
    );
  }
}

/// Data model for a single biometric or specification card in [BiometricsHorizontalCarousel].
class BiometricMetricSpec {
  final String? fieldKey;
  final String tag;
  final String label;
  final String value;
  final String? unit;
  final IconData icon;
  final Color accentColor;
  final bool isWide;

  const BiometricMetricSpec({
    this.fieldKey,
    required this.tag,
    required this.label,
    required this.value,
    this.unit,
    required this.icon,
    this.accentColor = AppTheme.goldPrimary,
    this.isWide = false,
  });
}

/// Interactive Swipeable Horizontal Carousel for Athlete Biometrics & Specifications.
///
/// Replaces cramped single-row boxes with spacious Forged-Crystal Telemetry Cards
/// that the user can smoothly swipe across with their finger, complete with a
/// live progress track indicator and precision caliper graduation ticks.
class BiometricsHorizontalCarousel extends StatefulWidget {
  final Map<String, dynamic> profile;
  final VoidCallback? onEditTap;
  final void Function(String fieldKey)? onFieldTap;
  final MeasurementUnitSystem unitSystem;
  final bool showAllBiometricSlots;

  const BiometricsHorizontalCarousel({
    super.key,
    required this.profile,
    this.onEditTap,
    this.onFieldTap,
    this.unitSystem = MeasurementUnitSystem.metric,
    this.showAllBiometricSlots = true,
  });

  @override
  State<BiometricsHorizontalCarousel> createState() =>
      _BiometricsHorizontalCarouselState();
}

class _BiometricsHorizontalCarouselState
    extends State<BiometricsHorizontalCarousel> {
  final ScrollController _scrollController = ScrollController();
  double _scrollFraction = 0.0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final nextFraction = maxExtent > 0
        ? (_scrollController.offset / maxExtent).clamp(0.0, 1.0)
        : 0.0;
    if ((nextFraction - _scrollFraction).abs() > 0.01 && mounted) {
      setState(() {
        _scrollFraction = nextFraction;
      });
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  double? _parsePositiveDouble(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) {
      final v = raw.toDouble();
      return v.isFinite && v > 0 ? v : null;
    }
    final parsed = double.tryParse(raw.toString().trim());
    return (parsed != null && parsed.isFinite && parsed > 0) ? parsed : null;
  }

  List<BiometricMetricSpec> _buildMetricsList(
    Map<String, dynamic> profile,
    ArmSphereThemeTokens tokens,
  ) {
    final measurements = profile['measurements'] as Map<String, dynamic>?;
    final biometrics = profile['biometrics'] as Map<String, dynamic>?;
    final bioRecord = PhysicalBiometricsRecord.fromProfileMap(profile);
    final unit = widget.unitSystem;
    final lengthUnit = PhysicalUnitConverter.lengthUnitLabel(unit);
    final weightUnit = PhysicalUnitConverter.weightUnitLabel(unit);

    final rawWeightKg = _parsePositiveDouble(
      profile['weightKg'] ??
          profile['weight'] ??
          measurements?['weight'] ??
          biometrics?['weightKg'],
    );
    final rawHeightCm = _parsePositiveDouble(
      profile['heightCm'] ??
          profile['height'] ??
          measurements?['height'] ??
          biometrics?['heightCm'],
    );
    final rawReachCm = _parsePositiveDouble(
      profile['reachCm'] ??
          profile['reach'] ??
          measurements?['reach'] ??
          biometrics?['reachCm'],
    );
    final rawDominance = (profile['armDominance'] ??
            profile['dominantArm'] ??
            biometrics?['dominantArm'])
        ?.toString()
        .trim();
    final rawWeightClass = profile['weightClass']?.toString().trim();
    final rawDivision = profile['division']?.toString().trim();

    String formatHandOfPlay(String? dom) {
      if (dom == null || dom.isEmpty) return 'RIGHT / LEFT';
      final upper = dom.toUpperCase();
      if (upper == 'BOTH' || upper == 'AMBIDEXTROUS') return 'AMBIDEXTROUS';
      if (upper == 'LEFT' || upper == 'LEFT ARM') return 'LEFT ARM';
      if (upper == 'RIGHT' || upper == 'RIGHT ARM') return 'RIGHT ARM';
      return upper;
    }

    String formatLengthValue(double? canonicalCm) {
      final converted = PhysicalUnitConverter.cmToDisplay(canonicalCm, unit);
      if (converted == null) return 'Not set';
      return converted == converted.roundToDouble()
          ? converted.toStringAsFixed(0)
          : converted.toStringAsFixed(1);
    }

    String formatWeightValue(double? canonicalKg) {
      final converted = PhysicalUnitConverter.kgToDisplay(canonicalKg, unit);
      if (converted == null) return 'Not set';
      return converted == converted.roundToDouble()
          ? converted.toStringAsFixed(0)
          : converted.toStringAsFixed(1);
    }

    BiometricMetricSpec buildAnthropometricCard({
      required String fieldKey,
      required String tag,
      required String label,
      required double? canonicalCm,
      required IconData icon,
      required Color accentColor,
    }) {
      final hasVal = canonicalCm != null && canonicalCm > 0;
      return BiometricMetricSpec(
        fieldKey: fieldKey,
        tag: tag,
        label: label,
        value: formatLengthValue(canonicalCm),
        unit: hasVal ? lengthUnit : null,
        icon: icon,
        accentColor: accentColor,
      );
    }

    final List<BiometricMetricSpec> items = [
      BiometricMetricSpec(
        fieldKey: 'dominantArm',
        tag: 'HAND OF PLAY',
        label: 'Arm Dominance',
        value: formatHandOfPlay(rawDominance),
        icon: Icons.front_hand_outlined,
        accentColor: tokens.primaryAccent,
        isWide: true,
      ),
      BiometricMetricSpec(
        fieldKey: 'weight',
        tag: 'MASS',
        label: 'Body Weight',
        value: formatWeightValue(rawWeightKg),
        unit: rawWeightKg != null ? weightUnit : null,
        icon: Icons.monitor_weight_outlined,
        accentColor: tokens.combatCrimson,
      ),
      BiometricMetricSpec(
        fieldKey: 'height',
        tag: 'STATURE',
        label: 'Standing Height',
        value: formatLengthValue(rawHeightCm),
        unit: rawHeightCm != null ? lengthUnit : null,
        icon: Icons.height_rounded,
        accentColor: tokens.combatSteelBlue,
      ),
      BiometricMetricSpec(
        fieldKey: 'reach',
        tag: 'REACH',
        label: 'Standing Reach',
        value: formatLengthValue(rawReachCm),
        unit: rawReachCm != null ? lengthUnit : null,
        icon: Icons.open_in_full_rounded,
        accentColor: tokens.primaryAccent,
      ),
      BiometricMetricSpec(
        fieldKey: 'weightClass',
        tag: 'CATEGORY',
        label: rawDivision != null && rawDivision.isNotEmpty
            ? '$rawDivision Class'
            : 'Weight Class',
        value: rawWeightClass != null && rawWeightClass.isNotEmpty
            ? (rawWeightClass.length > 1
                ? '${rawWeightClass[0].toUpperCase()}${rawWeightClass.substring(1).toLowerCase()}'
                : rawWeightClass.toUpperCase())
            : 'Open',
        icon: Icons.shield_outlined,
        accentColor: tokens.semanticEmerald,
      ),
      if (widget.showAllBiometricSlots || bioRecord.forearmCircumference != null)
        buildAnthropometricCard(
          fieldKey: 'forearmCircumference',
          tag: 'LEVERAGE',
          label: 'Forearm Circumference',
          canonicalCm: bioRecord.forearmCircumference,
          icon: Icons.fitness_center_rounded,
          accentColor: tokens.combatCrimson,
        ),
      if (widget.showAllBiometricSlots || bioRecord.bicepCircumference != null)
        buildAnthropometricCard(
          fieldKey: 'bicepCircumference',
          tag: 'POWER',
          label: 'Bicep Circumference',
          canonicalCm: bioRecord.bicepCircumference,
          icon: Icons.bolt_rounded,
          accentColor: tokens.primaryAccent,
        ),
      if (widget.showAllBiometricSlots || bioRecord.handLength != null)
        buildAnthropometricCard(
          fieldKey: 'handLength',
          tag: 'GRIP LENGTH',
          label: 'Hand Length',
          canonicalCm: bioRecord.handLength,
          icon: Icons.pan_tool_alt_outlined,
          accentColor: tokens.combatSteelBlue,
        ),
      if (widget.showAllBiometricSlots || bioRecord.handWidth != null)
        buildAnthropometricCard(
          fieldKey: 'handWidth',
          tag: 'GRIP WIDTH',
          label: 'Hand Width',
          canonicalCm: bioRecord.handWidth,
          icon: Icons.swap_horiz_rounded,
          accentColor: tokens.semanticEmerald,
        ),
      if (widget.showAllBiometricSlots || bioRecord.palmLength != null)
        buildAnthropometricCard(
          fieldKey: 'palmLength',
          tag: 'CUP DEPTH',
          label: 'Palm Length',
          canonicalCm: bioRecord.palmLength,
          icon: Icons.back_hand_outlined,
          accentColor: tokens.primaryAccent,
        ),
      if (widget.showAllBiometricSlots || bioRecord.armSpan != null)
        buildAnthropometricCard(
          fieldKey: 'armSpan',
          tag: 'WINGSPAN',
          label: 'Arm Span',
          canonicalCm: bioRecord.armSpan,
          icon: Icons.straighten_rounded,
          accentColor: tokens.combatSteelBlue,
        ),
    ];

    return items;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final metrics = _buildMetricsList(widget.profile, tokens);
    final bioRecord = PhysicalBiometricsRecord.fromProfileMap(widget.profile);
    final latestWeighIn = OfficialWeighInRecord.tryFromDynamic(
      widget.profile['latestOfficialWeighIn'],
    );
    final bool isOfficiallyVerified = bioRecord.isOfficiallyVerified;
    final bool isPendingSync = widget.profile['biometricsPendingSync'] == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, right: 2, bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    (isOfficiallyVerified
                            ? tokens.semanticEmerald
                            : tokens.combatSteelBlue)
                        .withValues(alpha: 0.14),
                    tokens.recessedSurface,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: (isOfficiallyVerified
                            ? tokens.semanticEmerald
                            : tokens.combatSteelBlue)
                        .withValues(alpha: 0.44),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isOfficiallyVerified
                          ? Icons.verified_rounded
                          : Icons.edit_note_rounded,
                      size: 12,
                      color: isOfficiallyVerified
                          ? tokens.semanticEmerald
                          : tokens.combatSteelBlue,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isOfficiallyVerified
                          ? (bioRecord.verifiedByName != null &&
                                  bioRecord.verifiedByName!.isNotEmpty
                              ? 'TAPE VERIFIED (${bioRecord.verifiedByName!.toUpperCase()})'
                              : 'OFFICIALLY VERIFIED TAPE')
                          : 'SELF-REPORTED TAPE',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: isOfficiallyVerified
                            ? tokens.semanticEmerald
                            : tokens.combatSteelBlue,
                      ),
                    ),
                  ],
                ),
              ),
              if (latestWeighIn != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      tokens.primaryAccent.withValues(alpha: 0.14),
                      tokens.recessedSurface,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.44),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.scale_rounded,
                        size: 11,
                        color: tokens.primaryAccent,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'EVENT WEIGH-IN: ${PhysicalUnitConverter.formatWeight(latestWeighIn.weightKg, widget.unitSystem)}'
                        '${latestWeighIn.eventTitle != null ? ' • ${latestWeighIn.eventTitle}' : ''}',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: tokens.primaryAccent,
                        ),
                      ),
                    ],
                  ),
                ),
              if (isPendingSync)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tokens.semanticAmber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: tokens.semanticAmber.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.cloud_upload_outlined,
                        size: 11,
                        color: tokens.semanticAmber,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'PENDING SYNC',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: tokens.semanticAmber,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 114,
          child: ListView.separated(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 2),
            itemCount: metrics.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final spec = metrics[index];
              final VoidCallback? cardTap;
              if (widget.onFieldTap != null && spec.fieldKey != null) {
                cardTap = () => widget.onFieldTap!(spec.fieldKey!);
              } else {
                cardTap = widget.onEditTap;
              }
              return _BiometricCarouselCard(
                spec: spec,
                onTap: cardTap,
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        // Subtle interactive swipe telemetry bar & hint
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Icon(
                Icons.swipe_rounded,
                size: 12,
                color: tokens.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                'SWIPE TELEMETRY',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                  color: tokens.textMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final double trackW = constraints.maxWidth;
                    final double thumbW = math.max(28.0, trackW * 0.32);
                    final double maxOffset = math.max(0.0, trackW - thumbW);
                    return Container(
                      height: 3.5,
                      decoration: BoxDecoration(
                        color: tokens.cardBorder,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Transform.translate(
                          offset: Offset(maxOffset * _scrollFraction, 0),
                          child: Container(
                            width: thumbW,
                            height: 3.5,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  tokens.combatCrimson,
                                  tokens.primaryAccent,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(99),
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
      ],
    );
  }
}

class _BiometricCarouselCard extends StatelessWidget {
  final BiometricMetricSpec spec;
  final VoidCallback? onTap;

  const _BiometricCarouselCard({
    required this.spec,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final bool isCompactScreen = screenWidth < 360;
    final double cardWidth = spec.isWide
        ? (isCompactScreen ? 156.0 : 172.0)
        : (isCompactScreen ? 136.0 : 148.0);
    final bool isUnset = spec.value.trim().toLowerCase() == 'not set';

    final cardContent = Container(
      width: cardWidth,
      decoration: BoxDecoration(
        color: tokens.denseCardSurface,
        gradient: tokens.cardGlassGradient,
        borderRadius: BorderRadius.circular(16),
        boxShadow: tokens.cardElevationShadows,
        border: Border.all(
          color: tokens.isForgedMythic
              ? tokens.cardBorder
              : (isUnset
                  ? tokens.primaryAccent.withValues(alpha: 0.36)
                  : tokens.cardBorder),
          width: 1.0,
        ),
      ),
      child: CrystalSlashWrapper.crossedCard(
        borderRadius: BorderRadius.circular(16),
        watermark: ForgedWatermarkType.caliperTicks,
        paintOpticalLens: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Top row: micro tag + icon badge
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      spec.tag,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9.0,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: spec.accentColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    spec.icon,
                    size: 14,
                    color: spec.accentColor.withValues(alpha: 0.9),
                  ),
                ],
              ),
              // Center row: primary metric value + optional unit
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: isUnset && onTap != null
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.add_circle_outline_rounded,
                                size: 15,
                                color: tokens.primaryAccent,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  'Tap to record',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.0,
                                    color: tokens.primaryAccentLight,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  spec.value,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: spec.isWide ? 15.5 : 21.0,
                                    letterSpacing: spec.isWide ? 0.3 : -0.3,
                                    color: isUnset
                                        ? tokens.textMuted
                                        : tokens.textPure,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ],
                                    shadows: tokens.adaptiveTextShadows,
                                  ),
                                ),
                                if (spec.unit != null) ...[
                                  const SizedBox(width: 3),
                                  Text(
                                    spec.unit!,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.0,
                                      color: spec.accentColor,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
                ],
              ),
              // Bottom row: descriptive label above caliper ruler ticks
              Text(
                spec.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontBody,
                  fontSize: 11.0,
                  fontWeight: FontWeight.w500,
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (onTap == null) return cardContent;
    return Semantics(
      button: true,
      label: isUnset ? 'Add ${spec.label}' : 'Edit ${spec.label}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: cardContent,
        ),
      ),
    );
  }
}
