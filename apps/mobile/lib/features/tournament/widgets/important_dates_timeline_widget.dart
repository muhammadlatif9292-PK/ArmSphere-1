import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile/core/theme/app_theme.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../../core/widgets/crystal_toast.dart';
class ImportantDatesTimelineWidget extends StatefulWidget {
  final Map<String, dynamic> tournament;

  const ImportantDatesTimelineWidget({
    super.key,
    required this.tournament,
  });

  @override
  State<ImportantDatesTimelineWidget> createState() => _ImportantDatesTimelineWidgetState();
}

class _ImportantDatesTimelineWidgetState extends State<ImportantDatesTimelineWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  static String _formatCompact12h(int hour, int minute, {bool includeSuffix = true}) {
    final h12 = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    final mm = minute.toString().padLeft(2, '0');
    final suffix = hour >= 12 ? 'PM' : 'AM';
    return includeSuffix ? '$h12:$mm $suffix' : '$h12:$mm';
  }

  static (int, int) _parseHm(String? raw, int fallbackH, int fallbackM) {
    final s = (raw ?? '').trim();
    final parts = s.split(':');
    if (parts.length == 2) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60) {
        return (h, m);
      }
    }
    return (fallbackH, fallbackM);
  }

  static String _formatWeighInWindow(String? startHm, String? endHm) {
    final (sh, sm) = _parseHm(startHm, 8, 0);
    final (eh, em) = _parseHm(endHm, 10, 0);
    final sameMeridiem = (sh >= 12) == (eh >= 12);
    final startStr = _formatCompact12h(sh, sm, includeSuffix: !sameMeridiem);
    final endStr = _formatCompact12h(eh, em, includeSuffix: true);
    return '$startStr – $endStr PKT';
  }

  static String _calcPointStatus(
    DateTime point,
    DateTime now, {
    Duration activeWindow = const Duration(hours: 2),
  }) {
    if (now.isAfter(point.add(activeWindow))) return 'COMPLETED';
    if (!now.isBefore(point) && !now.isAfter(point.add(activeWindow))) {
      return 'IN_PROGRESS';
    }
    return 'UPCOMING';
  }

  static String _calcWindowStatus(DateTime start, DateTime end, DateTime now) {
    if (now.isAfter(end)) return 'COMPLETED';
    if (!now.isBefore(start) && !now.isAfter(end)) return 'IN_PROGRESS';
    return 'UPCOMING';
  }

  List<Map<String, dynamic>> _resolveTimelineEvents() {
    final now = DateTime.now();
    final step1 = widget.tournament['step1Config'] is Map
        ? Map<String, dynamic>.from(widget.tournament['step1Config'] as Map)
        : const <String, dynamic>{};
    final rawMs = widget.tournament['scheduleMilestones'] is Map
        ? Map<String, dynamic>.from(widget.tournament['scheduleMilestones'] as Map)
        : (step1['scheduleMilestones'] is Map
            ? Map<String, dynamic>.from(step1['scheduleMilestones'] as Map)
            : const <String, dynamic>{});

    DateTime? parseIso(List<dynamic> candidates) {
      for (final c in candidates) {
        final s = c?.toString().trim() ?? '';
        if (s.isEmpty) continue;
        final dt = DateTime.tryParse(s);
        if (dt != null) return dt.toLocal();
      }
      return null;
    }

    final regOpens = parseIso([
      rawMs['registrationOpensAt'],
      widget.tournament['registrationOpensAt'],
      widget.tournament['registrationStart'],
      step1['registrationStart'],
    ]);
    final regCloses = parseIso([
      rawMs['registrationClosesAt'],
      widget.tournament['registrationClosesAt'],
      widget.tournament['registrationEnd'],
      step1['registrationEnd'],
    ]);
    final compStart = parseIso([
      rawMs['competitionStartAt'],
      widget.tournament['competitionStartAt'],
      widget.tournament['startDate'],
      step1['startDate'],
    ]);
    final weighInBaseDate = parseIso([
          rawMs['weighInDate'],
          widget.tournament['weighInDate'],
        ]) ??
        compStart;
    final weighInStartHm = (rawMs['weighInStartTime'] ??
            widget.tournament['weighInStartTime'] ??
            '08:00')
        .toString();
    final weighInEndHm = (rawMs['weighInEndTime'] ??
            widget.tournament['weighInEndTime'] ??
            '10:00')
        .toString();
    final finalsAt = parseIso([
      rawMs['finalsAwardsAt'],
      widget.tournament['finalsAwardsAt'],
      widget.tournament['endDate'],
      step1['endDate'],
    ]);

    final events = <Map<String, dynamic>>[];

    if (regOpens != null) {
      final status = regCloses != null
          ? (now.isAfter(regOpens) ? 'COMPLETED' : 'UPCOMING')
          : _calcPointStatus(regOpens, now);
      events.add({
        'id': 'evt_reg_start',
        'title': 'Registration Opens',
        'date': _formatDate(regOpens),
        'time': '${_formatCompact12h(regOpens.hour, regOpens.minute)} PKT',
        'status': status,
        'icon': Icons.app_registration_rounded,
        'accentColor': _calcColor(status),
        'description': 'Online registration opens for verified competitors.',
      });
    }

    if (regCloses != null) {
      final status = now.isAfter(regCloses)
          ? 'COMPLETED'
          : (regOpens != null && !now.isBefore(regOpens)
              ? 'IN_PROGRESS'
              : 'UPCOMING');
      events.add({
        'id': 'evt_reg_end',
        'title': 'Registration Closes',
        'date': _formatDate(regCloses),
        'time': '${_formatCompact12h(regCloses.hour, regCloses.minute)} PKT',
        'status': status,
        'icon': Icons.how_to_reg_rounded,
        'accentColor': _calcColor(status),
        'description': 'Final online athlete registration and weight locking.',
      });
    }

    if (weighInBaseDate != null) {
      final (sh, sm) = _parseHm(weighInStartHm, 8, 0);
      final (eh, em) = _parseHm(weighInEndHm, 10, 0);
      final wStart = DateTime(
        weighInBaseDate.year,
        weighInBaseDate.month,
        weighInBaseDate.day,
        sh,
        sm,
      );
      final wEnd = DateTime(
        weighInBaseDate.year,
        weighInBaseDate.month,
        weighInBaseDate.day,
        eh,
        em,
      );
      final effectiveEnd = wEnd.isAfter(wStart)
          ? wEnd
          : wStart.add(const Duration(hours: 2));
      final weighInStatus = _calcWindowStatus(wStart, effectiveEnd, now);
      events.add({
        'id': 'evt_weigh_in',
        'title': 'Weigh-In Verification',
        'date': _formatDate(wStart),
        'time': _formatWeighInWindow(weighInStartHm, weighInEndHm),
        'status': weighInStatus,
        'icon': Icons.scale_rounded,
        'accentColor': _calcColor(weighInStatus),
        'description': 'Official scale check via ArmSphere Profile QR.',
      });
    }

    if (compStart != null) {
      final compEnd = (finalsAt != null && finalsAt.isAfter(compStart))
          ? finalsAt
          : compStart.add(const Duration(hours: 4));
      final startStatus = _calcWindowStatus(compStart, compEnd, now);
      events.add({
        'id': 'evt_comp_start',
        'title': 'Competition Start',
        'date': _formatDate(compStart),
        'time': '${_formatCompact12h(compStart.hour, compStart.minute)} PKT',
        'status': startStatus,
        'icon': Icons.sports_mma_rounded,
        'accentColor': _calcColor(startStatus),
        'description': 'Main bracket pull rounds across competition tables.',
      });
    }

    if (finalsAt != null) {
      final endStatus = _calcPointStatus(
        finalsAt,
        now,
        activeWindow: const Duration(hours: 3),
      );
      events.add({
        'id': 'evt_awards',
        'title': 'Finals & Awards',
        'date': _formatDate(finalsAt),
        'time': '${_formatCompact12h(finalsAt.hour, finalsAt.minute)} PKT',
        'status': endStatus,
        'icon': Icons.workspace_premium_rounded,
        'accentColor': _calcColor(endStatus),
        'description': 'Championship title bouts, podium medals, and ranking points.',
      });
    }

    if (events.isNotEmpty) return events;

    final raw = widget.tournament['importantDates'] ?? widget.tournament['dates'];
    if (raw is List && raw.isNotEmpty) {
      return raw.map<Map<String, dynamic>>((e) {
        if (e is! Map<String, dynamic>) return <String, dynamic>{};
        final dt = e['date'] != null ? DateTime.tryParse(e['date'].toString()) : null;
        final status = e['status'] ?? (dt != null ? _calcStatus(dt, now) : 'UPCOMING');
        final rawTitle = (e['title'] ?? 'Tournament Event').toString();
        final cleanTitle = rawTitle.contains('Finals & Awards') ? 'Finals & Awards' : rawTitle;
        return {
          'id': e['id']?.toString() ?? 'evt_${now.millisecondsSinceEpoch}',
          'title': cleanTitle,
          'date': dt != null ? _formatDate(dt) : (e['date']?.toString() ?? 'TBD'),
          'time': e['time']?.toString() ?? 'Schedule TBD',
          'status': status,
          'icon': _resolveEventIcon(cleanTitle),
          'accentColor': _calcColor(status.toString()),
          'description': e['description']?.toString() ?? 'Official schedule milestone.',
        };
      }).where((e) => e.isNotEmpty).toList();
    }

    return events;
  }

  static String _formatDate(DateTime dt) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  static String _calcStatus(DateTime dt, DateTime now) {
    if (now.isAfter(dt.add(const Duration(days: 1)))) return 'COMPLETED';
    if (now.year == dt.year && now.month == dt.month && now.day == dt.day) return 'IN_PROGRESS';
    return 'UPCOMING';
  }

  static Color _calcColor(String status) {
    switch (status) {
      case 'COMPLETED':
        return const Color(0xFF00E676);
      case 'IN_PROGRESS':
        return AppTheme.goldPrimary;
      default:
        return const Color(0xFF00E5FF);
    }
  }

  static IconData _resolveEventIcon(String title) {
    final lower = title.toLowerCase();
    if (lower.contains('reg')) return Icons.how_to_reg_rounded;
    if (lower.contains('weigh') || lower.contains('scale')) return Icons.scale_rounded;
    if (lower.contains('award') || lower.contains('podium')) return Icons.workspace_premium_rounded;
    if (lower.contains('medical')) return Icons.health_and_safety_rounded;
    return Icons.sports_mma_rounded;
  }

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _pulseAnimation = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final timelineEvents = _resolveTimelineEvents();

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF0D1527).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppTheme.goldPrimary.withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.goldPrimary.withValues(alpha: 0.12),
            blurRadius: 18,
            spreadRadius: -2,
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(18.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Section Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppTheme.goldPrimary.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppTheme.goldPrimary.withValues(alpha: 0.5),
                      ),
                    ),
                    child: const Icon(
                      Icons.event_note_rounded,
                      color: AppTheme.goldPrimary,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'IMPORTANT DATES & DEADLINES',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: 0.6,
                            height: 1.2,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Official Schedule Milestones',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10.5,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppTheme.goldPrimary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      '${timelineEvents.length} ${timelineEvents.length == 1 ? 'Milestone' : 'Milestones'}',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.goldPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 18),

              // Vertical Timeline List or Empty State
              if (timelineEvents.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                  alignment: Alignment.center,
                  child: const Column(
                    children: [
                      Icon(Icons.event_note_rounded, size: 32, color: AppTheme.textMuted),
                      SizedBox(height: 8),
                      Text(
                        'Important dates and schedule milestones have not been posted yet.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          color: AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                )
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: timelineEvents.length,
                  itemBuilder: (context, index) {
                    final event = timelineEvents[index];
                    final bool isLast = index == timelineEvents.length - 1;
                    return _buildTimelineNode(timelineEvents, event, index, isLast);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimelineNode(List<Map<String, dynamic>> allEvents, Map<String, dynamic> event, int index, bool isLast) {
    final String status = event['status'] as String;
    final Color accentColor = event['accentColor'] as Color;
    final bool isCompleted = status == 'COMPLETED';
    final bool isInProgress = status == 'IN_PROGRESS';

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left Node Indicator & Connecting Vertical Line
          SizedBox(
            width: 32,
            child: Column(
              children: [
                // Glowing/Pulsing Dot or Check Icon
                AnimatedBuilder(
                  animation: _pulseAnimation,
                  builder: (context, child) {
                    final pulseScale = isInProgress ? 1.0 + (0.15 * _pulseAnimation.value) : 1.0;
                    return Transform.scale(
                      scale: pulseScale,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF141E2F),
                          border: Border.all(
                            color: accentColor,
                            width: isInProgress ? 2.0 : 1.5,
                          ),
                          boxShadow: isInProgress
                              ? [
                                  BoxShadow(
                                    color: accentColor.withValues(alpha: 0.45 * _pulseAnimation.value),
                                    blurRadius: 10,
                                    spreadRadius: 2,
                                  ),
                                ]
                              : [],
                        ),
                        child: Center(
                          child: Icon(
                            isCompleted ? Icons.check_rounded : event['icon'] as IconData,
                            size: 13,
                            color: accentColor,
                          ),
                        ),
                      ),
                    );
                  },
                ),

                // Vertical Line
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            accentColor.withValues(alpha: isCompleted ? 0.8 : 0.4),
                            (allEvents[index + 1]['accentColor'] as Color).withValues(alpha: 0.3),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(width: 10),

          // Right Glass Event Card
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12.0),
              child: TactilePressWrapper(
                onTap: () {
                  HapticFeedback.selectionClick();
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: Text('📅 ${event['title']}: ${event['date']} • ${event['time']}'),
                      backgroundColor: accentColor,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141E2F).withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isInProgress
                          ? accentColor
                          : accentColor.withValues(alpha: isCompleted ? 0.35 : 0.2),
                      width: isInProgress ? 1.4 : 1.0,
                    ),
                    boxShadow: [
                      if (isInProgress)
                        BoxShadow(
                          color: accentColor.withValues(alpha: 0.2),
                          blurRadius: 12,
                          spreadRadius: -1,
                        ),
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.3),
                        blurRadius: 6,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Title & Status Badge
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              event['title'],
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildStatusBadge(status, accentColor),
                        ],
                      ),

                      const SizedBox(height: 5),

                      // Date & Time Metadata (Wrap prevents crowding or right-border overflow)
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.calendar_today_rounded,
                                size: 11,
                                color: accentColor,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                event['date'],
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: accentColor,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.access_time_rounded,
                                size: 11,
                                color: AppTheme.textMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                event['time'],
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10.5,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),

                      const SizedBox(height: 6),

                      // Event Description
                      Text(
                        event['description'],
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 10.5,
                          color: Colors.white70,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status, Color accentColor) {
    if (status == 'COMPLETED') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF00E676).withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF00E676).withValues(alpha: 0.5)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_rounded, size: 10, color: Color(0xFF00E676)),
            SizedBox(width: 3),
            Text(
              'PASSED',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 8,
                fontWeight: FontWeight.w900,
                color: Color(0xFF00E676),
              ),
            ),
          ],
        ),
      );
    } else if (status == 'IN_PROGRESS') {
      return AnimatedBuilder(
        animation: _pulseAnimation,
        builder: (context, child) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppTheme.goldPrimary.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: AppTheme.goldPrimary.withValues(alpha: 0.6 + (_pulseAnimation.value * 0.4)),
              ),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.bolt_rounded, size: 10, color: AppTheme.goldPrimary),
                SizedBox(width: 3),
                Text(
                  'NOW LIVE',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.goldPrimary,
                  ),
                ),
              ],
            ),
          );
        },
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.white12),
        ),
        child: Text(
          'UPCOMING',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 8,
            fontWeight: FontWeight.w800,
            color: accentColor.withValues(alpha: 0.9),
          ),
        ),
      );
    }
  }
}

