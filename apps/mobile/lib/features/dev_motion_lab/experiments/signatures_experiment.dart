import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../motion_lab_models.dart';

/// Variants for the `Signatures` experiment stage.
const List<MotionLabVariantOption> kSignaturesLabVariants =
    <MotionLabVariantOption>[
  MotionLabVariantOption(
    code: 'A',
    label: 'Primary',
    isRecommended: true,
    readout: MotionLabReadout(
      curveName: 'Cubic(0.16,1,0.3,1)',
      baseDurationMs: 550,
      hapticLabel: 'mediumImpact',
      note: 'Signature physics',
    ),
  ),
  MotionLabVariantOption(
    code: 'B',
    label: 'Alternate',
    readout: MotionLabReadout(
      curveName: 'easeOutCubic',
      baseDurationMs: 450,
      hapticLabel: 'heavyImpact',
      note: 'Rim / Chalk / Foil',
    ),
  ),
  MotionLabVariantOption(
    code: 'C',
    label: 'Minimal',
    readout: MotionLabReadout(
      curveName: 'static / fade',
      baseDurationMs: 220,
      hapticLabel: 'Off',
      note: 'Restrained fallback',
    ),
  ),
];

enum _SignatureDemo {
  faceOff('Face-Off'),
  pinSlam('Pin Slam'),
  chalkPr('PR Lock'),
  foilPass('Foil Pass');

  final String label;
  const _SignatureDemo(this.label);
}

/// 4 signature table-physics demonstrations:
/// 1. `Grip-Axis Face-Off` (`550 ms`)
/// 2. `Pin-Pad Slam` (`600 ms`)
/// 3. `Chalk Puff PR Lock` (`450 ms`, NO particles in A, subtle 5-mote puff in B)
/// 4. `Credential Foil Pass` (Mock QR Frame ONLY — zero real QR credential literal!)
class SignaturesMotionExperiment extends StatefulWidget {
  final MotionLabConfig config;

  const SignaturesMotionExperiment({super.key, required this.config});

  @override
  State<SignaturesMotionExperiment> createState() =>
      _SignaturesMotionExperimentState();
}

class _SignaturesMotionExperimentState extends State<SignaturesMotionExperiment>
    with SingleTickerProviderStateMixin {
  _SignatureDemo _demo = _SignatureDemo.faceOff;
  late final AnimationController _controller;
  double _foilDragX = 0.0; // -1..1 horizontal bezel sheen driver

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    _play();
  }

  @override
  void didUpdateWidget(covariant SignaturesMotionExperiment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.replayToken != widget.config.replayToken ||
        oldWidget.config.variantIndex != widget.config.variantIndex) {
      _play();
    }
  }

  int _baseDurationFor(_SignatureDemo demo) => switch (demo) {
        _SignatureDemo.faceOff => 550,
        _SignatureDemo.pinSlam => 600,
        _SignatureDemo.chalkPr => 450,
        _SignatureDemo.foilPass => 300,
      };

  Future<void> _play() async {
    final baseMs = _baseDurationFor(_demo);
    _controller.duration = widget.config.scaleDuration(baseMs);
    if (widget.config.effectiveReducedMotion ||
        (widget.config.variantIndex == 2 && _demo == _SignatureDemo.pinSlam)) {
      _controller.value = 1.0;
      return;
    }

    if (_demo == _SignatureDemo.faceOff && widget.config.variantIndex == 0) {
      widget.config.triggerMediumHaptic();
    } else if (_demo == _SignatureDemo.pinSlam &&
        widget.config.variantIndex == 1) {
      widget.config.triggerHeavyHaptic();
    } else if (_demo == _SignatureDemo.chalkPr &&
        widget.config.variantIndex == 1) {
      widget.config.triggerMediumHaptic();
    }

    await _controller.forward(from: 0.0);

    if (mounted &&
        _demo == _SignatureDemo.chalkPr &&
        widget.config.variantIndex == 1) {
      await widget.config.triggerMediumHaptic();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _SignatureDemo.values.map((demo) {
            return MotionLabPill(
              buttonKey: ValueKey<String>('sig_demo_${demo.name}'),
              label: demo.label,
              selected: _demo == demo,
              onTap: () {
                setState(() {
                  _demo = demo;
                  _foilDragX = 0.0;
                });
                _play();
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 186,
          child: switch (_demo) {
            _SignatureDemo.faceOff => _buildFaceOff(context),
            _SignatureDemo.pinSlam => _buildPinSlam(context),
            _SignatureDemo.chalkPr => _buildChalkPr(context),
            _SignatureDemo.foilPass => _buildFoilPass(context),
          },
        ),
      ],
    );
  }

  Widget _buildFaceOff(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final isCrossfade = widget.config.variantIndex != 0;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = MotionLabCurves.ironSettle.transform(_controller.value);
        final offsetX = (isCrossfade || widget.config.effectiveReducedMotion)
            ? 0.0
            : (1.0 - t) * widget.config.scaleAmp(44.0);
        return ForgedSurfaceCard(
          dense: true,
          padding: const EdgeInsets.all(14),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Transform.translate(
                      offset: Offset(-offsetX, 0),
                      child: Opacity(
                        opacity: t.clamp(0.0, 1.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const MythicFighterAvatar(
                              initial: 'H',
                              size: 56,
                              useDefaultSilhouetteWhenEmpty: true,
                              ringState:
                                  ArmSphereAvatarRingState.verifiedAthlete,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Ember Corner',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: tokens.combatCrimson,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Transform.translate(
                      offset: Offset(offsetX, 0),
                      child: Opacity(
                        opacity: t.clamp(0.0, 1.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const MythicFighterAvatar(
                              initial: 'B',
                              size: 56,
                              useDefaultSilhouetteWhenEmpty: true,
                              ringState: ArmSphereAvatarRingState
                                  .verifiedAthleteAndReferee,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Glacial Corner',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: tokens.combatSteelBlue,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Transform.scale(
                scale: isCrossfade ? 1.0 : (0.72 + 0.28 * t),
                child: Transform.rotate(
                  angle: isCrossfade ? 0.0 : -0.14 * (1.0 - t),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: tokens.canvas,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: tokens.primaryAccentLight,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      'VS',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: tokens.primaryAccentLight,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPinSlam(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final variant = widget.config.variantIndex;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final settle = MotionLabCurves.ironSettle.transform(t);
        final flashAlpha =
            variant == 0 ? math.sin(t * math.pi).clamp(0.0, 1.0) * 0.65 : 0.0;

        return ForgedSurfaceCard(
          dense: true,
          borderColor: flashAlpha > 0.05
              ? Color.lerp(tokens.cardBorder, tokens.primaryAccentLight, flashAlpha)
              : null,
          padding: const EdgeInsets.all(14),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (variant == 1 && !widget.config.effectiveReducedMotion)
                CustomPaint(
                  size: const Size(160, 160),
                  painter: _GoldRimRipplePainter(
                    progress: t,
                    color: tokens.primaryAccentLight,
                  ),
                ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Transform.translate(
                    offset: Offset(
                      0,
                      (variant == 2 || widget.config.effectiveReducedMotion)
                          ? 0.0
                          : -20.0 * (1.0 - settle),
                    ),
                    child: Icon(
                      Icons.workspace_premium_rounded,
                      size: 54,
                      color: tokens.primaryAccentLight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'PIN VICTORY • 3–0',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: tokens.textPure,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    variant == 0
                        ? 'A: Crown seat + single edge flash'
                        : (variant == 1
                            ? 'B: Thin expanding gold rim ripple + heavyImpact'
                            : 'C: Static result lock'),
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 10.5,
                      color: tokens.textSecondary,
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

  Widget _buildChalkPr(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final withChalk = widget.config.variantIndex == 1;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final settle = MotionLabCurves.ironSettle.transform(t);
        final dropY = widget.config.effectiveReducedMotion
            ? 0.0
            : -26.0 * (1.0 - settle);

        return ForgedSurfaceCard(
          dense: true,
          padding: const EdgeInsets.all(14),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (withChalk && !widget.config.effectiveReducedMotion)
                CustomPaint(
                  size: const Size(180, 120),
                  painter: _ChalkPuffPainter(progress: t),
                ),
              Transform.translate(
                offset: Offset(0, dropY),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: tokens.primaryAccentLight.withValues(alpha: 0.72),
                        ),
                      ),
                      child: Text(
                        'NEW PR • 58.5 KG',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: tokens.primaryAccentLight,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      withChalk
                          ? 'B: Iron plate drop + subtle 5-mote chalk puff'
                          : 'A: Iron plate drop + steel edge glint (no particles)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontBody,
                        fontSize: 10.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Mock Credential Foil Pass:
  /// - Outer bezel reacts to horizontal drag with a metallic sheen in Variant B.
  /// - Inner static black-on-white placeholder grid stays 100% flat & still.
  /// - Never embeds any real ArmSphere QR payload prefix.
  Widget _buildFoilPass(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final foilEnabled =
        widget.config.variantIndex == 1 && !widget.config.effectiveReducedMotion;

    return GestureDetector(
      key: const ValueKey('sig_foil_drag_surface'),
      onHorizontalDragUpdate: (d) {
        if (!foilEnabled) return;
        setState(() {
          _foilDragX = (_foilDragX + d.delta.dx / 110.0).clamp(-1.0, 1.0);
        });
      },
      onHorizontalDragEnd: (_) {
        if (_foilDragX != 0.0) {
          setState(() => _foilDragX = 0.0);
        }
      },
      child: Center(
        child: Container(
          width: 244,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment(foilEnabled ? -1.0 + _foilDragX * 0.9 : -1.0, -0.8),
              end: Alignment(foilEnabled ? 1.0 + _foilDragX * 0.9 : 1.0, 0.8),
              colors: foilEnabled
                  ? [
                      tokens.primaryAccentDeep,
                      tokens.primaryAccentLight,
                      tokens.primaryAccent,
                      tokens.primaryAccentDeep,
                    ]
                  : [
                      tokens.primaryAccent.withValues(alpha: 0.72),
                      tokens.primaryAccentDeep.withValues(alpha: 0.72),
                    ],
            ),
          ),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.modalSurface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                // Inner 100% flat, static placeholder grid (NOT a real QR code)
                Container(
                  width: 72,
                  height: 72,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const CustomPaint(
                    painter: _MockPlaceholderGridPainter(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MOCK FOIL PASS',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.primaryAccentLight,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        foilEnabled
                            ? 'Non-scannable placeholder. Drag to sheen outer bezel; inner grid stays flat.'
                            : 'Non-scannable placeholder. Static gold bezel (select B to drag sheen).',
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 10,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GoldRimRipplePainter extends CustomPainter {
  final double progress;
  final Color color;

  const _GoldRimRipplePainter({
    required this.progress,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.01 || progress >= 0.99) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = 24.0 + (size.width * 0.44) * progress;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * (1.0 - progress) + 0.5
      ..color = color.withValues(alpha: (1.0 - progress) * 0.72);
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _GoldRimRipplePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _ChalkPuffPainter extends CustomPainter {
  final double progress;

  static const List<({double angle, double dist, double radius})> _motes = [
    (angle: -2.4, dist: 54, radius: 5.5),
    (angle: -1.7, dist: 46, radius: 4.0),
    (angle: -0.9, dist: 58, radius: 5.0),
    (angle: 0.4, dist: 52, radius: 4.5),
    (angle: 2.7, dist: 48, radius: 4.0),
  ];

  const _ChalkPuffPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = ((1.0 - progress) * 0.55).clamp(0.0, 0.55);
    if (alpha <= 0.01) return;
    final origin = Offset(size.width / 2, size.height / 2);
    final paint = Paint()..color = Colors.white.withValues(alpha: alpha);
    final eased = Curves.easeOutCubic.transform(progress);
    for (final mote in _motes) {
      final offset = Offset(
        origin.dx + math.cos(mote.angle) * mote.dist * eased,
        origin.dy + math.sin(mote.angle) * mote.dist * eased,
      );
      canvas.drawCircle(offset, mote.radius * (0.6 + 0.6 * eased), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ChalkPuffPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Static decorative checkerboard placeholder representing a flat scannable zone
/// inside the mock Credential Foil Pass (contains zero real QR encoding).
class _MockPlaceholderGridPainter extends CustomPainter {
  const _MockPlaceholderGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const int n = 7;
    final cellW = size.width / n;
    final cellH = size.height / n;
    final black = Paint()..color = Colors.black;
    for (int r = 0; r < n; r++) {
      for (int c = 0; c < n; c++) {
        final isCorner = (r < 2 && c < 2) ||
            (r < 2 && c >= n - 2) ||
            (r >= n - 2 && c < 2);
        final isPattern = (r + c).isEven && (r != 3 || c != 3);
        if (isCorner || isPattern) {
          canvas.drawRect(
            Rect.fromLTWH(c * cellW, r * cellH, cellW + 0.2, cellH + 0.2),
            black,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MockPlaceholderGridPainter oldDelegate) => false;
}
