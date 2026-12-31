import 'dart:ui';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/cache/mythic_swr_cache.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/motion/armsphere_motion.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/post_creation_provider.dart';
import '../../../core/services/sensory_feedback_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_horizontal_chip_strip.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../auth/providers/auth_provider.dart';
import '../../community/screens/video_player_modal.dart';
import '../models/physical_biometrics.dart';

/// Canonical conversion constant between kilograms (API storage) and pounds.
const double kTrainingLbsPerKg = 2.2046226218;

/// Converts a stored kilogram lift weight to the athlete's preferred display unit.
double convertWeightKgForDisplay(double weightKg, MeasurementUnitSystem unit) {
  if (unit == MeasurementUnitSystem.imperial) {
    return weightKg * kTrainingLbsPerKg;
  }
  return weightKg;
}

/// Converts a user-entered lift weight in [unit] back into canonical kilograms.
double convertInputWeightToKg(double inputWeight, MeasurementUnitSystem unit) {
  if (unit == MeasurementUnitSystem.imperial) {
    return double.parse((inputWeight / kTrainingLbsPerKg).toStringAsFixed(2));
  }
  return double.parse(inputWeight.toStringAsFixed(2));
}

/// Formats a numeric weight value cleanly without trailing `.0`.
String formatTrainingWeightNumber(num value) {
  final rounded = (value * 10).round() / 10;
  if (rounded == rounded.roundToDouble()) {
    return rounded.toInt().toString();
  }
  return rounded.toStringAsFixed(1);
}

/// Formats a canonical kilogram lift weight with the athlete's preferred unit.
String formatTrainingWeightWithUnit(
  num weightKg,
  MeasurementUnitSystem unit,
) {
  final converted = convertWeightKgForDisplay(weightKg.toDouble(), unit);
  return '${formatTrainingWeightNumber(converted)} ${unit.weightUnit}';
}

/// Returns `true` only when [url] is a supported YouTube, TikTok, or Facebook
/// video URL accepted by the moderated Community submission queue.
bool isSupportedTrainingVideoUrl(String rawUrl) {
  final text = rawUrl.trim();
  if (text.isEmpty) return false;
  final uri = Uri.tryParse(text);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    return false;
  }
  if (uri.host.trim().isEmpty) return false;
  final lower = text.toLowerCase();
  return lower.contains('youtube.com') ||
      lower.contains('youtu.be') ||
      lower.contains('tiktok.com') ||
      lower.contains('facebook.com') ||
      lower.contains('fb.watch');
}

/// Returns `true` strictly when [newWeightKg] surpasses [priorPeakWeightKg]
/// (or establishes the first valid PR for a lift).
bool isGenuineAllTimePr({
  required double newWeightKg,
  required double? priorPeakWeightKg,
}) {
  if (newWeightKg <= 0) return false;
  if (priorPeakWeightKg == null || priorPeakWeightKg <= 0) return true;
  return newWeightKg > priorPeakWeightKg + 0.001;
}

/// Canonical Arm-Wrestling Move descriptor used in the Top PR Carousel & Filter Strip.
class _CanonicalMoveSpec {
  final String id;
  final String label;
  final IconData icon;
  final Color accentColor;

  const _CanonicalMoveSpec({
    required this.id,
    required this.label,
    required this.icon,
    required this.accentColor,
  });
}

/// Resolved submitted PR telemetry for a move in the top horizontal carousel.
class _SubmittedMovePrCardData {
  final String moveId;
  final String moveLabel;
  final IconData icon;
  final Color accentColor;
  final num latestWeightKg;
  final num? previousWeightKg;
  final num peakWeightKg;
  final int? latestReps;
  final String latestCreatedAtIso;
  final DateTime latestCreatedAt;
  final bool hasVideoUrl;
  final String? latestVideoUrl;
  final String? latestNotes;
  final List<double> chronologicalWeightsKg;

  const _SubmittedMovePrCardData({
    required this.moveId,
    required this.moveLabel,
    required this.icon,
    required this.accentColor,
    required this.latestWeightKg,
    this.previousWeightKg,
    required this.peakWeightKg,
    this.latestReps,
    required this.latestCreatedAtIso,
    required this.latestCreatedAt,
    this.hasVideoUrl = false,
    this.latestVideoUrl,
    this.latestNotes,
    this.chronologicalWeightsKg = const <double>[],
  });

  /// Sparkline is strictly shown only when at least 2 valid records exist.
  bool get hasSparklineTrend => chronologicalWeightsKg.length >= 2;
}

/// Interactive progression sparkline drawn strictly when >= 2 valid records exist.
/// Touch-drag or pointer-hover inspects the exact historical recorded load.
class TrainingLogProgressSparkline extends StatefulWidget {
  final List<double> weightsKg;
  final Color lineColor;
  final double height;

  const TrainingLogProgressSparkline({
    super.key,
    required this.weightsKg,
    required this.lineColor,
    this.height = 28,
  });

  @override
  State<TrainingLogProgressSparkline> createState() =>
      _TrainingLogProgressSparklineState();
}

class _TrainingLogProgressSparklineState
    extends State<TrainingLogProgressSparkline> {
  int? _inspectedIndex;

  void _updateInspect(double localX, double width) {
    if (widget.weightsKg.length < 2 || width <= 0) return;
    final frac = (localX / width).clamp(0.0, 1.0);
    final idx = (frac * (widget.weightsKg.length - 1))
        .round()
        .clamp(0, widget.weightsKg.length - 1);
    if (idx != _inspectedIndex) {
      setState(() => _inspectedIndex = idx);
    }
  }

  void _clearInspect() {
    if (_inspectedIndex != null) {
      setState(() => _inspectedIndex = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.weightsKg.length < 2) {
      return const SizedBox.shrink();
    }
    final tokens = ArmSphereThemeTokens.of(context);
    final int? idx = _inspectedIndex != null &&
            _inspectedIndex! < widget.weightsKg.length
        ? _inspectedIndex
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 180.0;
        return MouseRegion(
          onHover: (e) => _updateInspect(e.localPosition.dx, width),
          onExit: (_) => _clearInspect(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _updateInspect(d.localPosition.dx, width),
            onHorizontalDragStart: (d) =>
                _updateInspect(d.localPosition.dx, width),
            onHorizontalDragUpdate: (d) =>
                _updateInspect(d.localPosition.dx, width),
            onHorizontalDragEnd: (_) => _clearInspect(),
            onTapUp: (_) => _clearInspect(),
            onTapCancel: _clearInspect,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (idx != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: TabularMetricText(
                        '#${idx + 1}/${widget.weightsKg.length} · ${widget.weightsKg[idx].toStringAsFixed(1)} kg',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.primaryAccentLight,
                        ),
                      ),
                    ),
                  ),
                SizedBox(
                  height: widget.height,
                  width: double.infinity,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey<String>(
                      'spark_${widget.weightsKg.length}_${widget.weightsKg.last.toStringAsFixed(1)}',
                    ),
                    tween: Tween<double>(
                      begin: ReducedMotion.isReduced(context) ? 1.0 : 0.0,
                      end: 1.0,
                    ),
                    duration: ArmSphereMotion.resolve(
                      context,
                      ArmSphereMotion.sparklineDraw,
                    ),
                    curve: ArmSphereMotion.torqueMassCurve,
                    builder: (_, progress, __) => CustomPaint(
                      painter: _ProgressSparklinePainter(
                        points: widget.weightsKg,
                        color: widget.lineColor,
                        progress: progress,
                        inspectedIndex: idx,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ProgressSparklinePainter extends CustomPainter {
  final List<double> points;
  final Color color;
  final double progress;
  final int? inspectedIndex;

  const _ProgressSparklinePainter({
    required this.points,
    required this.color,
    this.progress = 1.0,
    this.inspectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width <= 0 || size.height <= 0) return;

    double minVal = points.first;
    double maxVal = points.first;
    for (final v in points) {
      if (v < minVal) minVal = v;
      if (v > maxVal) maxVal = v;
    }

    final span = (maxVal - minVal).abs();
    final padY = 4.0;
    final usableHeight = (size.height - padY * 2).clamp(2.0, size.height);
    final stepX = size.width / (points.length - 1);

    final path = Path();
    final offsets = <Offset>[];
    for (int i = 0; i < points.length; i++) {
      final x = i * stepX;
      final normalizedY =
          span < 0.001 ? 0.5 : (points[i] - minVal) / span;
      final y = size.height - padY - (normalizedY * usableHeight);
      final pt = Offset(x, y);
      offsets.add(pt);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }

    final clampedProgress = progress.clamp(0.0, 1.0);
    final clipWidth = size.width * clampedProgress;

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, clipWidth, size.height));

    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: 0.24),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = inspectedIndex != null ? 2.0 : 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    canvas.restore();

    if (inspectedIndex != null &&
        inspectedIndex! >= 0 &&
        inspectedIndex! < offsets.length) {
      final pt = offsets[inspectedIndex!];
      final guidePaint = Paint()
        ..color = color.withValues(alpha: 0.55)
        ..strokeWidth = 1.0;
      canvas.drawLine(
        Offset(pt.dx, 0),
        Offset(pt.dx, size.height),
        guidePaint,
      );
      canvas.drawCircle(
        pt,
        5.0,
        Paint()..color = color.withValues(alpha: 0.28),
      );
      canvas.drawCircle(pt, 2.8, Paint()..color = color);
    } else if (clampedProgress > 0.96) {
      final dotPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      canvas.drawCircle(offsets.last, 2.6, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressSparklinePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.progress != progress ||
        oldDelegate.inspectedIndex != inspectedIndex ||
        oldDelegate.points.length != points.length ||
        oldDelegate.points != points;
  }
}

/// Athlete Training Log & Personal Records (PR) Screen (MYTH-06C).
class AthleteTrainingLogScreen extends ConsumerStatefulWidget {
  final String athleteId;

  const AthleteTrainingLogScreen({super.key, required this.athleteId});

  @override
  ConsumerState<AthleteTrainingLogScreen> createState() =>
      _AthleteTrainingLogScreenState();
}

class _AthleteTrainingLogScreenState
    extends ConsumerState<AthleteTrainingLogScreen> {
  /// The 9 canonical arm-wrestling moves:
  /// Pronation, Riser, Back pressure, Side pressure, Cupping,
  /// Containment, Hammer curl, Curve biceps curl, Lat Drag.
  static const List<_CanonicalMoveSpec> _canonicalMoves = [
    _CanonicalMoveSpec(
      id: 'PRONATION',
      label: 'Pronation',
      icon: Icons.rotate_right_rounded,
      accentColor: AppTheme.cyanAccent,
    ),
    _CanonicalMoveSpec(
      id: 'RISER',
      label: 'Riser',
      icon: Icons.arrow_upward_rounded,
      accentColor: AppTheme.success,
    ),
    _CanonicalMoveSpec(
      id: 'BACK_PRESSURE',
      label: 'Back pressure',
      icon: Icons.fitness_center_rounded,
      accentColor: AppTheme.goldPrimary,
    ),
    _CanonicalMoveSpec(
      id: 'SIDE_PRESSURE',
      label: 'Side pressure',
      icon: Icons.sync_alt_rounded,
      accentColor: AppTheme.crimson,
    ),
    _CanonicalMoveSpec(
      id: 'CUPPING',
      label: 'Cupping',
      icon: Icons.pan_tool_alt_rounded,
      accentColor: AppTheme.goldPrimary,
    ),
    _CanonicalMoveSpec(
      id: 'CONTAINMENT',
      label: 'Containment',
      icon: Icons.back_hand_outlined,
      accentColor: AppTheme.cyanAccent,
    ),
    _CanonicalMoveSpec(
      id: 'HAMMER_CURL',
      label: 'Hammer curl',
      icon: Icons.sports_mma_outlined,
      accentColor: AppTheme.success,
    ),
    _CanonicalMoveSpec(
      id: 'CURVE_BICEPS_CURL',
      label: 'Curve biceps curl',
      icon: Icons.bolt_rounded,
      accentColor: AppTheme.goldPrimary,
    ),
    _CanonicalMoveSpec(
      id: 'LAT_DRAG',
      label: 'Lat Drag',
      icon: Icons.south_west_rounded,
      accentColor: AppTheme.crimson,
    ),
  ];

  static const List<({String id, String label})> _disciplines = [
    (id: 'ALL', label: 'All Lifts'),
    (id: 'PRONATION', label: 'Pronation'),
    (id: 'RISER', label: 'Riser'),
    (id: 'BACK_PRESSURE', label: 'Back pressure'),
    (id: 'SIDE_PRESSURE', label: 'Side pressure'),
    (id: 'CUPPING', label: 'Cupping'),
    (id: 'CONTAINMENT', label: 'Containment'),
    (id: 'HAMMER_CURL', label: 'Hammer curl'),
    (id: 'CURVE_BICEPS_CURL', label: 'Curve biceps curl'),
    (id: 'LAT_DRAG', label: 'Lat Drag'),
  ];

  String _selectedDiscipline = 'ALL';

  /// Tracks clips already forwarded to the moderated Community queue in this
  /// session to guarantee zero duplicate Community submissions.
  final Set<String> _submittedCommunityUrls = <String>{};

  /// Restrained, non-blocking gold stamp shown after a saved personal best or
  /// first benchmark lift. Cleared on tap.
  ({String moveLabel, double weightKg, double? priorPeakKg})? _recentNewPrStamp;
  int _prStampTriggerKey = 0;

  String get athleteId => widget.athleteId;

  /// Maps any raw `exerciseType` string to one of the 9 canonical move IDs.
  static _CanonicalMoveSpec _resolveMoveSpec(String rawExercise) {
    final upper = rawExercise.trim().toUpperCase().replaceAll('-', '_');
    if (upper.contains('PRONAT')) return _canonicalMoves[0];
    if (upper.contains('RIS')) return _canonicalMoves[1];
    if (upper.contains('BACK')) return _canonicalMoves[2];
    if (upper.contains('SIDE')) return _canonicalMoves[3];
    if (upper.contains('CONTAIN')) return _canonicalMoves[5];
    if (upper.contains('CUP') || upper.contains('WRIST')) {
      return _canonicalMoves[4];
    }
    if (upper.contains('HAMMER')) return _canonicalMoves[6];
    if (upper.contains('CURVE') || upper.contains('BICEP')) {
      return _canonicalMoves[7];
    }
    if (upper.contains('LAT') || upper.contains('DRAG')) {
      return _canonicalMoves[8];
    }
    final cleanLabel = rawExercise.trim().isEmpty
        ? 'Lift'
        : rawExercise.trim().replaceAll('_', ' ');
    return _CanonicalMoveSpec(
      id: upper.isEmpty ? 'OTHER' : upper,
      label: cleanLabel,
      icon: _getExerciseIcon(rawExercise),
      accentColor: _getExerciseColor(rawExercise),
    );
  }

  bool _matchesDiscipline(String exerciseType) {
    if (_selectedDiscipline == 'ALL') return true;
    final resolved = _resolveMoveSpec(exerciseType);
    return resolved.id == _selectedDiscipline;
  }

  num? _parseWeight(dynamic raw) {
    if (raw is num) return raw;
    if (raw == null) return null;
    return num.tryParse(raw.toString().trim());
  }

  double? _priorPeakWeightForMove(
    String moveId,
    List<Map<String, dynamic>> allLogs,
    List<Map<String, dynamic>> allPrs,
  ) {
    double? peak;
    for (final entry in [...allLogs, ...allPrs]) {
      final rawEx =
          (entry['exerciseType'] ?? entry['exercise'])?.toString().trim() ?? '';
      if (rawEx.isEmpty) continue;
      if (_resolveMoveSpec(rawEx).id != moveId) continue;
      final w = _parseWeight(entry['weightKg'])?.toDouble();
      if (w == null || w <= 0) continue;
      if (peak == null || w > peak) peak = w;
    }
    return peak;
  }

  /// Builds submitted PR cards for the top carousel with real peak weight,
  /// latest reps/date/video proof/notes, and chronological weight series for
  /// sparklines (rendered strictly when >= 2 valid records exist).
  List<_SubmittedMovePrCardData> _buildSubmittedMoveCards(
    List<Map<String, dynamic>> allLogs,
    List<Map<String, dynamic>> allPrs,
  ) {
    final Map<String, List<Map<String, dynamic>>> groupedByMove = {};

    for (final log in allLogs) {
      final rawEx =
          (log['exerciseType'] ?? log['exercise'])?.toString().trim() ?? '';
      final weight = _parseWeight(log['weightKg']);
      if (rawEx.isEmpty || weight == null || weight <= 0) continue;
      final spec = _resolveMoveSpec(rawEx);
      groupedByMove.putIfAbsent(spec.id, () => []).add(log);
    }

    for (final pr in allPrs) {
      final rawEx =
          (pr['exerciseType'] ?? pr['exercise'])?.toString().trim() ?? '';
      final weight = _parseWeight(pr['weightKg']);
      if (rawEx.isEmpty || weight == null || weight <= 0) continue;
      final spec = _resolveMoveSpec(rawEx);
      final existingList = groupedByMove.putIfAbsent(spec.id, () => []);
      final prCreatedAt = pr['createdAt']?.toString() ?? '';
      final alreadyPresent = existingList.any((item) {
        final itemWeight = _parseWeight(item['weightKg']);
        final itemCreated = item['createdAt']?.toString() ?? '';
        return itemWeight == weight &&
            (itemCreated == prCreatedAt || prCreatedAt.isEmpty);
      });
      if (!alreadyPresent) {
        existingList.add(pr);
      }
    }

    final List<_SubmittedMovePrCardData> cards = [];

    for (final entry in groupedByMove.entries) {
      final entries = entry.value;
      if (entries.isEmpty) continue;

      entries.sort((a, b) {
        final dtA = DateTime.tryParse(a['createdAt']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final dtB = DateTime.tryParse(b['createdAt']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return dtB.compareTo(dtA);
      });

      final latest = entries.first;
      final rawEx =
          (latest['exerciseType'] ?? latest['exercise'])?.toString() ??
              entry.key;
      final spec = _resolveMoveSpec(rawEx);
      final latestWeight = _parseWeight(latest['weightKg']) ?? 0;
      final previousWeight =
          entries.length > 1 ? _parseWeight(entries[1]['weightKg']) : null;

      num peak = latestWeight;
      Map<String, dynamic> peakEntry = latest;
      for (final item in entries) {
        final w = _parseWeight(item['weightKg']) ?? 0;
        if (w > peak) {
          peak = w;
          peakEntry = item;
        }
      }

      // Build chronological series (oldest -> newest) for sparkline.
      final chronological = entries.reversed
          .map((item) => _parseWeight(item['weightKg'])?.toDouble())
          .whereType<double>()
          .where((w) => w > 0)
          .toList(growable: false);

      final latestIso = latest['createdAt']?.toString() ?? '';
      final latestDt =
          DateTime.tryParse(latestIso) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final peakReps = (peakEntry['reps'] is num)
          ? (peakEntry['reps'] as num).toInt()
          : int.tryParse(peakEntry['reps']?.toString() ?? '');
      final latestReps = (latest['reps'] is num)
          ? (latest['reps'] as num).toInt()
          : int.tryParse(latest['reps']?.toString() ?? '');
      final extUrl =
          (peakEntry['externalUrl'] ?? latest['externalUrl'] ?? '')
              .toString()
              .trim();
      final notes =
          (peakEntry['caption'] ?? latest['caption'] ?? '').toString().trim();

      cards.add(
        _SubmittedMovePrCardData(
          moveId: spec.id,
          moveLabel: spec.label,
          icon: spec.icon,
          accentColor: spec.accentColor,
          latestWeightKg: latestWeight,
          previousWeightKg: previousWeight,
          peakWeightKg: peak,
          latestReps: peakReps ?? latestReps,
          latestCreatedAtIso:
              (peakEntry['createdAt']?.toString() ?? latestIso),
          latestCreatedAt: latestDt,
          hasVideoUrl: extUrl.isNotEmpty,
          latestVideoUrl: extUrl.isNotEmpty ? extUrl : null,
          latestNotes: notes.isNotEmpty ? notes : null,
          chronologicalWeightsKg: chronological,
        ),
      );
    }

    cards.sort((a, b) => b.latestCreatedAt.compareTo(a.latestCreatedAt));
    return cards;
  }

  String _formatDate(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final amPm = dt.hour >= 12 ? 'PM' : 'AM';
    return '${dt.day} ${months[dt.month - 1]}, $h:${dt.minute.toString().padLeft(2, '0')} $amPm';
  }

  String _formatShortDate(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${dt.day} ${months[dt.month - 1]}';
  }

  bool _isForbiddenError(Object e) {
    if (e is DioException && e.response?.statusCode == 403) {
      return true;
    }
    final msg = e.toString().toLowerCase();
    return msg.contains('403') ||
        msg.contains('forbidden') ||
        msg.contains('not authorized');
  }

  Future<void> _showQuickLogPrSheet(
    BuildContext context, {
    String? preselectedMoveId,
    bool autofocusWeight = false,
  }) async {
    final tokens = ArmSphereThemeTokens.of(context);
    final unitSystem = ref.read(measurementUnitProvider);
    final existingLogs =
        ref.read(trainingLogProvider(athleteId)).valueOrNull ??
            const <Map<String, dynamic>>[];
    final existingPrs =
        ref.read(trainingLogPRsProvider(athleteId)).valueOrNull ??
            const <Map<String, dynamic>>[];

    final initialMove =
        (preselectedMoveId != null && preselectedMoveId.isNotEmpty)
            ? preselectedMoveId
            : (_selectedDiscipline != 'ALL'
                ? _selectedDiscipline
                : _canonicalMoves.first.id);
    String selectedMoveId = initialMove;
    final weightCtrl = TextEditingController();
    final repsCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final weightFocusNode = FocusNode();
    final formKey = GlobalKey<FormState>();
    bool isSubmitting = false;
    bool alsoSubmitToCommunity = false;

    if (autofocusWeight) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (weightFocusNode.canRequestFocus) {
          weightFocusNode.requestFocus();
        }
      });
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      barrierColor: AppTheme.overlayG6Barrier,
      backgroundColor: tokens.modalSurface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: tokens.cardBorder, width: 1.0),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
            final sheetTokens = ArmSphereThemeTokens.of(ctx);
            final trimmedUrl = urlCtrl.text.trim();
            final hasValidCommunityVideoUrl =
                isSupportedTrainingVideoUrl(trimmedUrl);
            final alreadySubmittedClip = hasValidCommunityVideoUrl &&
                _submittedCommunityUrls.contains(trimmedUrl.toLowerCase());

            if (!hasValidCommunityVideoUrl && alsoSubmitToCommunity) {
              alsoSubmitToCommunity = false;
            }

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(18, 16, 18, bottomInset + 20),
                child: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: sheetTokens.textMuted
                                  .withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: sheetTokens.primaryAccent
                                      .withValues(alpha: 0.5),
                                  width: 1.0,
                                ),
                              ),
                              child: Icon(
                                Icons.emoji_events_rounded,
                                color: sheetTokens.primaryAccent,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Log Training PR',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: sheetTokens.textPure,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Select an armwrestling lift and log your real lift (${unitSystem.weightUnit}).',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: sheetTokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Cancel',
                              onPressed: () => Navigator.of(sheetCtx).pop(),
                              icon: Icon(
                                Icons.close_rounded,
                                color: sheetTokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'ARM-WRESTLING MOVE',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: sheetTokens.primaryAccent,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _canonicalMoves.map((move) {
                            final isSelected = selectedMoveId == move.id;
                            return GestureDetector(
                              key: ValueKey<String>(
                                  'log_pr_move_chip_${move.id}'),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setModalState(() {
                                  selectedMoveId = move.id;
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? sheetTokens.primaryAccent
                                          .withValues(alpha: 0.16)
                                      : sheetTokens.cardSurface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isSelected
                                        ? sheetTokens.primaryAccent
                                        : sheetTokens.cardBorder,
                                    width: isSelected ? 1.3 : 1.0,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      move.icon,
                                      size: 13,
                                      color: isSelected
                                          ? sheetTokens.primaryAccent
                                          : sheetTokens.textSecondary,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      move.label,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 11.5,
                                        fontWeight: isSelected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                        color: isSelected
                                            ? sheetTokens.primaryAccent
                                            : sheetTokens.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                key: const ValueKey<String>(
                                    'log_pr_weight_field'),
                                controller: weightCtrl,
                                focusNode: weightFocusNode,
                                autofocus: autofocusWeight,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: InputDecoration(
                                  labelText:
                                      'Weight (${unitSystem.weightUnit})',
                                  hintText:
                                      unitSystem == MeasurementUnitSystem.metric
                                          ? 'e.g. 35'
                                          : 'e.g. 77',
                                ),
                                validator: (v) {
                                  final text = v?.trim() ?? '';
                                  if (text.isEmpty) {
                                    return 'Enter weight (${unitSystem.weightUnit})';
                                  }
                                  final val = double.tryParse(text);
                                  if (val == null || val <= 0) {
                                    return 'Invalid weight';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                key: const ValueKey<String>(
                                    'log_pr_reps_field'),
                                controller: repsCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Reps (Optional)',
                                  hintText: 'e.g. 1',
                                ),
                                validator: (v) {
                                  final text = v?.trim() ?? '';
                                  if (text.isEmpty) return null;
                                  final parsed = int.tryParse(text);
                                  if (parsed == null || parsed <= 0) {
                                    return 'Invalid';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey<String>('log_pr_video_url_field'),
                          controller: urlCtrl,
                          keyboardType: TextInputType.url,
                          onChanged: (_) => setModalState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Video URL (Optional)',
                            hintText:
                                'https://youtube.com/... or https://tiktok.com/...',
                            prefixIcon: Icon(
                              Icons.link_rounded,
                              color: sheetTokens.textSecondary,
                              size: 18,
                            ),
                          ),
                          validator: (v) {
                            final text = v?.trim() ?? '';
                            if (text.isEmpty) return null;
                            if (!isSupportedTrainingVideoUrl(text)) {
                              return 'Use a valid YouTube, TikTok, or Facebook URL';
                            }
                            return null;
                          },
                        ),
                        // Verified moderator-reviewed PR-to-Community opt-in
                        // (reuses POST /community/links -> moderationStatus: PENDING).
                        if (hasValidCommunityVideoUrl) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: sheetTokens.cardSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: alsoSubmitToCommunity
                                    ? sheetTokens.primaryAccent
                                        .withValues(alpha: 0.65)
                                    : sheetTokens.cardBorder,
                              ),
                            ),
                            // Own Material: ListTile paints its ink on the
                            // nearest Material ancestor, which the wrapping
                            // Container's DecoratedBox would hide.
                            child: Material(
                              type: MaterialType.transparency,
                              child: CheckboxListTile(
                                key: const ValueKey<String>(
                                  'pr_submit_to_community_checkbox',
                                ),
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              activeColor: sheetTokens.primaryAccent,
                              checkColor: Colors.black,
                              value:
                                  !alreadySubmittedClip && alsoSubmitToCommunity,
                              onChanged: alreadySubmittedClip || isSubmitting
                                  ? null
                                  : (checked) {
                                      setModalState(() {
                                        alsoSubmitToCommunity =
                                            checked ?? false;
                                      });
                                    },
                              title: Text(
                                'Also submit this clip to Community — reviewed by moderators',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: alreadySubmittedClip
                                      ? sheetTokens.textMuted
                                      : sheetTokens.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                alreadySubmittedClip
                                    ? 'This video link was already queued for moderator review.'
                                    : 'Enters the moderator review queue as Pending before appearing publicly.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: sheetTokens.textSecondary,
                                ),
                              ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey<String>('log_pr_notes_field'),
                          controller: notesCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Notes (Optional)',
                            hintText:
                                'Strap setup, cable height, or hand feel...',
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            OutlinedButton(
                              onPressed: isSubmitting
                                  ? null
                                  : () => Navigator.of(sheetCtx).pop(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: sheetTokens.textSecondary,
                                side: BorderSide(color: sheetTokens.cardBorder),
                                minimumSize: const Size(88, 48),
                              ),
                              child: const Text('Cancel'),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SizedBox(
                                height: 48,
                                child: ElevatedButton.icon(
                                  key: const ValueKey<String>(
                                      'log_pr_submit_button'),
                                  onPressed: isSubmitting
                                      ? null
                                      : () async {
                                          if (!formKey.currentState!
                                              .validate()) {
                                            return;
                                          }
                                          SensoryFeedbackService.instance
                                              .triggerHaptic(
                                            HapticFeedbackType.selection,
                                          );
                                          setModalState(
                                              () => isSubmitting = true);
                                          try {
                                            final rawInputWeight = double.parse(
                                              weightCtrl.text.trim(),
                                            );
                                            final canonicalWeightKg =
                                                convertInputWeightToKg(
                                              rawInputWeight,
                                              unitSystem,
                                            );
                                            final repsVal =
                                                repsCtrl.text.trim().isNotEmpty
                                                    ? int.tryParse(
                                                        repsCtrl.text.trim(),
                                                      )
                                                    : null;
                                            final notesVal =
                                                notesCtrl.text.trim().isNotEmpty
                                                    ? notesCtrl.text.trim()
                                                    : null;
                                            final videoUrl =
                                                urlCtrl.text.trim();
                                            final priorPeakKg =
                                                _priorPeakWeightForMove(
                                              selectedMoveId,
                                              existingLogs,
                                              existingPrs,
                                            );
                                            final isNewRecord =
                                                isGenuineAllTimePr(
                                              newWeightKg: canonicalWeightKg,
                                              priorPeakWeightKg: priorPeakKg,
                                            );

                                            await ref
                                                .read(linkSubmissionProvider
                                                    .notifier)
                                                .submitLink(
                                                  externalUrl: videoUrl,
                                                  category: 'GYM',
                                                  caption: notesVal,
                                                  exerciseType: selectedMoveId,
                                                  weightKg: canonicalWeightKg,
                                                  reps: repsVal,
                                                  isTrainingLogEntry: true,
                                                );

                                            bool communitySubmitted = false;
                                            String? communityError;
                                            final normalizedUrl =
                                                videoUrl.toLowerCase();
                                            if (alsoSubmitToCommunity &&
                                                isSupportedTrainingVideoUrl(
                                                    videoUrl) &&
                                                !_submittedCommunityUrls
                                                    .contains(normalizedUrl)) {
                                              try {
                                                final moveLabel =
                                                    _resolveMoveSpec(
                                                            selectedMoveId)
                                                        .label;
                                                final formattedW =
                                                    formatTrainingWeightWithUnit(
                                                  canonicalWeightKg,
                                                  unitSystem,
                                                );
                                                final communityCaption =
                                                    notesVal != null &&
                                                            notesVal.isNotEmpty
                                                        ? '$moveLabel — $formattedW • $notesVal'
                                                        : '$moveLabel — $formattedW';
                                                await ref
                                                    .read(linkSubmissionProvider
                                                        .notifier)
                                                    .submitLink(
                                                      externalUrl: videoUrl,
                                                      category: 'HIGHLIGHTS',
                                                      caption: communityCaption,
                                                      isTrainingLogEntry: false,
                                                    );
                                                _submittedCommunityUrls
                                                    .add(normalizedUrl);
                                                communitySubmitted = true;
                                              } catch (ce) {
                                                communityError =
                                                    ce is ApiException
                                                        ? ce.detail
                                                        : ce.toString();
                                              }
                                            }

                                            // Sync latest PR back to Training Log & Arena
                                            ref.invalidate(
                                              trainingLogProvider(athleteId),
                                            );
                                            ref.invalidate(
                                              trainingLogPRsProvider(athleteId),
                                            );
                                            ref.invalidate(
                                              athleteProfileProvider,
                                            );
                                            await MythicSwrInvalidation
                                                .afterPrSaved(ref);

                                            if (sheetCtx.mounted) {
                                              Navigator.of(sheetCtx).pop();
                                            }
                                            if (mounted) {
                                              final moveLabel =
                                                  _resolveMoveSpec(
                                                selectedMoveId,
                                              ).label;
                                              final formattedDisplay =
                                                  formatTrainingWeightWithUnit(
                                                canonicalWeightKg,
                                                unitSystem,
                                              );

                                              if (isNewRecord) {
                                                final bool isFirstBenchmark =
                                                    priorPeakKg == null ||
                                                        priorPeakKg <= 0;
                                                if (isFirstBenchmark) {
                                                  SensoryFeedbackService
                                                      .instance
                                                      .triggerHaptic(
                                                    HapticFeedbackType.light,
                                                  );
                                                } else if (ReducedMotion
                                                    .isReduced(context)) {
                                                  SensoryFeedbackService
                                                      .instance
                                                      .triggerHaptic(
                                                    HapticFeedbackType.medium,
                                                  );
                                                } else {
                                                  SensoryFeedbackService
                                                      .instance
                                                      .playSensoryCeremony(
                                                    audioEvent:
                                                        ArmSphereAudioEvent
                                                            .prAchieved,
                                                    hapticType:
                                                        HapticFeedbackType
                                                            .medium,
                                                  );
                                                }
                                                setState(() {
                                                  _prStampTriggerKey++;
                                                  _recentNewPrStamp = (
                                                    moveLabel: moveLabel,
                                                    weightKg: canonicalWeightKg,
                                                    priorPeakKg: priorPeakKg,
                                                  );
                                                });
                                              } else {
                                                SensoryFeedbackService.instance
                                                    .triggerHaptic(
                                                  HapticFeedbackType.light,
                                                );
                                              }

                                              final String message;
                                              if (communitySubmitted) {
                                                message =
                                                    '$moveLabel • $formattedDisplay saved. Clip submitted to Community — pending moderator review.';
                                              } else if (communityError !=
                                                  null) {
                                                message =
                                                    '$moveLabel • $formattedDisplay saved. Community clip review failed: $communityError';
                                              } else {
                                                message =
                                                    '$moveLabel • $formattedDisplay logged';
                                              }

                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                CrystalSnackBar(
                                                  content: Text(
                                                    message,
                                                    style: TextStyle(
                                                      color: sheetTokens
                                                          .textPure,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  backgroundColor:
                                                      sheetTokens.cardSurface,
                                                  behavior:
                                                      SnackBarBehavior.floating,
                                                ),
                                              );
                                            }
                                          } on ApiException catch (e) {
                                            SensoryFeedbackService.instance
                                                .triggerHaptic(
                                              HapticFeedbackType.heavy,
                                            );
                                            setModalState(
                                                () => isSubmitting = false);
                                            if (mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                CrystalSnackBar(
                                                  content: Text(e.detail),
                                                  backgroundColor:
                                                      AppTheme.error,
                                                  behavior:
                                                      SnackBarBehavior.floating,
                                                ),
                                              );
                                            }
                                          } catch (e) {
                                            SensoryFeedbackService.instance
                                                .triggerHaptic(
                                              HapticFeedbackType.heavy,
                                            );
                                            setModalState(
                                                () => isSubmitting = false);
                                            if (mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                CrystalSnackBar(
                                                  content: Text(
                                                      'Could not log PR: $e'),
                                                  backgroundColor:
                                                      AppTheme.error,
                                                  behavior:
                                                      SnackBarBehavior.floating,
                                                ),
                                              );
                                            }
                                          }
                                        },
                                  icon: isSubmitting
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.black,
                                          ),
                                        )
                                      : const Icon(Icons.emoji_events_rounded),
                                  label: Text(
                                    isSubmitting ? 'SAVING...' : 'SAVE PR',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    weightFocusNode.dispose();
    weightCtrl.dispose();
    repsCtrl.dispose();
    urlCtrl.dispose();
    notesCtrl.dispose();
  }

  /// Restrained, non-blocking gold "NEW PERSONAL RECORD" stamp shown only
  /// when a genuine all-time PR was just logged. Zero confetti or loops.
  Widget _buildNewPersonalRecordStamp(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    MeasurementUnitSystem unitSystem,
  ) {
    final stamp = _recentNewPrStamp;
    if (stamp == null) return const SizedBox.shrink();

    final reduced = ReducedMotion.isReduced(context);
    final bool isFirstBenchmark =
        stamp.priorPeakKg == null || stamp.priorPeakKg! <= 0;
    final double? deltaKg =
        !isFirstBenchmark ? stamp.weightKg - stamp.priorPeakKg! : null;
    final String heading = isFirstBenchmark
        ? 'FIRST BENCHMARK LOGGED'
        : 'NEW PERSONAL RECORD';
    final String metricLine = deltaKg != null && deltaKg > 0
        ? '${stamp.moveLabel} • ${formatTrainingWeightWithUnit(stamp.weightKg, unitSystem)} (+${formatTrainingWeightWithUnit(deltaKg, unitSystem)})'
        : '${stamp.moveLabel} • ${formatTrainingWeightWithUnit(stamp.weightKg, unitSystem)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (!isFirstBenchmark)
            Positioned(
              top: -10,
              child: BrushedChalkMistRelease(
                triggerKey: _prStampTriggerKey,
                width: 240,
                height: 44,
              ),
            ),
          TweenAnimationBuilder<double>(
            key: ValueKey<String>('pr_plate_seat_$_prStampTriggerKey'),
            tween: Tween<double>(begin: reduced ? 1.0 : 0.0, end: 1.0),
            duration: ArmSphereMotion.resolve(
              context,
              ArmSphereMotion.ironPlateSeat,
            ),
            curve: ArmSphereMotion.deadStopCurve,
            builder: (_, t, child) => Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, -8.0 * (1.0 - t)),
                child: child,
              ),
            ),
            child: ForgedSurfaceCard(
              key: const ValueKey<String>('new_personal_record_stamp'),
              personality: CardPersonality.credential,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              borderColor: tokens.primaryAccent.withValues(alpha: 0.72),
              edgeAccentColor: tokens.primaryAccent,
              onTap: () => setState(() => _recentNewPrStamp = null),
              child: Row(
                children: [
                  WaxSealAuthorityStamp(
                    triggerKey: _prStampTriggerKey,
                    playHaptic: false,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Icon(
                        isFirstBenchmark
                            ? Icons.flag_rounded
                            : Icons.workspace_premium_rounded,
                        size: 18,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          heading,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.0,
                            color: tokens.primaryAccent,
                          ),
                        ),
                        const SizedBox(height: 2),
                        TabularMetricText(
                          metricLine,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPure,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss PR stamp',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _recentNewPrStamp = null),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: tokens.textMuted,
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

  /// Horizontal ghost cards for unlogged lifts — tapping preselects that lift
  /// in Log PR and focuses the Weight input field.
  Widget _buildUnloggedLiftGhostStrip(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    MeasurementUnitSystem unitSystem,
    List<_CanonicalMoveSpec> unloggedMoves, {
    required bool isAllEmpty,
  }) {
    if (unloggedMoves.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.emoji_events_outlined,
                size: 14,
                color: tokens.primaryAccent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isAllEmpty
                      ? '9 ARMWRESTLING LIFTS • TAP ANY LIFT TO LOG PR'
                      : 'UNLOGGED LIFTS (${unloggedMoves.length}) • TAP TO LOG PR',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: tokens.primaryAccent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            key: const ValueKey<String>('unlogged_lifts_ghost_rail'),
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: List.generate(unloggedMoves.length, (index) {
                final move = unloggedMoves[index];
                return Padding(
                  padding: EdgeInsets.only(
                    right: index == unloggedMoves.length - 1 ? 0 : 10,
                  ),
                  child: SizedBox(
                    width: 148,
                    child: ForgedSurfaceCard(
                      key: ValueKey<String>('unlogged_lift_ghost_${move.id}'),
                      padding: const EdgeInsets.all(12),
                      borderRadius: 14,
                      borderColor: move.accentColor.withValues(alpha: 0.35),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _showQuickLogPrSheet(
                          context,
                          preselectedMoveId: move.id,
                          autofocusWeight: true,
                        );
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Icon(move.icon,
                                  size: 16, color: move.accentColor),
                              Icon(
                                Icons.add_circle_outline_rounded,
                                size: 16,
                                color: tokens.primaryAccent,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          StaticSafeNameText(
                            move.label,
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '— ${unitSystem.weightUnit} • Tap to log',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: tokens.primaryAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  /// Renders the horizontal carousel of logged PR cards (showing real peak
  /// weight, reps, date, video proof indicator, notes, and sparkline ONLY when
  /// >= 2 valid records exist) plus horizontal ghost cards for unlogged lifts.
  Widget _buildTopSubmittedPrsCarousel(
    BuildContext context,
    ArmSphereThemeTokens tokens,
    MeasurementUnitSystem unitSystem,
    List<_SubmittedMovePrCardData> submittedCards,
    bool isSelf,
  ) {
    final loggedIds = submittedCards.map((c) => c.moveId).toSet();
    final unloggedMoves = _canonicalMoves
        .where((m) => !loggedIds.contains(m.id))
        .toList(growable: false);

    if (submittedCards.isEmpty) {
      if (!isSelf) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: ForgedSurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(
                  Icons.emoji_events_outlined,
                  color: tokens.primaryAccent,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'No move PRs have been logged by this athlete yet.',
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }

      return _buildUnloggedLiftGhostStrip(
        context,
        tokens,
        unitSystem,
        _canonicalMoves,
        isAllEmpty: true,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.emoji_events_rounded,
                        size: 15,
                        color: tokens.primaryAccent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'LOGGED MOVE PRs (${submittedCards.length})',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: tokens.primaryAccent,
                        ),
                      ),
                    ],
                  ),
                  if (isSelf)
                    GestureDetector(
                      key: const ValueKey<String>('training_log_update_pr_btn'),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _showQuickLogPrSheet(context);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primaryAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.5),
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.add_rounded,
                              size: 13,
                              color: tokens.primaryAccent,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'LOG PR',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: tokens.primaryAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  children: List.generate(submittedCards.length, (index) {
                    final card = submittedCards[index];
                    final isSelectedFilter = _selectedDiscipline == card.moveId;
                    final peakText = formatTrainingWeightWithUnit(
                      card.peakWeightKg,
                      unitSystem,
                    );
                    final dateLabel = _formatShortDate(card.latestCreatedAtIso);
                    final metaParts = <String>[
                      if (card.latestReps != null) '${card.latestReps} reps',
                      if (dateLabel.isNotEmpty) dateLabel,
                    ];

                    return Padding(
                      padding: EdgeInsets.only(
                        right: index == submittedCards.length - 1 ? 0 : 10,
                      ),
                      child: SizedBox(
                        width: 176,
                        child: ForgedSurfaceCard(
                          key: ValueKey<String>(
                              'logged_pr_card_${card.moveId}'),
                          padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
                          borderRadius: 16,
                          borderColor: isSelectedFilter
                              ? tokens.primaryAccent
                              : tokens.primaryAccent.withValues(alpha: 0.36),
                          edgeAccentColor: card.accentColor,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _selectedDiscipline =
                                  _selectedDiscipline == card.moveId
                                      ? 'ALL'
                                      : card.moveId;
                            });
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: card.accentColor
                                            .withValues(alpha: 0.55),
                                        width: 1.0,
                                      ),
                                    ),
                                    child: Icon(
                                      card.icon,
                                      size: 14,
                                      color: card.accentColor,
                                    ),
                                  ),
                                  if (card.hasVideoUrl)
                                    GestureDetector(
                                      onTap: () {
                                        if (card.latestVideoUrl != null) {
                                          VideoPlayerModal.show(
                                            context,
                                            videoUrl: card.latestVideoUrl!,
                                            title:
                                                '${card.moveLabel} — $peakText',
                                          );
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.combatSteelBlue
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                            color: tokens.combatSteelBlue
                                                .withValues(alpha: 0.5),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.play_arrow_rounded,
                                              size: 11,
                                              color: tokens.combatSteelBlue,
                                            ),
                                            const SizedBox(width: 2),
                                            Text(
                                              'PROOF',
                                              style: TextStyle(
                                                fontFamily:
                                                    AppTheme.fontDisplay,
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.w800,
                                                color: tokens.combatSteelBlue,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  else if (dateLabel.isNotEmpty)
                                    Text(
                                      dateLabel,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textMuted,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TabularMetricText(
                                peakText,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 21,
                                  fontWeight: FontWeight.w900,
                                  color: tokens.primaryAccent,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 2),
                              StaticSafeNameText(
                                card.moveLabel,
                                maxLines: 1,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.textPure,
                                ),
                              ),
                              if (metaParts.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                TabularMetricText(
                                  metaParts.join(' • '),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                              if (card.latestNotes != null) ...[
                                const SizedBox(height: 3),
                                Text(
                                  card.latestNotes!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              ],
                              // Progression sparkline strictly when >= 2 valid records exist
                              if (card.hasSparklineTrend) ...[
                                const SizedBox(height: 8),
                                TrainingLogProgressSparkline(
                                  key: ValueKey<String>(
                                    'pr_sparkline_${card.moveId}',
                                  ),
                                  weightsKg: card.chronologicalWeightsKg,
                                  lineColor: card.accentColor,
                                  height: 22,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
        if (isSelf && unloggedMoves.isNotEmpty)
          _buildUnloggedLiftGhostStrip(
            context,
            tokens,
            unitSystem,
            unloggedMoves,
            isAllEmpty: false,
          ),
      ],
    );
  }

  Widget _errorView(
    BuildContext context,
    WidgetRef ref,
    ArmSphereThemeTokens tokens,
    Object e,
  ) {
    if (_isForbiddenError(e)) {
      return ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          120,
          20,
          MainShellScope.bottomClearance(context, additionalPadding: 44),
        ),
        children: [
          ForgedSurfaceCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                      width: 1.0,
                    ),
                  ),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 32,
                    color: tokens.primaryAccent,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'PRIVATE TRAINING DOSSIER',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPure,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Individual gym training logs and personal record telemetry are restricted to the athlete and authorized ArmSphere officials.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return AppErrorView(
      error: e,
      title: 'Could not load training log',
      onRetry: () {
        ref.invalidate(trainingLogProvider(athleteId));
        ref.invalidate(trainingLogPRsProvider(athleteId));
      },
      showSecondaryAction: false,
    );
  }

  bool _resolveIsSelf(
    String targetId,
    Map<String, dynamic>? myProfile,
    AuthState authState,
  ) {
    if (targetId.isEmpty || targetId == 'self' || targetId == 'me') {
      return true;
    }
    if (myProfile != null) {
      final myProfileId = myProfile['id']?.toString();
      final myUserId = myProfile['userId']?.toString();
      return (myProfileId != null && myProfileId == targetId) ||
          (myUserId != null && myUserId == targetId);
    }
    final authUser = authState.userProfile;
    if (authUser != null || authState.status == AuthStatus.authenticated) {
      final authUserId = authUser?['id']?.toString();
      final authAthleteId = authUser?['athleteId']?.toString();
      return (authUserId != null && authUserId == targetId) ||
          (authAthleteId != null && authAthleteId == targetId);
    }
    return authState.status == AuthStatus.unknown;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final unitSystem = ref.watch(measurementUnitProvider);
    final prsAsync = ref.watch(trainingLogPRsProvider(athleteId));
    final logsAsync = ref.watch(trainingLogProvider(athleteId));
    final myProfile = ref.watch(athleteProfileProvider).valueOrNull;
    final authState = ref.watch(authProvider);
    final isSelf = _resolveIsSelf(athleteId, myProfile, authState);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.trainingForge,
      classicAssetOverride: ArmSphereAssets.stageTrainingLab9x16,
      enableEmberVignette: true,
      backdropDimming: 0.24,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Training Log & PRs',
        actions: [CrystalHomeButton()],
      ),
      body: RefreshIndicator(
        color: tokens.primaryAccent,
        backgroundColor: tokens.cardSurface,
        onRefresh: () async {
          ref.invalidate(trainingLogPRsProvider(athleteId));
          ref.invalidate(trainingLogProvider(athleteId));
        },
        child: logsAsync.when(
          loading: () => const CrystalScreenLoadingView(
            itemCount: 4,
            cardHeight: 88,
          ),
          error: (e, _) => _errorView(context, ref, tokens, e),
          data: (allLogs) {
            final allPrs = prsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
            final submittedMoveCards =
                _buildSubmittedMoveCards(allLogs, allPrs);

            final prsList = allPrs
                .where((pr) => _matchesDiscipline(
                    (pr['exerciseType'] ?? pr['exercise'])?.toString() ?? ''))
                .toList();
            final logs = allLogs
                .where((l) => _matchesDiscipline(
                    (l['exerciseType'] ?? l['exercise'])?.toString() ?? ''))
                .toList();

            num peakWeightKg = 0;
            for (final card in submittedMoveCards) {
              if (_selectedDiscipline == 'ALL' ||
                  card.moveId == _selectedDiscipline) {
                if (card.peakWeightKg > peakWeightKg) {
                  peakWeightKg = card.peakWeightKg;
                }
              }
            }
            for (final pr in prsList) {
              final w = _parseWeight(pr['weightKg']) ?? 0;
              if (w > peakWeightKg) peakWeightKg = w;
            }
            for (final l in logs) {
              final w = _parseWeight(l['weightKg']) ?? 0;
              if (w > peakWeightKg) peakWeightKg = w;
            }

            return ListView(
              key: const PageStorageKey<String>('training_log_list_view'),
              padding: EdgeInsets.fromLTRB(
                16,
                14,
                16,
                MainShellScope.bottomClearance(context, additionalPadding: 80),
              ),
              children: [
                _buildNewPersonalRecordStamp(context, tokens, unitSystem),

                // 1. Logged PR Cards + Unlogged Lift Ghost Cards
                _buildTopSubmittedPrsCarousel(
                  context,
                  tokens,
                  unitSystem,
                  submittedMoveCards,
                  isSelf,
                ),

                // 2. 9-Move Strength Discipline Filter Bar
                CrystalHorizontalChipStrip(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  spacing: 8,
                  children: _disciplines.map((d) {
                    final isSelected = _selectedDiscipline == d.id;
                    return ChoiceChip(
                      label: Text(
                        d.label,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isSelected
                              ? tokens.primaryAccent
                              : tokens.textSecondary,
                        ),
                      ),
                      selected: isSelected,
                      selectedColor:
                          tokens.primaryAccent.withValues(alpha: 0.12),
                      backgroundColor:
                          tokens.cardSurface.withValues(alpha: 0.85),
                      surfaceTintColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      elevation: 0,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSmall),
                        side: BorderSide(
                          color: isSelected
                              ? tokens.primaryAccent.withValues(alpha: 0.65)
                              : tokens.cardBorder,
                          width: isSelected ? 1.2 : 1.0,
                        ),
                      ),
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedDiscipline = d.id);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),

                // 3. Forged Summary Ribbon
                ForgedSurfaceCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTheme.space16,
                    vertical: AppTheme.space14,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'LOGGED SESSIONS',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: tokens.textMuted,
                                letterSpacing: 1.0,
                              ),
                            ),
                            const SizedBox(height: 4),
                            TabularMetricText(
                              '${logs.length}',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: tokens.textPure,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 32,
                        color: tokens.cardBorder,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'HEAVIEST PR',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: tokens.textMuted,
                                letterSpacing: 1.0,
                              ),
                            ),
                            const SizedBox(height: 4),
                            TabularMetricText(
                              peakWeightKg > 0
                                  ? formatTrainingWeightWithUnit(
                                      peakWeightKg,
                                      unitSystem,
                                    )
                                  : '—',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: tokens.primaryAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 32,
                        color: tokens.cardBorder,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'LOGGED LIFTS',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: tokens.textMuted,
                                letterSpacing: 1.0,
                              ),
                            ),
                            const SizedBox(height: 4),
                            TabularMetricText(
                              '${submittedMoveCards.length}',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: tokens.textPure,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                Text(
                  'SESSION HISTORY',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    color: tokens.textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                if (logs.isEmpty)
                  AppEmptyState(
                    icon: Icons.fitness_center,
                    title: 'No training sessions yet',
                    subtitle: isSelf
                        ? 'Tap any lift card above to record your first PR.'
                        : 'This athlete has not logged public training sessions yet.',
                    ctaLabel: isSelf ? 'Log a Session / PR' : null,
                    onCtaTap: isSelf
                        ? () => _showQuickLogPrSheet(context)
                        : null,
                  )
                else
                  Column(
                    children: List.generate(logs.length, (index) {
                      final log = logs[index];
                      final rawExercise =
                          (log['exerciseType'] ?? log['exercise'])
                                  ?.toString() ??
                              'Session';
                      final spec = _resolveMoveSpec(rawExercise);
                      final exerciseLabel = spec.label;
                      final caption = log['caption']?.toString().trim() ?? '';
                      final weight = _parseWeight(log['weightKg']);
                      final reps = log['reps'] as num?;
                      final details = [
                        if (weight != null && weight > 0)
                          formatTrainingWeightWithUnit(weight, unitSystem),
                        if (reps != null && reps > 0) '${reps.toInt()} reps',
                      ].join(' × ');
                      final time =
                          _formatDate(log['createdAt']?.toString() ?? '');
                      final thumbUrl = (log['thumbnailUrl'] ??
                              log['mediaUrl'] ??
                              log['imageUrl'])
                          ?.toString()
                          .trim();
                      final hasRealThumb =
                          thumbUrl != null && thumbUrl.isNotEmpty;
                      final extVideoUrl =
                          (log['externalUrl'] ?? log['videoUrl'] ?? '')
                              .toString()
                              .trim();
                      final hasLiftVideo = extVideoUrl.isNotEmpty;

                      return Padding(
                        padding: EdgeInsets.only(
                          bottom: index == logs.length - 1 ? 0 : 10,
                        ),
                        child: ForgedSurfaceCard(
                          padding: const EdgeInsets.all(14),
                          borderRadius: 16,
                          borderColor: hasLiftVideo
                              ? tokens.primaryAccent.withValues(alpha: 0.45)
                              : tokens.cardBorder,
                          edgeAccentColor: spec.accentColor,
                          onTap: hasLiftVideo
                              ? () {
                                  HapticFeedback.selectionClick();
                                  VideoPlayerModal.show(
                                    context,
                                    videoUrl: extVideoUrl,
                                    title: details.isNotEmpty
                                        ? '$exerciseLabel — $details'
                                        : exerciseLabel,
                                  );
                                }
                              : null,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: spec.accentColor
                                                  .withValues(alpha: 0.55),
                                              width: 1.0,
                                            ),
                                          ),
                                          child: Icon(
                                            spec.icon,
                                            size: 14,
                                            color: spec.accentColor,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: StaticSafeNameText(
                                            exerciseLabel,
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                              color: tokens.textPure,
                                            ),
                                          ),
                                        ),
                                        if (details.isNotEmpty)
                                          TabularMetricText(
                                            details,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13,
                                              color: tokens.primaryAccent,
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (caption.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        caption,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: tokens.textSecondary,
                                          height: 1.35,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        if (time.isNotEmpty)
                                          Flexible(
                                            child: TabularMetricText(
                                              time,
                                              style: TextStyle(
                                                fontFamily:
                                                    AppTheme.fontDisplay,
                                                fontSize: 11,
                                                color: tokens.textMuted,
                                              ),
                                            ),
                                          ),
                                        if (hasLiftVideo) ...[
                                          if (time.isNotEmpty)
                                            const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: tokens.primaryAccent
                                                  .withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              border: Border.all(
                                                color: tokens.primaryAccent
                                                    .withValues(alpha: 0.5),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons
                                                      .play_circle_fill_rounded,
                                                  size: 11,
                                                  color: tokens.primaryAccent,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  'WATCH LIFT',
                                                  style: TextStyle(
                                                    fontFamily:
                                                        AppTheme.fontDisplay,
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w800,
                                                    color: tokens.primaryAccent,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (hasRealThumb) ...[
                                const SizedBox(width: 12),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: 68,
                                    height: 68,
                                    child: ArmSphereImage(
                                      imageUrl: thumbUrl,
                                      fit: BoxFit.cover,
                                      cacheWidth: 180,
                                      cacheHeight: 180,
                                      excludeFromSemantics: true,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
              ],
            );
          },
        ),
      ),
      floatingActionButtonLocation: MainShellScope.fabLocation(context),
      floatingActionButton: isSelf
          ? CrystalFloatingActionButton(
              heroTag: 'training_log_add',
              tooltip: 'Log a session or PR',
              icon: Icons.add,
              onPressed: () {
                _showQuickLogPrSheet(context);
              },
            )
          : null,
    );
  }
}

IconData _getExerciseIcon(String exercise) {
  final ex = exercise.toUpperCase();
  if (ex.contains('CONTAIN')) {
    return Icons.back_hand_outlined;
  } else if (ex.contains('CUP') || ex.contains('WRIST')) {
    return Icons.pan_tool_alt_rounded;
  } else if (ex.contains('PRONAT')) {
    return Icons.rotate_right_rounded;
  } else if (ex.contains('RIS')) {
    return Icons.arrow_upward_rounded;
  } else if (ex.contains('HAMMER')) {
    return Icons.sports_mma_outlined;
  } else if (ex.contains('CURVE') || ex.contains('BICEP')) {
    return Icons.bolt_rounded;
  } else if (ex.contains('LAT') || ex.contains('DRAG')) {
    return Icons.south_west_rounded;
  } else if (ex.contains('BACK')) {
    return Icons.fitness_center_rounded;
  } else if (ex.contains('SIDE')) {
    return Icons.sync_alt_rounded;
  }
  return Icons.sports_gymnastics_rounded;
}

Color _getExerciseColor(String exercise) {
  final ex = exercise.toUpperCase();
  if (ex.contains('CUP')) return AppTheme.goldPrimary;
  if (ex.contains('CONTAIN')) return AppTheme.cyanAccent;
  if (ex.contains('PRONAT')) return AppTheme.cyanAccent;
  if (ex.contains('RIS')) return AppTheme.success;
  if (ex.contains('BACK')) return AppTheme.goldPrimary;
  if (ex.contains('SIDE') || ex.contains('LAT')) return AppTheme.crimson;
  return AppTheme.goldPrimary;
}
