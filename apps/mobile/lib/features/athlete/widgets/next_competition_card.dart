import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/event_status_badge.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/official_qr_pass_sheet.dart';
import '../../../core/widgets/status_chip.dart';

enum NextCompetitionStateKind {
  registered,
  openSpotlight,
  standby,
}

/// Pure, testable view model for the Arena `Next Competition` card.
class NextCompetitionSummary {
  final NextCompetitionStateKind kind;
  final String? eventId;
  final String title;
  final String? divisionSummary;
  final String locationLabel;
  final String statusChipLabel;
  final String? countdownLabel;
  final bool isLive;

  const NextCompetitionSummary({
    required this.kind,
    this.eventId,
    required this.title,
    this.divisionSummary,
    required this.locationLabel,
    required this.statusChipLabel,
    this.countdownLabel,
    this.isLive = false,
  });
}

/// Resolves the athlete's real next competition from registrations and tournaments.
/// Never hardcodes placeholder event names or raw GPS coordinates.
NextCompetitionSummary resolveNextCompetitionSummary({
  required List<Map<String, dynamic>> registrations,
  required List<Map<String, dynamic>> tournaments,
  DateTime? now,
}) {
  final referenceNow = (now ?? DateTime.now()).toUtc();
  final Map<String, Map<String, dynamic>> eventsById = {
    for (final t in tournaments)
      if ((t['id']?.toString().trim() ?? '').isNotEmpty)
        t['id'].toString().trim(): t,
  };

  DateTime? parseStart(Map<String, dynamic> map) {
    final raw = map['startDate'] ?? map['date'] ?? map['scheduledAt'];
    if (raw == null) return null;
    return DateTime.tryParse(raw.toString())?.toUtc();
  }

  String? buildCountdown(DateTime? start, bool isLive) {
    if (isLive) return 'LIVE NOW';
    if (start == null) return null;
    final diff = start.difference(referenceNow);
    if (diff.isNegative) return 'IN PROGRESS';
    if (diff.inDays >= 1) {
      final hours = diff.inHours % 24;
      return 'IN ${diff.inDays}D ${hours}H';
    }
    if (diff.inHours >= 1) {
      final mins = diff.inMinutes % 60;
      return 'IN ${diff.inHours}H ${mins}M';
    }
    return 'STARTS SOON';
  }

  // 1. Prioritize active athlete registrations (upcoming or live)
  final activeRegs = registrations.where((reg) {
    final regStatus = (reg['status'] ?? '').toString().toUpperCase();
    if (regStatus == 'CANCELLED' ||
        regStatus == 'WITHDRAWN' ||
        regStatus == 'REJECTED') {
      return false;
    }
    final eventId = reg['eventId']?.toString().trim() ?? '';
    final evt = eventsById[eventId];
    final evtStatus = (evt?['status'] ?? '').toString().toUpperCase();
    if (evtStatus == 'COMPLETED' ||
        evtStatus == 'CANCELLED' ||
        evtStatus == 'FINISHED') {
      return false;
    }
    return true;
  }).toList();

  if (activeRegs.isNotEmpty) {
    activeRegs.sort((a, b) {
      final evtA = eventsById[a['eventId']?.toString().trim() ?? ''];
      final evtB = eventsById[b['eventId']?.toString().trim() ?? ''];
      final dA = parseStart(evtA ?? a) ??
          referenceNow.add(const Duration(days: 3650));
      final dB = parseStart(evtB ?? b) ??
          referenceNow.add(const Duration(days: 3650));
      return dA.compareTo(dB);
    });

    final reg = activeRegs.first;
    final eventId = reg['eventId']?.toString().trim();
    final evt = eventId != null ? eventsById[eventId] : null;
    final evtStatus = (evt?['status'] ?? '').toString().toUpperCase();
    final isLive =
        evtStatus == 'LIVE' || evtStatus == 'ONGOING' || evtStatus == 'IN_PROGRESS';

    final title = (reg['eventName'] ?? evt?['name'] ?? 'Sanctioned Competition')
        .toString()
        .trim();

    final divParts = <String>[
      if ((reg['division']?.toString().trim() ?? '').isNotEmpty)
        ArmSphereFormatters.formatDivisionLabel(reg['division'].toString()),
      if ((reg['weightClass'] ??
              reg['weightCategory'] ??
              reg['registeredWeightLabel']) !=
          null)
        (reg['weightClass'] ??
                reg['weightCategory'] ??
                reg['registeredWeightLabel'])
            .toString()
            .trim(),
      if ((reg['arm']?.toString().trim() ?? '').isNotEmpty)
        ArmSphereFormatters.formatArmLabel(reg['arm'].toString()),
    ].where((p) => p.isNotEmpty).toList();

    final location = ArmSphereFormatters.formatPublicLocation(
      venueName: (evt?['venue'] ?? evt?['venueName'])?.toString(),
      city: (evt?['city'] ?? reg['city'])?.toString(),
      province: (evt?['province'] ?? reg['province'])?.toString(),
      fallback: 'Venue Announced Soon',
    );

    return NextCompetitionSummary(
      kind: NextCompetitionStateKind.registered,
      eventId: eventId,
      title: title,
      divisionSummary: divParts.isNotEmpty ? divParts.join(' • ') : null,
      locationLabel: location,
      statusChipLabel: isLive ? 'REGISTERED • LIVE' : 'REGISTERED',
      countdownLabel: buildCountdown(parseStart(evt ?? reg), isLive),
      isLive: isLive,
    );
  }

  // 2. Fallback: 1 open or upcoming sanctioned tournament spotlight
  final openEvents = tournaments.where((t) {
    final st = (t['status'] ?? '').toString().toUpperCase();
    return st != 'COMPLETED' &&
        st != 'FINISHED' &&
        st != 'CANCELLED' &&
        st != 'DRAFT';
  }).toList();

  if (openEvents.isNotEmpty) {
    openEvents.sort((a, b) {
      final dA =
          parseStart(a) ?? referenceNow.add(const Duration(days: 3650));
      final dB =
          parseStart(b) ?? referenceNow.add(const Duration(days: 3650));
      return dA.compareTo(dB);
    });

    final evt = openEvents.first;
    final evtStatus = (evt['status'] ?? 'SCHEDULED').toString().toUpperCase();
    final isLive =
        evtStatus == 'LIVE' || evtStatus == 'ONGOING' || evtStatus == 'IN_PROGRESS';
    final location = ArmSphereFormatters.formatPublicLocation(
      venueName: (evt['venue'] ?? evt['venueName'])?.toString(),
      city: evt['city']?.toString(),
      province: evt['province']?.toString(),
      fallback: 'Venue Announced Soon',
    );

    return NextCompetitionSummary(
      kind: NextCompetitionStateKind.openSpotlight,
      eventId: evt['id']?.toString().trim(),
      title: (evt['name']?.toString().trim().isNotEmpty == true)
          ? evt['name'].toString().trim()
          : 'Sanctioned Tournament',
      locationLabel: location,
      statusChipLabel:
          ArmSphereFormatters.formatTournamentStatus(evtStatus).toUpperCase(),
      countdownLabel: buildCountdown(parseStart(evt), isLive),
      isLive: isLive,
    );
  }

  // 3. Clean standby state when no events exist
  return const NextCompetitionSummary(
    kind: NextCompetitionStateKind.standby,
    title: 'No Upcoming Competitions',
    locationLabel: 'Sanctioned tournaments will appear here as soon as announced.',
    statusChipLabel: 'STANDBY',
  );
}

/// Athlete Arena `Next Competition` hub card (WO-04).
class ArenaNextCompetitionCard extends StatelessWidget {
  final NextCompetitionSummary summary;

  const ArenaNextCompetitionCard({
    super.key,
    required this.summary,
  });

  @override
  Widget build(BuildContext context) {
    final bool isRegistered =
        summary.kind == NextCompetitionStateKind.registered;
    final bool isSpotlight =
        summary.kind == NextCompetitionStateKind.openSpotlight;
    final Color borderColor = summary.isLive
        ? AppTheme.crimson.withValues(alpha: 0.65)
        : (isRegistered
            ? AppTheme.emerald.withValues(alpha: 0.55)
            : const Color(0x38FFFFFF));

    return Container(
      key: const ValueKey('arena_next_competition_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xE614171D),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isRegistered
                        ? Icons.verified_rounded
                        : Icons.emoji_events_outlined,
                    size: 14,
                    color: isRegistered
                        ? AppTheme.emerald
                        : AppTheme.goldPrimary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isRegistered
                        ? 'NEXT COMPETITION'
                        : (isSpotlight
                            ? 'SANCTIONED EVENT SPOTLIGHT'
                            : 'COMPETITION SCHEDULE'),
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                      color: isRegistered
                          ? AppTheme.emerald
                          : AppTheme.goldPrimary,
                    ),
                  ),
                ],
              ),
              if (isSpotlight)
                EventStatusBadge(
                  status: summary.statusChipLabel,
                  compact: true,
                )
              else
                StatusChip(
                  label: summary.statusChipLabel,
                  color: summary.isLive
                      ? AppTheme.crimson
                      : (isRegistered ? AppTheme.emerald : AppTheme.goldPrimary),
                ),
              if (summary.countdownLabel != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A0C10),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0x40D4AF37)),
                  ),
                  child: Text(
                    summary.countdownLabel!,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontMono,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.goldLight,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            summary.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPure,
              height: 1.2,
            ),
          ),
          if (summary.divisionSummary != null) ...[
            const SizedBox(height: 5),
            Text(
              summary.divisionSummary!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.goldPrimary,
              ),
            ),
          ],
          const SizedBox(height: 5),
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: 13.5,
                color: AppTheme.textSecondary,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  summary.locationLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (isRegistered && summary.eventId != null)
            Row(
              children: [
                Expanded(
                  child: CrystalActionButton(
                    label: 'EVENT HUB',
                    icon: Icons.emoji_events_outlined,
                    accentColor: AppTheme.goldPrimary,
                    expand: true,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      context.push('/tournament/${summary.eventId}');
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: CrystalActionButton(
                    label: 'WEIGH-IN QR',
                    icon: Icons.qr_code_2_rounded,
                    accentColor: AppTheme.emerald,
                    expand: true,
                    onPressed: () => OfficialQrPassSheet.show(
                      context: context,
                      preferredEventId: summary.eventId,
                    ),
                  ),
                ),
              ],
            )
          else if (isSpotlight && summary.eventId != null)
            CrystalActionButton(
              label: 'VIEW TOURNAMENT',
              icon: Icons.arrow_forward_rounded,
              accentColor: AppTheme.goldPrimary,
              expand: true,
              onPressed: () {
                HapticFeedback.selectionClick();
                context.push('/tournament/${summary.eventId}');
              },
            )
          else
            CrystalActionButton(
              label: 'BROWSE COMPETITIONS',
              icon: Icons.emoji_events_outlined,
              accentColor: AppTheme.goldPrimary,
              expand: true,
              onPressed: () {
                HapticFeedback.selectionClick();
                MainShellScope.goToMainTabByPath(context, '/tournaments');
              },
            ),
        ],
      ),
    );
  }
}
