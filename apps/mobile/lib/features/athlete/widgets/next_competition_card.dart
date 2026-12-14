import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/event_status_badge.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/official_qr_pass_sheet.dart';
import '../../../core/widgets/status_chip.dart';
import '../../tournament/widgets/pkr_payment_widgets.dart';

enum NextCompetitionStateKind {
  registered,
  openSpotlight,
  standby,
}

const List<String> _kMonthsShort = <String>[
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

String? _formatEventDateLabel(DateTime? startUtc) {
  if (startUtc == null) return null;
  final d = startUtc.toLocal();
  final month = _kMonthsShort[(d.month - 1).clamp(0, 11)];
  return '$month ${d.day}, ${d.year}';
}

/// Pure, testable view model for the Arena `Next Competition` card (WO-04 + MYTH-03).
class NextCompetitionSummary {
  final NextCompetitionStateKind kind;
  final String? eventId;
  final String? registrationId;
  final String title;
  final String? divisionSummary;
  final String locationLabel;
  final String statusChipLabel;
  final String? rawEventStatus;
  final String? eventDateLabel;
  final String? countdownLabel;
  final bool isLive;
  final PkrRegistrationPaymentState? paymentState;
  final String? paymentStatusChipLabel;
  final bool isPaymentCleared;

  const NextCompetitionSummary({
    required this.kind,
    this.eventId,
    this.registrationId,
    required this.title,
    this.divisionSummary,
    required this.locationLabel,
    required this.statusChipLabel,
    this.rawEventStatus,
    this.eventDateLabel,
    this.countdownLabel,
    this.isLive = false,
    this.paymentState,
    this.paymentStatusChipLabel,
    this.isPaymentCleared = true,
  });
}

DateTime? _parseStartDate(Map<String, dynamic> map) {
  final raw = map['startDate'] ?? map['date'] ?? map['scheduledAt'];
  if (raw == null) return null;
  return DateTime.tryParse(raw.toString())?.toUtc();
}

String? _buildCountdown(DateTime? start, bool isLive, DateTime referenceNow) {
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

bool _isInactiveRegStatus(String status) {
  return status == 'CANCELLED' ||
      status == 'CANCELED' ||
      status == 'WITHDRAWN' ||
      status == 'REJECTED' ||
      status == 'REVOKED' ||
      status == 'DISQUALIFIED';
}

bool _isClosedEventStatus(String status) {
  return status == 'COMPLETED' ||
      status == 'CANCELLED' ||
      status == 'CANCELED' ||
      status == 'FINISHED';
}

/// Merges `myRegistrationsProvider` records with per-event registrations
/// resolved through `TournamentOfflineStore.findAthleteRegistrationForTournament`
/// (which inspects Hive `local_my_registrations`, `tournament['myRegistration']`,
/// `tournament['appliedAthletes']`, and server registrations) so `Arena` and
/// `Competitions` have 100% registration parity.
List<Map<String, dynamic>> mergeAthleteRegistrationsForArena({
  required List<Map<String, dynamic>> myRegistrations,
  required List<Map<String, dynamic>> tournaments,
  Map<String, dynamic>? Function(Map<String, dynamic> tournament)?
      resolveTournamentRegistration,
}) {
  final Map<String, Map<String, dynamic>> byEventId =
      <String, Map<String, dynamic>>{};
  final List<Map<String, dynamic>> withoutEventId = <Map<String, dynamic>>[];

  for (final raw in myRegistrations) {
    final map = Map<String, dynamic>.from(raw);
    final eventId =
        (map['eventId'] ?? map['tournamentId'])?.toString().trim() ?? '';
    if (eventId.isEmpty) {
      withoutEventId.add(map);
    } else {
      byEventId[eventId] = map;
    }
  }

  for (final t in tournaments) {
    final eventId = t['id']?.toString().trim() ?? '';
    if (eventId.isEmpty) continue;

    Map<String, dynamic>? discovered;
    if (resolveTournamentRegistration != null) {
      discovered = resolveTournamentRegistration(t);
    } else if (t['myRegistration'] is Map) {
      discovered = Map<String, dynamic>.from(t['myRegistration'] as Map);
    }
    if (discovered == null) continue;

    final existing = byEventId[eventId];
    final merged = <String, dynamic>{
      ...discovered,
      if (existing != null) ...existing,
      'eventId': eventId,
      if ((discovered['eventName'] ?? existing?['eventName'] ?? t['name']) !=
          null)
        'eventName':
            (existing?['eventName'] ?? discovered['eventName'] ?? t['name'])
                .toString(),
      if ((discovered['eventStatus'] ??
              existing?['eventStatus'] ??
              t['status']) !=
          null)
        'eventStatus': (existing?['eventStatus'] ??
                discovered['eventStatus'] ??
                t['status'])
            .toString(),
    };
    byEventId[eventId] = merged;
  }

  return <Map<String, dynamic>>[
    ...byEventId.values,
    ...withoutEventId,
  ];
}

/// Resolves ALL active, eligible upcoming/live registrations sorted
/// deterministically (LIVE events first, then nearest startDate — never arbitrary `[0]`).
List<NextCompetitionSummary> resolveActiveRegistrationSummaries({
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

  final activeRegs = registrations.where((reg) {
    final regStatus = (reg['status'] ?? reg['registrationStatus'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    if (_isInactiveRegStatus(regStatus)) {
      return false;
    }
    final eventId =
        (reg['eventId'] ?? reg['tournamentId'])?.toString().trim() ?? '';
    final evt = eventsById[eventId];
    final evtStatus =
        (evt?['status'] ?? reg['eventStatus'] ?? '').toString().trim().toUpperCase();
    if (_isClosedEventStatus(evtStatus)) {
      return false;
    }
    return true;
  }).toList();

  bool isLiveEvent(Map<String, dynamic> reg) {
    final eventId =
        (reg['eventId'] ?? reg['tournamentId'])?.toString().trim() ?? '';
    final evt = eventsById[eventId];
    final evtStatus =
        (evt?['status'] ?? reg['eventStatus'] ?? '').toString().trim().toUpperCase();
    return evtStatus == 'LIVE' ||
        evtStatus == 'ONGOING' ||
        evtStatus == 'IN_PROGRESS';
  }

  activeRegs.sort((a, b) {
    final liveA = isLiveEvent(a);
    final liveB = isLiveEvent(b);
    if (liveA != liveB) return liveA ? -1 : 1;

    final evtA =
        eventsById[(a['eventId'] ?? a['tournamentId'])?.toString().trim() ?? ''];
    final evtB =
        eventsById[(b['eventId'] ?? b['tournamentId'])?.toString().trim() ?? ''];
    final dA =
        _parseStartDate(evtA ?? a) ?? referenceNow.add(const Duration(days: 3650));
    final dB =
        _parseStartDate(evtB ?? b) ?? referenceNow.add(const Duration(days: 3650));
    return dA.compareTo(dB);
  });

  return activeRegs.map((reg) {
    final eventId =
        (reg['eventId'] ?? reg['tournamentId'])?.toString().trim();
    final registrationId =
        (reg['id'] ?? reg['registrationId'])?.toString().trim();
    final evt = eventId != null ? eventsById[eventId] : null;
    final evtStatus =
        (evt?['status'] ?? reg['eventStatus'] ?? '').toString().trim().toUpperCase();
    final isLive = evtStatus == 'LIVE' ||
        evtStatus == 'ONGOING' ||
        evtStatus == 'IN_PROGRESS';
    final regStatus = (reg['status'] ?? '').toString().trim().toUpperCase();

    final title = (reg['eventName'] ?? evt?['name'] ?? 'Sanctioned Competition')
        .toString()
        .trim();

    final rawArm =
        (reg['arm'] ?? reg['registeredArm'] ?? reg['armCode'])?.toString().trim() ??
            '';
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
      if (rawArm.isNotEmpty) ArmSphereFormatters.formatArmLabel(rawArm),
    ].where((p) => p.isNotEmpty).toList();

    final location = ArmSphereFormatters.formatPublicLocation(
      venueName: (evt?['venue'] ?? evt?['venueName'])?.toString(),
      city: (evt?['city'] ?? reg['city'])?.toString(),
      province: (evt?['province'] ?? reg['province'])?.toString(),
      fallback: 'Venue Announced Soon',
    );

    final startUtc = _parseStartDate(evt ?? reg);
    final resolvedPayment = resolveRegistrationPaymentState(reg, event: evt);
    final showPaymentChip = resolvedPayment.status != PkrPaymentUiStatus.free;
    final String statusChipLabel = !resolvedPayment.isWeighInCleared
        ? resolvedPayment.chipLabel
        : (isLive
            ? 'REGISTERED • LIVE'
            : (regStatus == 'CHECKED_IN' || regStatus == 'WEIGHED_IN'
                ? 'CHECKED IN'
                : 'REGISTERED'));

    return NextCompetitionSummary(
      kind: NextCompetitionStateKind.registered,
      eventId: (eventId != null && eventId.isNotEmpty) ? eventId : null,
      registrationId:
          (registrationId != null && registrationId.isNotEmpty)
              ? registrationId
              : null,
      title: title,
      divisionSummary: divParts.isNotEmpty ? divParts.join(' • ') : null,
      locationLabel: location,
      statusChipLabel: statusChipLabel,
      rawEventStatus: evtStatus.isNotEmpty ? evtStatus : null,
      eventDateLabel: _formatEventDateLabel(startUtc),
      countdownLabel: _buildCountdown(startUtc, isLive, referenceNow),
      isLive: isLive,
      paymentState: showPaymentChip ? resolvedPayment : null,
      paymentStatusChipLabel: showPaymentChip ? resolvedPayment.chipLabel : null,
      isPaymentCleared: resolvedPayment.isWeighInCleared,
    );
  }).toList();
}

/// Resolves the athlete's real next competition from registrations and tournaments.
/// Never hardcodes placeholder event names or raw GPS coordinates.
NextCompetitionSummary resolveNextCompetitionSummary({
  required List<Map<String, dynamic>> registrations,
  required List<Map<String, dynamic>> tournaments,
  DateTime? now,
}) {
  final referenceNow = (now ?? DateTime.now()).toUtc();

  // 1. Prioritize active athlete registrations (live first, then nearest upcoming)
  final activeSummaries = resolveActiveRegistrationSummaries(
    registrations: registrations,
    tournaments: tournaments,
    now: referenceNow,
  );
  if (activeSummaries.isNotEmpty) {
    return activeSummaries.first;
  }

  // 2. Fallback: 1 open or upcoming sanctioned tournament spotlight
  final openEvents = tournaments.where((t) {
    final st = (t['status'] ?? '').toString().trim().toUpperCase();
    return st != 'COMPLETED' &&
        st != 'FINISHED' &&
        st != 'CANCELLED' &&
        st != 'CANCELED' &&
        st != 'DRAFT';
  }).toList();

  if (openEvents.isNotEmpty) {
    openEvents.sort((a, b) {
      final dA =
          _parseStartDate(a) ?? referenceNow.add(const Duration(days: 3650));
      final dB =
          _parseStartDate(b) ?? referenceNow.add(const Duration(days: 3650));
      return dA.compareTo(dB);
    });

    final evt = openEvents.first;
    final evtStatus = (evt['status'] ?? 'SCHEDULED').toString().trim().toUpperCase();
    final isLive = evtStatus == 'LIVE' ||
        evtStatus == 'ONGOING' ||
        evtStatus == 'IN_PROGRESS';
    final location = ArmSphereFormatters.formatPublicLocation(
      venueName: (evt['venue'] ?? evt['venueName'])?.toString(),
      city: evt['city']?.toString(),
      province: evt['province']?.toString(),
      fallback: 'Venue Announced Soon',
    );
    final startUtc = _parseStartDate(evt);

    return NextCompetitionSummary(
      kind: NextCompetitionStateKind.openSpotlight,
      eventId: evt['id']?.toString().trim(),
      title: (evt['name']?.toString().trim().isNotEmpty == true)
          ? evt['name'].toString().trim()
          : 'Sanctioned Tournament',
      locationLabel: location,
      statusChipLabel:
          ArmSphereFormatters.formatTournamentStatus(evtStatus).toUpperCase(),
      rawEventStatus: evtStatus,
      eventDateLabel: _formatEventDateLabel(startUtc),
      countdownLabel: _buildCountdown(startUtc, isLive, referenceNow),
      isLive: isLive,
    );
  }

  // 3. Clean standby state when no events exist
  return const NextCompetitionSummary(
    kind: NextCompetitionStateKind.standby,
    title: 'No Upcoming Competitions',
    locationLabel:
        'Sanctioned tournaments will appear here as soon as announced.',
    statusChipLabel: 'STANDBY',
  );
}

/// Athlete Arena `Next Competition` hub card (WO-04 + MYTH-03).
///
/// Supports multiple active registrations with an explicit selector defaulting
/// to the nearest/live eligible event, passing the exact selected `eventId`
/// and `registrationId` into [OfficialQrPassSheet.show].
class ArenaNextCompetitionCard extends StatefulWidget {
  final NextCompetitionSummary summary;
  final List<NextCompetitionSummary> activeRegistrations;
  final WidgetRef? ref;
  final void Function(String eventId, String? registrationId)? onOpenQrPass;
  final void Function(String eventId)? onOpenEventHub;

  const ArenaNextCompetitionCard({
    super.key,
    required this.summary,
    this.activeRegistrations = const <NextCompetitionSummary>[],
    this.ref,
    this.onOpenQrPass,
    this.onOpenEventHub,
  });

  @override
  State<ArenaNextCompetitionCard> createState() =>
      _ArenaNextCompetitionCardState();
}

class _ArenaNextCompetitionCardState extends State<ArenaNextCompetitionCard> {
  int _selectedIndex = 0;

  @override
  void didUpdateWidget(covariant ArenaNextCompetitionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeRegistrations.isNotEmpty &&
        _selectedIndex >= widget.activeRegistrations.length) {
      _selectedIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final bool hasMultipleRegistrations = widget.activeRegistrations.length > 1;
    final NextCompetitionSummary activeSummary =
        widget.activeRegistrations.isNotEmpty
            ? widget.activeRegistrations[
                _selectedIndex.clamp(0, widget.activeRegistrations.length - 1)]
            : widget.summary;

    final bool isRegistered =
        activeSummary.kind == NextCompetitionStateKind.registered;
    final bool isSpotlight =
        activeSummary.kind == NextCompetitionStateKind.openSpotlight;
    final Color borderColor = activeSummary.isLive
        ? tokens.combatCrimson.withValues(alpha: 0.72)
        : (isRegistered
            ? tokens.emerald.withValues(alpha: 0.55)
            : tokens.cardBorder);

    return Container(
      key: const ValueKey('arena_next_competition_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        gradient: tokens.cardGlassGradient,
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
                    color: isRegistered ? tokens.emerald : tokens.primaryAccent,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      isRegistered
                          ? 'NEXT COMPETITION'
                          : (isSpotlight
                              ? 'SANCTIONED EVENT SPOTLIGHT'
                              : 'COMPETITION SCHEDULE'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                        color: isRegistered
                            ? tokens.emerald
                            : tokens.primaryAccent,
                      ),
                    ),
                  ),
                ],
              ),
              if (isSpotlight)
                EventStatusBadge(
                  status: activeSummary.rawEventStatus ??
                      activeSummary.statusChipLabel,
                  compact: true,
                )
              else
                StatusChip(
                  label: activeSummary.statusChipLabel,
                  color: activeSummary.isLive
                      ? tokens.combatCrimson
                      : (isRegistered ? tokens.emerald : tokens.primaryAccent),
                ),
              if (activeSummary.countdownLabel != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tokens.canvas,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: TabularMetricText(
                    activeSummary.countdownLabel!,
                    style: TextStyle(
                      fontFamily: AppTheme.fontMono,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: tokens.primaryAccentLight,
                    ),
                  ),
                ),
            ],
          ),

          // Explicit selector strip when athlete has multiple active registrations
          if (hasMultipleRegistrations) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              key: const ValueKey('next_comp_selector_strip'),
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (int i = 0; i < widget.activeRegistrations.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    _RegistrationSelectorPill(
                      key: ValueKey('next_comp_selector_$i'),
                      label:
                          '${i + 1}/${widget.activeRegistrations.length} · ${widget.activeRegistrations[i].title}',
                      selected: i == _selectedIndex,
                      tokens: tokens,
                      onTap: () {
                        if (i != _selectedIndex) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedIndex = i);
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],

          const SizedBox(height: 10),
          StaticSafeNameText(
            activeSummary.title,
            maxLines: 2,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: tokens.textPrimary,
              height: 1.2,
            ),
          ),
          if (activeSummary.divisionSummary != null) ...[
            const SizedBox(height: 5),
            Text(
              activeSummary.divisionSummary!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.primaryAccent,
              ),
            ),
          ],
          const SizedBox(height: 5),
          Row(
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 13.5,
                color: tokens.textSecondary,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  activeSummary.locationLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (activeSummary.eventDateLabel != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 12.5,
                  color: tokens.textMuted,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: TabularMetricText(
                    activeSummary.eventDateLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (activeSummary.paymentState != null &&
              activeSummary.paymentState!.status != PkrPaymentUiStatus.free) ...[
            const SizedBox(height: 8),
            PkrPaymentStatusChip(
              paymentState: activeSummary.paymentState!,
              compact: true,
            ),
          ],
          const SizedBox(height: 14),
          if (isRegistered && activeSummary.eventId != null)
            Row(
              children: [
                Expanded(
                  child: CrystalActionButton(
                    label: 'EVENT HUB',
                    icon: Icons.emoji_events_outlined,
                    accentColor: tokens.primaryAccent,
                    expand: true,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      if (widget.onOpenEventHub != null) {
                        widget.onOpenEventHub!(activeSummary.eventId!);
                      } else {
                        context.push('/tournament/${activeSummary.eventId}');
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: activeSummary.isPaymentCleared
                      ? CrystalActionButton(
                          label: 'WEIGH-IN QR',
                          icon: Icons.qr_code_2_rounded,
                          accentColor: tokens.emerald,
                          expand: true,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            if (widget.onOpenQrPass != null) {
                              widget.onOpenQrPass!(
                                activeSummary.eventId!,
                                activeSummary.registrationId,
                              );
                            } else {
                              OfficialQrPassSheet.show(
                                context: context,
                                ref: widget.ref,
                                preferredEventId: activeSummary.eventId,
                                preferredRegistrationId:
                                    activeSummary.registrationId,
                              );
                            }
                          },
                        )
                      : CrystalActionButton(
                          label: activeSummary.paymentState?.shortActionLabel ??
                              'SUBMIT PAYMENT',
                          icon: Icons.account_balance_wallet_outlined,
                          accentColor: activeSummary.paymentState
                                  ?.resolveColor(tokens) ??
                              tokens.semanticAmber,
                          expand: true,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            context.push(
                              '/tournament/${activeSummary.eventId}/register',
                            );
                          },
                        ),
                ),
              ],
            )
          else if (isSpotlight && activeSummary.eventId != null)
            CrystalActionButton(
              label: 'VIEW TOURNAMENT',
              icon: Icons.arrow_forward_rounded,
              accentColor: tokens.primaryAccent,
              expand: true,
              onPressed: () {
                HapticFeedback.selectionClick();
                if (widget.onOpenEventHub != null) {
                  widget.onOpenEventHub!(activeSummary.eventId!);
                } else {
                  context.push('/tournament/${activeSummary.eventId}');
                }
              },
            )
          else
            CrystalActionButton(
              label: 'BROWSE COMPETITIONS',
              icon: Icons.emoji_events_outlined,
              accentColor: tokens.primaryAccent,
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

class _RegistrationSelectorPill extends StatelessWidget {
  final String label;
  final bool selected;
  final ArmSphereThemeTokens tokens;
  final VoidCallback onTap;

  const _RegistrationSelectorPill({
    super.key,
    required this.label,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 196),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: selected
                ? tokens.primaryAccent.withValues(alpha: 0.18)
                : tokens.canvas.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? tokens.primaryAccent.withValues(alpha: 0.75)
                  : tokens.cardBorder,
              width: selected ? 1.1 : 1.0,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? tokens.primaryAccentLight : tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
