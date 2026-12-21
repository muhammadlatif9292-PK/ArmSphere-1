import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../motion_lab_models.dart';

/// Variants for the `Cards` experiment stage.
const List<MotionLabVariantOption> kCardsLabVariants = <MotionLabVariantOption>[
  MotionLabVariantOption(
    code: 'A',
    label: 'Quiet Fade-Lift',
    readout: MotionLabReadout(
      curveName: 'easeOutCubic',
      baseDurationMs: 260,
      hapticLabel: 'selectionClick',
    ),
  ),
  MotionLabVariantOption(
    code: 'B',
    label: 'Iron Settle',
    isRecommended: true,
    readout: MotionLabReadout(
      curveName: 'Cubic(0.16,1,0.3,1)',
      baseDurationMs: 300,
      hapticLabel: 'selectionClick',
      note: '8px drop, zero bounce',
    ),
  ),
  MotionLabVariantOption(
    code: 'C',
    label: 'Row Cascade',
    readout: MotionLabReadout(
      curveName: 'Cubic(0.16,1,0.3,1)',
      baseDurationMs: 300,
      hapticLabel: 'selectionClick',
      note: '35ms stagger',
    ),
  ),
];

enum _CardPressStyle {
  opacityDim('Opacity Dim'),
  lightWell('Compression + Light Well'),
  bevelSweep('Gold Bevel Sweep');

  final String label;
  const _CardPressStyle(this.label);
}

/// Mock Arena Hero + 4 Leaderboard rows demonstrating entrance physics
/// and press feedback treatments.
class CardsMotionExperiment extends StatefulWidget {
  final MotionLabConfig config;

  const CardsMotionExperiment({super.key, required this.config});

  @override
  State<CardsMotionExperiment> createState() => _CardsMotionExperimentState();
}

class _CardsMotionExperimentState extends State<CardsMotionExperiment>
    with TickerProviderStateMixin {
  static const List<({String name, String region, String elo, ArmSphereAvatarRingState ring})>
      _mockRows = [
    (name: 'Haris Mahmood', region: 'Punjab • 85kg', elo: '1124', ring: ArmSphereAvatarRingState.verifiedAthleteAndReferee),
    (name: 'Bilal Qureshi', region: 'Islamabad • 85kg', elo: '1089', ring: ArmSphereAvatarRingState.verifiedAthlete),
    (name: 'Usman Tariq', region: 'Sindh • 78kg', elo: '1047', ring: ArmSphereAvatarRingState.verifiedAthlete),
    (name: 'Danish Raza', region: 'KPK • 95kg', elo: '1002', ring: ArmSphereAvatarRingState.unverifiedAthlete),
  ];

  late final AnimationController _entranceController;
  late final AnimationController _sweepController;
  _CardPressStyle _pressStyle = _CardPressStyle.lightWell;
  bool _heroPressed = false;
  Offset _touchLocal = const Offset(0.5, 0.5);

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );
    _sweepController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _playEntrance();
  }

  @override
  void didUpdateWidget(covariant CardsMotionExperiment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.replayToken != widget.config.replayToken ||
        oldWidget.config.variantIndex != widget.config.variantIndex) {
      _playEntrance();
    }
  }

  void _playEntrance() {
    final baseMs = widget.config.variantIndex == 0
        ? 260
        : (widget.config.variantIndex == 1 ? 300 : 480);
    _entranceController.duration = widget.config.scaleDuration(baseMs);
    if (widget.config.effectiveReducedMotion) {
      _entranceController.value = 1.0;
    } else {
      _entranceController.forward(from: 0.0);
    }
  }

  void _handleHeroTapDown(TapDownDetails details, BoxConstraints constraints) {
    final w = constraints.maxWidth <= 0 ? 1.0 : constraints.maxWidth;
    final h = constraints.maxHeight <= 0 ? 1.0 : constraints.maxHeight;
    setState(() {
      _heroPressed = true;
      _touchLocal = Offset(
        (details.localPosition.dx / w).clamp(0.0, 1.0),
        (details.localPosition.dy / h).clamp(0.0, 1.0),
      );
    });
    if (_pressStyle == _CardPressStyle.bevelSweep &&
        !widget.config.effectiveReducedMotion) {
      _sweepController.duration = widget.config.scaleDuration(360);
      _sweepController.forward(from: 0.0);
    }
    widget.config.triggerSelectionHaptic();
  }

  void _handleHeroTapEnd() {
    if (_heroPressed) {
      setState(() => _heroPressed = false);
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _sweepController.dispose();
    super.dispose();
  }

  Widget _animateSlot({
    required int index,
    required Widget child,
  }) {
    final variant = widget.config.variantIndex;
    return AnimatedBuilder(
      animation: _entranceController,
      builder: (context, inner) {
        if (widget.config.effectiveReducedMotion) return inner!;
        final raw = _entranceController.value;
        double progress;
        if (variant == 2) {
          final start = (index * 0.09).clamp(0.0, 0.55);
          final end = (start + 0.55).clamp(start + 0.01, 1.0);
          progress = ((raw - start) / (end - start)).clamp(0.0, 1.0);
        } else {
          progress = raw;
        }
        final curved = variant == 0
            ? Curves.easeOutCubic.transform(progress)
            : MotionLabCurves.ironSettle.transform(progress);
        final amp = widget.config.scaleAmp(variant == 0 ? 10.0 : -8.0);
        final dy = amp * (1.0 - curved);
        return Opacity(
          opacity: curved.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, dy),
            child: inner,
          ),
        );
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final pressDuration = widget.config.scaleDuration(140);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Press sub-toggle pills
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _CardPressStyle.values.map((style) {
            return MotionLabPill(
              buttonKey: ValueKey<String>('cards_press_${style.name}'),
              label: style.label,
              selected: _pressStyle == style,
              onTap: () => setState(() => _pressStyle = style),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),

        // Mock Arena Hero Card
        _animateSlot(
          index: 0,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                key: const ValueKey('cards_hero_card'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _handleHeroTapDown(d, constraints),
                onTapUp: (_) => _handleHeroTapEnd(),
                onTapCancel: _handleHeroTapEnd,
                child: AnimatedScale(
                  scale: (!widget.config.effectiveReducedMotion &&
                          _heroPressed &&
                          _pressStyle == _CardPressStyle.lightWell)
                      ? 0.98
                      : 1.0,
                  duration: pressDuration,
                  curve: MotionLabCurves.strapCinch,
                  child: AnimatedOpacity(
                    opacity: (_heroPressed &&
                            _pressStyle == _CardPressStyle.opacityDim)
                        ? 0.72
                        : 1.0,
                    duration: pressDuration,
                    child: Stack(
                      children: [
                        ForgedSurfaceCard(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              const MythicFighterAvatar(
                                initial: 'U',
                                size: 46,
                                useDefaultSilhouetteWhenEmpty: true,
                                ringState: ArmSphereAvatarRingState.verifiedAthlete,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    StaticSafeNameText(
                                      'Usman Tariq',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPure,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Right Arm • 78kg Senior • Ranked #3',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontBody,
                                        fontSize: 11,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              TabularMetricText(
                                '1047',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.primaryAccentLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Local Touch Light Well radial sheen
                        if (_pressStyle == _CardPressStyle.lightWell &&
                            _heroPressed &&
                            !widget.config.effectiveReducedMotion)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: RadialGradient(
                                      center: Alignment(
                                        _touchLocal.dx * 2 - 1,
                                        _touchLocal.dy * 2 - 1,
                                      ),
                                      radius: 0.95,
                                      colors: [
                                        tokens.primaryAccentLight.withValues(alpha: 0.24),
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        // One-Time Gold Bevel Sweep
                        if (_pressStyle == _CardPressStyle.bevelSweep)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                                child: AnimatedBuilder(
                                  animation: _sweepController,
                                  builder: (context, _) {
                                    final t = _sweepController.value;
                                    if (t <= 0.0 || t >= 1.0) {
                                      return const SizedBox.shrink();
                                    }
                                    final x = -1.6 + t * 3.2;
                                    return DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment(x - 0.35, -0.5),
                                          end: Alignment(x + 0.35, 0.5),
                                          colors: [
                                            Colors.transparent,
                                            tokens.primaryAccentLight.withValues(alpha: 0.28),
                                            Colors.transparent,
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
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
        const SizedBox(height: 8),

        // 4 Mock Leaderboard rows
        ...List.generate(_mockRows.length, (i) {
          final row = _mockRows[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _animateSlot(
              index: i + 1,
              child: ForgedSurfaceCard(
                dense: true,
                borderRadius: 12,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      child: TabularMetricText(
                        '#${i + 1}',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: i == 0
                              ? tokens.primaryAccentLight
                              : tokens.textMuted,
                        ),
                      ),
                    ),
                    MythicFighterAvatar(
                      initial: row.name[0],
                      size: 28,
                      useDefaultSilhouetteWhenEmpty: true,
                      ringState: row.ring,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.textPure,
                            ),
                          ),
                          Text(
                            row.region,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontBody,
                              fontSize: 10,
                              color: tokens.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TabularMetricText(
                      row.elo,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}
