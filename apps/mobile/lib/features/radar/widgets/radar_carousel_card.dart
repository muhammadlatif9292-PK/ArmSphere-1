import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../providers/radar_provider.dart';

/// Safe turn-by-turn Google Maps navigation launcher with browser fallback.
class RadarDirectionsHelper {
  RadarDirectionsHelper._();

  static Future<void> openDirections(
    BuildContext context, {
    required double latitude,
    required double longitude,
    String? label,
  }) async {
    HapticFeedback.selectionClick();
    final Uri mapsUri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$latitude,$longitude',
    );
    try {
      final launchedExternal = await launchUrl(
        mapsUri,
        mode: LaunchMode.externalApplication,
      );
      if (launchedExternal) return;

      final launchedBrowser = await launchUrl(
        mapsUri,
        mode: LaunchMode.platformDefault,
      );
      if (launchedBrowser) return;

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(
              'Could not open directions${label != null ? ' for $label' : ''}.',
            ),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content:
                const Text('Unable to launch maps or browser on this device.'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    }
  }
}

/// Compact opaque dual-theme signal card docked in the bottom Radar carousel.
///
/// Color + icon + label semantics:
/// - **Gold** (`tokens.primaryAccent`) — Sanctioned Event / Tournament
/// - **Steel Blue** (`tokens.combatSteelBlue`) — Verified Venue / Club
/// - **Crimson** (`tokens.combatCrimson`) — Live Sparring / Travel Beacon
///
/// Displays sanitized venue/signal name, city, region, date, table count (only
/// when present), distance (only when real origin exists), and action buttons —
/// never raw latitude/longitude strings.
class RadarCarouselCard extends StatelessWidget {
  final RadarPin pin;
  final bool isSelected;
  final bool isOwned;
  final LatLng? referenceCenter;
  final VoidCallback onTapCard;
  final VoidCallback? onPrimaryAction;
  final VoidCallback? onDirections;
  final VoidCallback? onDeleteBeacon;

  const RadarCarouselCard({
    super.key,
    required this.pin,
    required this.isSelected,
    required this.isOwned,
    this.referenceCenter,
    required this.onTapCard,
    this.onPrimaryAction,
    this.onDirections,
    this.onDeleteBeacon,
  });

  Color _accentColor(ArmSphereThemeTokens tokens) {
    switch (pin.pinType) {
      case RadarPinType.event:
        return tokens.primaryAccent;
      case RadarPinType.venue:
      case RadarPinType.club:
        return tokens.combatSteelBlue;
      case RadarPinType.informalEvent:
        return AppTheme.highlightPurple;
      case RadarPinType.athlete:
        return AppTheme.cyan;
      case RadarPinType.beacon:
        return tokens.combatCrimson;
    }
  }

  IconData get _typeIcon {
    switch (pin.pinType) {
      case RadarPinType.event:
        return Icons.emoji_events_rounded;
      case RadarPinType.venue:
        return Icons.storefront_rounded;
      case RadarPinType.club:
        return Icons.fitness_center_rounded;
      case RadarPinType.informalEvent:
        return Icons.sports_martial_arts_rounded;
      case RadarPinType.athlete:
        return Icons.person_rounded;
      case RadarPinType.beacon:
        return (pin.beaconType ?? '').toUpperCase().contains('TRAVEL')
            ? Icons.flight_takeoff_rounded
            : Icons.local_fire_department_rounded;
    }
  }

  String get _typeBadgeLabel {
    switch (pin.pinType) {
      case RadarPinType.event:
        return 'SANCTIONED EVENT';
      case RadarPinType.venue:
        return pin.isVerified ? 'VERIFIED VENUE' : 'TRAINING VENUE';
      case RadarPinType.club:
        return 'CLUB / GYM';
      case RadarPinType.informalEvent:
        return 'PICKUP MEETUP';
      case RadarPinType.athlete:
        return 'ATHLETE • ~1 KM AREA';
      case RadarPinType.beacon:
        return (pin.beaconType ?? '').toUpperCase().contains('TRAVEL')
            ? 'TRAVELING PULLER'
            : 'LIVE SPARRING BEACON';
    }
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    const months = [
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
    final m = months[(local.month - 1).clamp(0, 11)];
    return '$m ${local.day}, ${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final accent = _accentColor(tokens);
    final distanceLabel = referenceCenter != null
        ? '${pin.distanceKmFrom(referenceCenter!).toStringAsFixed(1)} km'
        : null;

    final metaChips = <String>[];
    if (pin.pinType == RadarPinType.event && pin.startDate != null) {
      metaChips.add(_formatDate(pin.startDate!));
    }
    if (pin.pinType == RadarPinType.informalEvent && pin.scheduledAt != null) {
      metaChips.add(_formatDate(pin.scheduledAt!));
    }
    if (pin.tableCount != null && pin.tableCount! > 0) {
      metaChips.add(ArmSphereFormatters.formatProTables(pin.tableCount!));
    }
    if (pin.weightClass != null && pin.weightClass!.trim().isNotEmpty) {
      metaChips.add(pin.weightClass!.trim());
    }
    if (pin.armPreference != null && pin.armPreference!.trim().isNotEmpty) {
      metaChips.add(ArmSphereFormatters.formatArmLabel(pin.armPreference));
    }
    if (pin.pinType == RadarPinType.beacon && pin.expiryRemainingLabel != null) {
      metaChips.add(pin.expiryRemainingLabel!);
    }
    if (pin.isPendingOffline) {
      metaChips.add('SYNCING');
    }

    final locationLine = ArmSphereFormatters.formatPublicLocation(
      venueName: pin.subtitle.isNotEmpty ? pin.subtitle : pin.venue,
      address: pin.address,
      city: pin.city,
      province: pin.province,
      fallback: pin.pinType == RadarPinType.athlete
          ? 'Approximate ~1 km area'
          : 'Pinned on ArmSphere Radar',
    );

    return GestureDetector(
      key: ValueKey<String>('radar_carousel_card_${pin.id}'),
      onTap: onTapCard,
      child: AnimatedContainer(
        duration: ReducedMotion.duration(
          context,
          const Duration(milliseconds: 180),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          border: Border.all(
            color: isSelected
                ? accent.withValues(alpha: 0.90)
                : tokens.cardBorder,
            width: isSelected ? 1.6 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.54),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          // The carousel slot has a fixed height; hard-clip as a last resort so
          // extreme text scales can never throw a RenderFlex overflow.
          clipBehavior: Clip.hardEdge,
          children: [
            // Top Row: Accessible Signal Type Badge (color + icon + text) + Distance
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.55),
                        width: 0.9,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_typeIcon, size: 12, color: accent),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            _typeBadgeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.65,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (distanceLabel != null) ...[
                  const SizedBox(width: 8),
                  TabularMetricText(
                    distanceLabel,
                    style: TextStyle(
                      fontFamily: AppTheme.fontMono,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),

            // Title & Sanitized Location Line (zero raw lat/lng)
            StaticSafeNameText(
              pin.title,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: tokens.textPure,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              locationLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                fontSize: 12,
                color: tokens.textSecondary,
              ),
            ),

            if (metaChips.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: metaChips.take(4).map((chip) {
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: tokens.surfaceElevated,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: tokens.borderSubtle),
                    ),
                    child: TabularMetricText(
                      chip,
                      style: TextStyle(
                        fontFamily: AppTheme.fontMono,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: tokens.textPrimary,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 7),

            // Context Action Row
            Row(
              children: _buildActions(context, tokens),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildActions(
    BuildContext context,
    ArmSphereThemeTokens tokens,
  ) {
    switch (pin.pinType) {
      case RadarPinType.event:
        return [
          Expanded(
            child: _PrimaryMiniButton(
              label: 'View Details',
              icon: Icons.open_in_new_rounded,
              color: tokens.primaryAccent,
              textColor: tokens.canvas,
              onPressed: onPrimaryAction,
            ),
          ),
          const SizedBox(width: 8),
          _SecondaryMiniButton(
            label: 'Directions',
            icon: Icons.directions_rounded,
            onPressed: onDirections,
          ),
        ];

      case RadarPinType.venue:
        return [
          Expanded(
            child: _PrimaryMiniButton(
              label: 'Get Directions',
              icon: Icons.directions_rounded,
              color: tokens.primaryAccent,
              textColor: tokens.canvas,
              onPressed: onDirections,
            ),
          ),
          if (onPrimaryAction != null) ...[
            const SizedBox(width: 8),
            _SecondaryMiniButton(
              label: 'View Details',
              icon: Icons.info_outline_rounded,
              onPressed: onPrimaryAction,
            ),
          ],
        ];

      case RadarPinType.club:
        return [
          Expanded(
            child: _PrimaryMiniButton(
              label: 'Get Directions',
              icon: Icons.directions_rounded,
              color: tokens.primaryAccent,
              textColor: tokens.canvas,
              onPressed: onDirections,
            ),
          ),
        ];

      case RadarPinType.informalEvent:
        return [
          Expanded(
            child: _PrimaryMiniButton(
              label: 'View Meetup',
              icon: Icons.sports_martial_arts_rounded,
              color: tokens.primaryAccent,
              textColor: tokens.canvas,
              onPressed: onPrimaryAction,
            ),
          ),
          const SizedBox(width: 8),
          _SecondaryMiniButton(
            label: 'Directions',
            icon: Icons.directions_rounded,
            onPressed: onDirections,
          ),
        ];

      case RadarPinType.athlete:
        return [
          Expanded(
            child: _PrimaryMiniButton(
              label: 'View Profile',
              icon: Icons.person_outline_rounded,
              color: tokens.primaryAccent,
              textColor: tokens.canvas,
              onPressed: onPrimaryAction,
            ),
          ),
        ];

      case RadarPinType.beacon:
        if (isOwned) {
          return [
            Expanded(
              child: _PrimaryMiniButton(
                label: 'Delete Beacon',
                icon: Icons.delete_outline_rounded,
                color: tokens.combatCrimson,
                textColor: tokens.textPure,
                onPressed: onDeleteBeacon,
              ),
            ),
            const SizedBox(width: 8),
            _SecondaryMiniButton(
              label: 'Directions',
              icon: Icons.directions_rounded,
              onPressed: onDirections,
            ),
          ];
        }
        return [
          Expanded(
            child: _PrimaryMiniButton(
              label: 'Message',
              icon: Icons.chat_bubble_outline_rounded,
              color: tokens.combatCrimson,
              textColor: tokens.textPure,
              onPressed: onPrimaryAction,
            ),
          ),
          const SizedBox(width: 8),
          _SecondaryMiniButton(
            label: 'Directions',
            icon: Icons.directions_rounded,
            onPressed: onDirections,
          ),
        ];
    }
  }
}

class _PrimaryMiniButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final Color textColor;
  final VoidCallback? onPressed;

  const _PrimaryMiniButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.textColor,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 15),
        label: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: textColor,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          ),
          textStyle: const TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _SecondaryMiniButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  const _SecondaryMiniButton({
    required this.label,
    required this.icon,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return SizedBox(
      height: 36,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 15, color: tokens.primaryAccent),
        label: Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: tokens.textPrimary,
          ),
        ),
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: tokens.primaryAccent.withValues(alpha: 0.45)),
          backgroundColor: tokens.surfaceElevated,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          ),
        ),
      ),
    );
  }
}

/// Subtle empty-beacon prompt card displayed when the user has no active beacon.
class RadarEmptyBeaconPromptCard extends StatelessWidget {
  final VoidCallback onDropBeacon;

  const RadarEmptyBeaconPromptCard({
    super.key,
    required this.onDropBeacon,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final crimson = tokens.combatCrimson;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        border: Border.all(
          color: crimson.withValues(alpha: 0.50),
          width: 1.1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: crimson.withValues(alpha: 0.16),
              border: Border.all(
                color: crimson.withValues(alpha: 0.55),
              ),
            ),
            child: Icon(
              Icons.podcasts_rounded,
              color: crimson,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'LOOKING FOR A TABLE?',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: crimson,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  "Drop a Beacon to let nearby athletes know you're looking for a match.",
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    fontSize: 12.2,
                    height: 1.3,
                    color: tokens.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            onPressed: () {
              HapticFeedback.mediumImpact();
              onDropBeacon();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: crimson,
              foregroundColor: tokens.textPure,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              ),
            ),
            child: const Text(
              'Drop',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
