import 'package:flutter/gestures.dart';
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
import 'next_competition_card.dart';

enum ArenaCarouselSlideKind {
  registeredEvent,
  teamWar,
  upcomingTournament,
  standby,
}

/// Pure, testable view model for each card in [ArenaUpcomingCarousel].
@immutable
class ArenaCarouselSlide {
  final String keyId;
  final ArenaCarouselSlideKind kind;
  final bool isLive;
  final DateTime? sortDateUtc;
  final NextCompetitionSummary? competition;
  final Map<String, dynamic>? teamChallenge;

  const ArenaCarouselSlide({
    required this.keyId,
    required this.kind,
    this.isLive = false,
    this.sortDateUtc,
    this.competition,
    this.teamChallenge,
  });
}

const List<String> _kCarouselMonths = <String>[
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

const Set<String> _kInactiveChallengeStatuses = <String>{
  'COMPLETED',
  'CANCELLED',
  'CANCELED',
  'DECLINED',
  'EXPIRED',
  'WITHDRAWN',
  'REJECTED',
};

const Set<String> _kLiveChallengeStatuses = <String>{
  'IN_PROGRESS',
  'LIVE',
  'SCORECARD_PENDING',
};

DateTime? _parseCarouselDate(Map<String, dynamic> map, List<String> keys) {
  for (final k in keys) {
    final raw = map[k];
    if (raw == null) continue;
    final parsed = DateTime.tryParse(raw.toString())?.toUtc();
    if (parsed != null) return parsed;
  }
  return null;
}

String? _formatCarouselDate(DateTime? utc) {
  if (utc == null) return null;
  final local = utc.toLocal();
  final month = _kCarouselMonths[(local.month - 1).clamp(0, 11)];
  return '$month ${local.day}, ${local.year}';
}

String? _formatCarouselCountdown(
  DateTime? start,
  bool isLive,
  DateTime referenceNow,
) {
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

String _formatChallengeStatusLabel(String rawStatus) {
  switch (rawStatus.toUpperCase()) {
    case 'IN_PROGRESS':
    case 'LIVE':
      return 'LIVE WAR';
    case 'SCORECARD_PENDING':
      return 'SCORECARD PENDING';
    case 'SCHEDULED':
      return 'SCHEDULED';
    case 'SCHEDULE_PROPOSED':
      return 'SCHEDULE PROPOSED';
    case 'LINEUP_LOCKED':
      return 'LINEUP LOCKED';
    case 'COUNTER_PROPOSED':
      return 'COUNTER PROPOSED';
    case 'PENDING_MIRROR':
      return 'AWAITING MIRROR';
    case 'PENDING_MATCHUP':
      return 'PENDING MATCHUP';
    default:
      return rawStatus.replaceAll('_', ' ').toUpperCase();
  }
}

/// Builds the ordered, deduplicated carousel slides combining:
/// 1. Active registered tournaments
/// 2. Active / upcoming Team Wars (Club Wars) for the athlete's teams
/// 3. Nearest upcoming / live sanctioned tournaments
/// Falls back to a single honest standby slide ONLY when zero real items exist.
List<ArenaCarouselSlide> buildArenaCarouselSlides({
  required List<NextCompetitionSummary> activeRegistrations,
  required List<Map<String, dynamic>> tournaments,
  required List<Map<String, dynamic>> teamChallenges,
  DateTime? now,
  int maxSlides = 8,
}) {
  final referenceNow = (now ?? DateTime.now()).toUtc();
  final farFuture = referenceNow.add(const Duration(days: 3650));

  final Map<String, DateTime?> tournamentDateById = <String, DateTime?>{};
  for (final t in tournaments) {
    final id = t['id']?.toString().trim() ?? '';
    if (id.isNotEmpty) {
      tournamentDateById[id] = _parseCarouselDate(
        t,
        const <String>['startDate', 'date', 'scheduledAt'],
      );
    }
  }

  final List<ArenaCarouselSlide> registeredSlides = <ArenaCarouselSlide>[];
  final Set<String> seenEventIds = <String>{};

  for (final reg in activeRegistrations) {
    final eventId = reg.eventId?.trim() ?? '';
    if (eventId.isNotEmpty && !seenEventIds.add(eventId)) {
      continue;
    }
    registeredSlides.add(
      ArenaCarouselSlide(
        keyId: eventId.isNotEmpty
            ? 'reg_$eventId'
            : 'reg_${reg.registrationId ?? reg.title}',
        kind: ArenaCarouselSlideKind.registeredEvent,
        isLive: reg.isLive,
        sortDateUtc: eventId.isNotEmpty ? tournamentDateById[eventId] : null,
        competition: reg,
      ),
    );
  }

  final List<ArenaCarouselSlide> warSlides = <ArenaCarouselSlide>[];
  final Set<String> seenChallengeIds = <String>{};

  for (final rawChallenge in teamChallenges) {
    final challengeId = rawChallenge['id']?.toString().trim() ?? '';
    if (challengeId.isEmpty || !seenChallengeIds.add(challengeId)) {
      continue;
    }
    final status =
        (rawChallenge['status'] ?? '').toString().trim().toUpperCase();
    if (_kInactiveChallengeStatuses.contains(status)) {
      continue;
    }
    final isLive = _kLiveChallengeStatuses.contains(status);
    final sortDate = _parseCarouselDate(
      rawChallenge,
      const <String>[
        'scheduledAt',
        'scheduledDate',
        'proposedDate',
        'matchDate',
        'startDate',
        'updatedAt',
        'createdAt',
      ],
    );
    warSlides.add(
      ArenaCarouselSlide(
        keyId: 'war_$challengeId',
        kind: ArenaCarouselSlideKind.teamWar,
        isLive: isLive,
        sortDateUtc: sortDate,
        teamChallenge: Map<String, dynamic>.from(rawChallenge),
      ),
    );
  }

  final List<ArenaCarouselSlide> openTournamentSlides = <ArenaCarouselSlide>[];
  for (final evt in tournaments) {
    final evtId = evt['id']?.toString().trim() ?? '';
    if (evtId.isEmpty || seenEventIds.contains(evtId)) {
      continue;
    }
    final st = (evt['status'] ?? '').toString().trim().toUpperCase();
    if (st == 'COMPLETED' ||
        st == 'FINISHED' ||
        st == 'CANCELLED' ||
        st == 'CANCELED' ||
        st == 'DRAFT') {
      continue;
    }
    seenEventIds.add(evtId);
    final isLive =
        st == 'LIVE' || st == 'ONGOING' || st == 'IN_PROGRESS';
    final startUtc = _parseCarouselDate(
      evt,
      const <String>['startDate', 'date', 'scheduledAt'],
    );
    final location = ArmSphereFormatters.formatPublicLocation(
      venueName: (evt['venue'] ?? evt['venueName'])?.toString(),
      city: evt['city']?.toString(),
      province: evt['province']?.toString(),
      fallback: 'Venue Announced Soon',
    );

    openTournamentSlides.add(
      ArenaCarouselSlide(
        keyId: 'evt_$evtId',
        kind: ArenaCarouselSlideKind.upcomingTournament,
        isLive: isLive,
        sortDateUtc: startUtc,
        competition: NextCompetitionSummary(
          kind: NextCompetitionStateKind.openSpotlight,
          eventId: evtId,
          title: evt['name']?.toString().trim().isNotEmpty == true
              ? evt['name'].toString().trim()
              : 'Sanctioned Tournament',
          locationLabel: location,
          statusChipLabel:
              ArmSphereFormatters.formatTournamentStatus(st).toUpperCase(),
          rawEventStatus: st.isEmpty ? 'SCHEDULED' : st,
          eventDateLabel: _formatCarouselDate(startUtc),
          countdownLabel:
              _formatCarouselCountdown(startUtc, isLive, referenceNow),
          isLive: isLive,
        ),
      ),
    );
  }

  int compareByDate(ArenaCarouselSlide a, ArenaCarouselSlide b) {
    final dA = a.sortDateUtc ?? farFuture;
    final dB = b.sortDateUtc ?? farFuture;
    return dA.compareTo(dB);
  }

  registeredSlides.sort((a, b) {
    if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
    return compareByDate(a, b);
  });
  warSlides.sort((a, b) {
    if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
    return compareByDate(a, b);
  });
  openTournamentSlides.sort((a, b) {
    if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
    return compareByDate(a, b);
  });

  final List<ArenaCarouselSlide> combined = <ArenaCarouselSlide>[
    ...registeredSlides.where((s) => s.isLive),
    ...warSlides.where((s) => s.isLive),
    ...registeredSlides.where((s) => !s.isLive),
    ...warSlides.where((s) => !s.isLive),
    ...openTournamentSlides,
  ];

  if (combined.isEmpty) {
    return const <ArenaCarouselSlide>[
      ArenaCarouselSlide(
        keyId: 'standby',
        kind: ArenaCarouselSlideKind.standby,
        competition: NextCompetitionSummary(
          kind: NextCompetitionStateKind.standby,
          title: 'No Upcoming Competitions',
          locationLabel:
              'Sanctioned tournaments and Team Wars will appear here as soon as announced.',
          statusChipLabel: 'STANDBY',
        ),
      ),
    ];
  }

  return combined.take(maxSlides).toList(growable: false);
}

/// Smart swipeable Arena carousel showcasing registered events, active Team Wars,
/// and nearest upcoming sanctioned tournaments with luminous pill/dot pagination
/// and tabular slide counters (`01 / 04`).
class ArenaUpcomingCarousel extends StatefulWidget {
  final List<ArenaCarouselSlide> slides;
  final WidgetRef? ref;
  final void Function(String eventId, String? registrationId)? onOpenQrPass;
  final void Function(String eventId)? onOpenEventHub;
  final void Function(String challengeId)? onOpenTeamWar;

  const ArenaUpcomingCarousel({
    super.key,
    required this.slides,
    this.ref,
    this.onOpenQrPass,
    this.onOpenEventHub,
    this.onOpenTeamWar,
  });

  @override
  State<ArenaUpcomingCarousel> createState() => _ArenaUpcomingCarouselState();
}

class _ArenaCarouselDragScrollBehavior extends MaterialScrollBehavior {
  const _ArenaCarouselDragScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };
}

class _ArenaUpcomingCarouselState extends State<ArenaUpcomingCarousel> {
  static const double _kViewportFraction = 0.90;

  late final PageController _pageController;
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(
      viewportFraction: _kViewportFraction,
      keepPage: false,
    );
  }

  @override
  void didUpdateWidget(covariant ArenaUpcomingCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.slides.isNotEmpty && _activeIndex >= widget.slides.length) {
      _activeIndex = 0;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _jumpToSlide(int index) {
    if (index < 0 || index >= widget.slides.length) return;
    HapticFeedback.selectionClick();
    setState(() => _activeIndex = index);
    if (!_pageController.hasClients) return;
    final bool disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _pageController.jumpToPage(index);
    } else {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final slides = widget.slides.isNotEmpty
        ? widget.slides
        : buildArenaCarouselSlides(
            activeRegistrations: const <NextCompetitionSummary>[],
            tournaments: const <Map<String, dynamic>>[],
            teamChallenges: const <Map<String, dynamic>>[],
          );
    final bool hasMultiple = slides.length > 1;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final int safeActiveIndex = _activeIndex.clamp(0, slides.length - 1);

    final bool hasTeamWar =
        slides.any((s) => s.kind == ArenaCarouselSlideKind.teamWar);

    return Column(
      key: const ValueKey('arena_upcoming_carousel'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  hasTeamWar
                      ? 'UPCOMING EVENTS & TEAM WARS'
                      : 'UPCOMING COMPETITIONS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                    fontSize: 10.5,
                    color: tokens.textMuted,
                  ),
                ),
              ),
              if (hasMultiple)
                TabularMetricText(
                  '${(safeActiveIndex + 1).toString().padLeft(2, '0')} / ${slides.length.toString().padLeft(2, '0')}',
                  key: const ValueKey('arena_carousel_counter'),
                  style: TextStyle(
                    fontFamily: AppTheme.fontMono,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: tokens.primaryAccentLight,
                  ),
                ),
            ],
          ),
        ),
        if (!hasMultiple)
          _buildSlideCard(context, slides.first, tokens)
        else
          SizedBox(
            height: (() {
              final double scale = MediaQuery.textScalerOf(context).scale(1.0);
              return scale > 1.0 ? 232.0 + (scale - 1.0) * 140.0 : 232.0;
            })(),
            child: ScrollConfiguration(
              behavior: const _ArenaCarouselDragScrollBehavior(),
              child: PageView.builder(
                key: const ValueKey('arena_carousel_pageview'),
                controller: _pageController,
                itemCount: slides.length,
                padEnds: true,
                physics: const BouncingScrollPhysics(),
                onPageChanged: (index) {
                  if (_activeIndex != index) {
                    HapticFeedback.selectionClick();
                    setState(() => _activeIndex = index);
                  }
                },
                itemBuilder: (context, index) {
                  final slide = slides[index];
                  final Color glowColor = slide.isLive ||
                          slide.kind == ArenaCarouselSlideKind.teamWar
                      ? tokens.combatCrimson
                      : tokens.primaryAccent;
                  final card = _buildSlideCard(context, slide, tokens);

                  Widget wrapped = Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 4,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: index == safeActiveIndex
                            ? <BoxShadow>[
                                BoxShadow(
                                  color: glowColor.withValues(
                                    alpha: tokens.isLight ? 0.14 : 0.20,
                                  ),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                  spreadRadius: -5,
                                ),
                              ]
                            : const <BoxShadow>[],
                      ),
                      child: card,
                    ),
                  );

                  if (reduceMotion) return wrapped;

                  return AnimatedBuilder(
                    animation: _pageController,
                    child: card,
                    builder: (context, child) {
                      double delta = (index - safeActiveIndex).abs().toDouble();
                      if (_pageController.hasClients &&
                          _pageController.position.haveDimensions) {
                        final page = _pageController.page ??
                            _pageController.initialPage.toDouble();
                        delta = (page - index).abs().clamp(0.0, 1.0);
                      }
                      final double clamped = delta.clamp(0.0, 1.0);
                      final double scale = 1.0 - (clamped * 0.055);
                      final double opacity = 1.0 - (clamped * 0.24);
                      final double shiftY = clamped * 4.0;
                      final bool isFocused = clamped < 0.35;

                      return Transform.translate(
                        offset: Offset(0, shiftY),
                        child: Transform.scale(
                          scale: scale,
                          alignment: Alignment.center,
                          child: Opacity(
                            opacity: opacity,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 4,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  boxShadow: isFocused
                                      ? <BoxShadow>[
                                          BoxShadow(
                                            color: glowColor.withValues(
                                              alpha: tokens.isLight
                                                  ? 0.14
                                                  : 0.20,
                                            ),
                                            blurRadius: 16,
                                            offset: const Offset(0, 6),
                                            spreadRadius: -5,
                                          ),
                                        ]
                                      : const <BoxShadow>[],
                                ),
                                child: child,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        if (hasMultiple) ...[
          const SizedBox(height: 10),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.recessedSurface.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: tokens.cardBorder.withValues(alpha: 0.85),
                  width: 1.0,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _CarouselArrowButton(
                    key: const ValueKey('arena_carousel_prev'),
                    icon: Icons.chevron_left_rounded,
                    tooltip: 'Previous card',
                    enabled: safeActiveIndex > 0,
                    tokens: tokens,
                    onTap: () => _jumpToSlide(safeActiveIndex - 1),
                  ),
                  const SizedBox(width: 8),
                  for (int i = 0; i < slides.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    _CarouselDotPill(
                      key: ValueKey('arena_carousel_dot_$i'),
                      active: i == safeActiveIndex,
                      isTeamWar:
                          slides[i].kind == ArenaCarouselSlideKind.teamWar,
                      isLive: slides[i].isLive,
                      tokens: tokens,
                      reduceMotion: reduceMotion,
                      onTap: () => _jumpToSlide(i),
                    ),
                  ],
                  const SizedBox(width: 8),
                  _CarouselArrowButton(
                    key: const ValueKey('arena_carousel_next'),
                    icon: Icons.chevron_right_rounded,
                    tooltip: 'Next card',
                    enabled: safeActiveIndex < slides.length - 1,
                    tokens: tokens,
                    onTap: () => _jumpToSlide(safeActiveIndex + 1),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSlideCard(
    BuildContext context,
    ArenaCarouselSlide slide,
    ArmSphereThemeTokens tokens,
  ) {
    switch (slide.kind) {
      case ArenaCarouselSlideKind.teamWar:
        return _TeamWarCarouselCard(
          challenge: slide.teamChallenge ?? const <String, dynamic>{},
          isLive: slide.isLive,
          tokens: tokens,
          onOpenTeamWar: widget.onOpenTeamWar,
        );
      case ArenaCarouselSlideKind.registeredEvent:
      case ArenaCarouselSlideKind.upcomingTournament:
      case ArenaCarouselSlideKind.standby:
        return _EventCarouselCard(
          summary: slide.competition!,
          tokens: tokens,
          ref: widget.ref,
          onOpenEventHub: widget.onOpenEventHub,
          onOpenQrPass: widget.onOpenQrPass,
        );
    }
  }
}

class _CarouselArrowButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final ArmSphereThemeTokens tokens;
  final VoidCallback onTap;

  const _CarouselArrowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color color = enabled
        ? tokens.primaryAccentLight
        : tokens.textMuted.withValues(alpha: 0.35);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(99),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Icon(icon, size: 17, color: color),
          ),
        ),
      ),
    );
  }
}

class _CarouselDotPill extends StatelessWidget {
  final bool active;
  final bool isTeamWar;
  final bool isLive;
  final ArmSphereThemeTokens tokens;
  final bool reduceMotion;
  final VoidCallback onTap;

  const _CarouselDotPill({
    super.key,
    required this.active,
    required this.isTeamWar,
    required this.isLive,
    required this.tokens,
    required this.reduceMotion,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color activeColor = isLive
        ? tokens.combatCrimson
        : (isTeamWar ? tokens.combatCrimson : tokens.primaryAccent);
    final Color inactiveColor = isLive
        ? tokens.combatCrimson.withValues(alpha: 0.35)
        : tokens.cardBorder;

    return Semantics(
      button: true,
      selected: active,
      label: active ? 'Current slide' : 'Go to slide',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 1),
          child: AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            width: active ? 22 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: active ? activeColor : inactiveColor,
              borderRadius: BorderRadius.circular(99),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.45),
                        blurRadius: 8,
                        spreadRadius: 0.2,
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _EventCarouselCard extends StatelessWidget {
  final NextCompetitionSummary summary;
  final ArmSphereThemeTokens tokens;
  final WidgetRef? ref;
  final void Function(String eventId)? onOpenEventHub;
  final void Function(String eventId, String? registrationId)? onOpenQrPass;

  const _EventCarouselCard({
    required this.summary,
    required this.tokens,
    this.ref,
    this.onOpenEventHub,
    this.onOpenQrPass,
  });

  @override
  Widget build(BuildContext context) {
    final bool isRegistered =
        summary.kind == NextCompetitionStateKind.registered;
    final bool isSpotlight =
        summary.kind == NextCompetitionStateKind.openSpotlight;
    final Color accentColor = summary.isLive
        ? tokens.combatCrimson
        : (isRegistered ? tokens.semanticEmerald : tokens.primaryAccent);
    final Color borderColor = summary.isLive
        ? tokens.combatCrimson.withValues(alpha: 0.72)
        : (isRegistered
            ? tokens.semanticEmerald.withValues(alpha: 0.55)
            : tokens.cardBorder);

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        gradient: tokens.cardGlassGradient,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isRegistered
                        ? Icons.verified_rounded
                        : Icons.emoji_events_outlined,
                    size: 14,
                    color: accentColor,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isRegistered
                          ? 'REGISTERED EVENT'
                          : (isSpotlight
                              ? 'SANCTIONED EVENT'
                              : 'COMPETITION SCHEDULE'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                        color: accentColor,
                      ),
                    ),
                  ),
                  if (summary.countdownLabel != null) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: tokens.canvas,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: accentColor.withValues(alpha: 0.42),
                          ),
                        ),
                        child: TabularMetricText(
                          summary.countdownLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontMono,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: summary.isLive
                                ? tokens.combatCrimson
                                : tokens.primaryAccentLight,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (isSpotlight)
                    EventStatusBadge(
                      status: summary.rawEventStatus ?? summary.statusChipLabel,
                      compact: true,
                    )
                  else
                    StatusChip(
                      label: summary.statusChipLabel,
                      color: accentColor,
                    ),
                  if (summary.paymentState != null &&
                      summary.paymentState!.status != PkrPaymentUiStatus.free)
                    PkrPaymentStatusChip(
                      paymentState: summary.paymentState!,
                      compact: true,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              StaticSafeNameText(
                summary.title,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                  height: 1.18,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 3,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        size: 13,
                        color: tokens.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          summary.locationLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (summary.eventDateLabel != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 12,
                          color: tokens.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: TabularMetricText(
                            summary.eventDateLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontBody,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (isRegistered && summary.eventId != null)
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
                      if (onOpenEventHub != null) {
                        onOpenEventHub!(summary.eventId!);
                      } else {
                        context.push('/tournament/${summary.eventId}');
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: summary.isPaymentCleared
                      ? CrystalActionButton(
                          label: 'WEIGH-IN QR',
                          icon: Icons.qr_code_2_rounded,
                          accentColor: tokens.semanticEmerald,
                          expand: true,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            if (onOpenQrPass != null) {
                              onOpenQrPass!(
                                summary.eventId!,
                                summary.registrationId,
                              );
                            } else {
                              OfficialQrPassSheet.show(
                                context: context,
                                ref: ref,
                                preferredEventId: summary.eventId,
                                preferredRegistrationId: summary.registrationId,
                              );
                            }
                          },
                        )
                      : CrystalActionButton(
                          label: summary.paymentState?.shortActionLabel ??
                              'SUBMIT PAYMENT',
                          icon: Icons.account_balance_wallet_outlined,
                          accentColor: tokens.semanticAmber,
                          expand: true,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            if (onOpenEventHub != null) {
                              onOpenEventHub!(summary.eventId!);
                            } else {
                              context.push('/tournament/${summary.eventId}');
                            }
                          },
                        ),
                ),
              ],
            )
          else if (isSpotlight && summary.eventId != null)
            CrystalActionButton(
              label: 'VIEW EVENT',
              icon: Icons.arrow_forward_rounded,
              accentColor: tokens.primaryAccent,
              expand: true,
              onPressed: () {
                HapticFeedback.selectionClick();
                if (onOpenEventHub != null) {
                  onOpenEventHub!(summary.eventId!);
                } else {
                  context.push('/tournament/${summary.eventId}');
                }
              },
            )
          else
            CrystalActionButton(
              label: 'EXPLORE EVENTS',
              icon: Icons.travel_explore_rounded,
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

class _TeamWarCarouselCard extends StatelessWidget {
  final Map<String, dynamic> challenge;
  final bool isLive;
  final ArmSphereThemeTokens tokens;
  final void Function(String challengeId)? onOpenTeamWar;

  const _TeamWarCarouselCard({
    required this.challenge,
    required this.isLive,
    required this.tokens,
    this.onOpenTeamWar,
  });

  String _teamName(dynamic teamObj, String fallback) {
    if (teamObj is Map) {
      final name = (teamObj['name'] ?? teamObj['teamName'])?.toString().trim();
      if (name != null && name.isNotEmpty) return name;
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final challengeId = challenge['id']?.toString().trim() ?? '';
    final status =
        (challenge['status'] ?? 'PENDING_MATCHUP').toString().trim().toUpperCase();
    final mode = (challenge['mode'] ?? '').toString().trim().toUpperCase();
    final bool isOfficial = mode == 'OFFICIAL_RATED';
    final String challengerName =
        _teamName(challenge['challengerTeam'], 'Challenger');
    final String opponentName =
        _teamName(challenge['opponentTeam'], 'Opponent');
    final int cScore = (challenge['challengerScore'] as num?)?.toInt() ?? 0;
    final int oScore = (challenge['opponentScore'] as num?)?.toInt() ?? 0;
    final bool showScore =
        isLive || cScore > 0 || oScore > 0 || status == 'SCORECARD_PENDING';
    final DateTime? scheduledUtc = _parseCarouselDate(
      challenge,
      const <String>['scheduledAt', 'scheduledDate', 'proposedDate'],
    );
    final String? dateLabel = _formatCarouselDate(scheduledUtc);
    final Color warAccent =
        isLive ? tokens.combatCrimson : tokens.primaryAccent;

    return Container(
      key: ValueKey('arena_team_war_card_$challengeId'),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tokens.combatCrimson.withValues(alpha: isLive ? 0.16 : 0.08),
            tokens.cardSurface,
            tokens.recessedSurface,
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: tokens.combatCrimson.withValues(alpha: isLive ? 0.72 : 0.42),
          width: 1.15,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 14,
                    color: tokens.combatCrimson,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isOfficial ? 'TEAM WAR • OFFICIAL' : 'TEAM WAR • CLUB',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                        color: tokens.combatCrimson,
                      ),
                    ),
                  ),
                  StatusChip(
                    label: _formatChallengeStatusLabel(status),
                    color: warAccent,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      challengerName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.textPrimary,
                        height: 1.15,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.recessedSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: tokens.combatCrimson.withValues(alpha: 0.4),
                        ),
                      ),
                      child: TabularMetricText(
                        showScore ? '$cScore : $oScore' : 'VS',
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                          color: isLive
                              ? tokens.combatCrimson
                              : tokens.primaryAccentLight,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      opponentName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.textPrimary,
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    dateLabel != null
                        ? Icons.calendar_today_outlined
                        : Icons.groups_outlined,
                    size: 12,
                    color: tokens.textMuted,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      dateLabel != null
                          ? 'Scheduled $dateLabel'
                          : 'Team-vs-Team Fight Card',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          CrystalActionButton(
            label: isLive ? 'OPEN LIVE WAR CARD' : 'OPEN WAR CARD',
            icon: Icons.sports_kabaddi_rounded,
            accentColor: tokens.combatCrimson,
            expand: true,
            onPressed: challengeId.isEmpty
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    if (onOpenTeamWar != null) {
                      onOpenTeamWar!(challengeId);
                    } else {
                      context.push('/team-challenges/$challengeId');
                    }
                  },
          ),
        ],
      ),
    );
  }
}
