import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';
import '../providers/radar_provider.dart';

/// Renders an interactive, dual-theme, accessible Flutter widget marker for
/// any [RadarPin] on the live 2D `flutter_map` vector canvas.
///
/// Signal color semantics (paired with distinct shapes & icons):
/// - **Gold** (`tokens.primaryAccent`) — Sanctioned Event / Tournament
/// - **Steel Blue** (`tokens.combatSteelBlue`) — Verified Venue / Club
/// - **Crimson** (`tokens.combatCrimson`) — Live Sparring / Travel Beacon
class RadarPinMarker extends StatelessWidget {
  final RadarPin pin;
  final bool isSelected;
  final bool isOwned;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const RadarPinMarker({
    super.key,
    required this.pin,
    required this.isSelected,
    this.isOwned = false,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);

    if (pin.pinType == RadarPinType.beacon) {
      return _PulsingBeaconMarker(
        pin: pin,
        isSelected: isSelected,
        isOwned: isOwned,
        onTap: onTap,
        onLongPress: onLongPress,
      );
    }

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${pin.pinType.displayLabel}: ${pin.title}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        onLongPress: onLongPress == null
            ? null
            : () {
                HapticFeedback.heavyImpact();
                onLongPress!();
              },
        child: Center(
          child: AnimatedScale(
            scale: isSelected ? 1.22 : 1.0,
            duration: ReducedMotion.duration(
              context,
              const Duration(milliseconds: 180),
            ),
            curve: ReducedMotion.curve(context, Curves.easeOutCubic),
            child: _buildStaticMarkerBody(tokens),
          ),
        ),
      ),
    );
  }

  Widget _buildStaticMarkerBody(ArmSphereThemeTokens tokens) {
    switch (pin.pinType) {
      case RadarPinType.event:
        return Container(
          key: ValueKey<String>('radar_marker_event_${pin.id}'),
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: tokens.cardSurface,
            border: Border.all(
              color: isSelected
                  ? tokens.primaryAccentLight
                  : tokens.primaryAccent,
              width: isSelected ? 2.4 : 1.8,
            ),
            boxShadow: [
              BoxShadow(
                color: tokens.primaryAccent
                    .withValues(alpha: isSelected ? 0.52 : 0.30),
                blurRadius: isSelected ? 14 : 9,
                spreadRadius: isSelected ? 1.2 : 0.4,
              ),
            ],
          ),
          child: Icon(
            Icons.emoji_events_rounded,
            size: 20,
            color: tokens.primaryAccent,
          ),
        );

      case RadarPinType.venue:
      case RadarPinType.club:
        final steel = tokens.combatSteelBlue;
        return Container(
          key: ValueKey<String>('radar_marker_venue_${pin.id}'),
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: tokens.cardSurface,
            border: Border.all(
              color: isSelected ? tokens.primaryAccentLight : steel,
              width: isSelected ? 2.2 : 1.7,
            ),
            boxShadow: [
              BoxShadow(
                color: steel.withValues(alpha: isSelected ? 0.50 : 0.30),
                blurRadius: isSelected ? 12 : 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Icon(
            pin.pinType == RadarPinType.club
                ? Icons.fitness_center_rounded
                : Icons.storefront_rounded,
            size: 18,
            color: isSelected ? tokens.primaryAccentLight : steel,
          ),
        );

      case RadarPinType.informalEvent:
        return Container(
          key: ValueKey<String>('radar_marker_meetup_${pin.id}'),
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: tokens.cardSurface,
            border: Border.all(
              color: isSelected
                  ? tokens.primaryAccentLight
                  : AppTheme.highlightPurple,
              width: isSelected ? 2.2 : 1.6,
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.highlightPurple.withValues(alpha: 0.36),
                blurRadius: 10,
              ),
            ],
          ),
          child: const Icon(
            Icons.sports_martial_arts_rounded,
            size: 17,
            color: AppTheme.highlightPurple,
          ),
        );

      case RadarPinType.athlete:
        return Container(
          key: ValueKey<String>('radar_marker_athlete_${pin.id}'),
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppTheme.cyan.withValues(alpha: isSelected ? 0.24 : 0.14),
            border: Border.all(
              color: isSelected
                  ? AppTheme.cyan
                  : AppTheme.cyan.withValues(alpha: 0.55),
              width: isSelected ? 1.8 : 1.1,
            ),
          ),
          child: Center(
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tokens.cardSurface,
                border: Border.all(
                  color: isSelected ? tokens.textPure : AppTheme.cyan,
                  width: 1.4,
                ),
              ),
              child: Icon(
                Icons.person_rounded,
                size: 9,
                color: tokens.textPrimary,
              ),
            ),
          ),
        );

      case RadarPinType.beacon:
        return const SizedBox.shrink();
    }
  }
}

/// Restrained pulsing crimson beacon pin supporting tap, long-press, reduced
/// motion, off-screen TickerMode pause, and app lifecycle pause.
class _PulsingBeaconMarker extends StatefulWidget {
  final RadarPin pin;
  final bool isSelected;
  final bool isOwned;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _PulsingBeaconMarker({
    required this.pin,
    required this.isSelected,
    required this.isOwned,
    required this.onTap,
    this.onLongPress,
  });

  @override
  State<_PulsingBeaconMarker> createState() => _PulsingBeaconMarkerState();
}

class _PulsingBeaconMarkerState extends State<_PulsingBeaconMarker>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  bool _appResumed = true;

  bool get _isWidgetTest =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _syncPulse();
  }

  void _syncPulse() {
    if (!mounted) return;
    final reduced = ReducedMotion.isReduced(context);
    final tickerActive = TickerMode.of(context);
    final shouldPulse =
        !_isWidgetTest && !reduced && tickerActive && _appResumed;

    if (shouldPulse) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
      if (_controller.value != 0.0) {
        _controller.value = 0.0;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final reduced = ReducedMotion.isReduced(context);
    final crimson = tokens.combatCrimson;
    final isTravel =
        (widget.pin.beaconType ?? '').toUpperCase().contains('TRAVEL');

    return Semantics(
      button: true,
      selected: widget.isSelected,
      label: 'Live Beacon: ${widget.pin.title}',
      child: GestureDetector(
        key: ValueKey<String>('radar_marker_beacon_${widget.pin.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.mediumImpact();
          widget.onTap();
        },
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                HapticFeedback.heavyImpact();
                widget.onLongPress!();
              },
        child: AnimatedBuilder(
          animation: _controller,
          builder: (_, __) {
            final pulse = reduced ? 0.0 : _controller.value;
            final ringSize = reduced ? 42.0 : 28.0 + pulse * 26.0;
            final opacity =
                reduced ? 0.35 : (1.0 - pulse).clamp(0.0, 1.0) * 0.60;

            return SizedBox(
              width: 58,
              height: 58,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    key: ValueKey<String>(
                      'radar_beacon_pulse_ring_${widget.pin.id}',
                    ),
                    width: ringSize,
                    height: ringSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: crimson.withValues(alpha: opacity * 0.30),
                      border: Border.all(
                        color: crimson.withValues(alpha: opacity),
                        width: 1.5,
                      ),
                    ),
                  ),
                  AnimatedScale(
                    scale: widget.isSelected ? 1.18 : 1.0,
                    duration: ReducedMotion.duration(
                      context,
                      const Duration(milliseconds: 180),
                    ),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: crimson,
                        border: Border.all(
                          color: widget.isSelected || widget.isOwned
                              ? tokens.primaryAccentLight
                              : tokens.textPure,
                          width: widget.isSelected ? 2.4 : 1.6,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: crimson.withValues(alpha: 0.62),
                            blurRadius: widget.isSelected ? 14 : 9,
                            spreadRadius: 0.8,
                          ),
                        ],
                      ),
                      child: Icon(
                        isTravel
                            ? Icons.flight_takeoff_rounded
                            : Icons.local_fire_department_rounded,
                        size: 18,
                        color: tokens.textPure,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
