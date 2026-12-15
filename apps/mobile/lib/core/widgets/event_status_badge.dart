import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Canonical event lifecycle badge model shared across Event Cards,
/// Event Details, Federation Profile, My Competitions, and Athlete Arena (WO-08).
class EventStatusStyle {
  final String canonicalKey;
  final String label;
  final Color color;
  final IconData icon;
  final bool isLive;

  const EventStatusStyle({
    required this.canonicalKey,
    required this.label,
    required this.color,
    required this.icon,
    this.isLive = false,
  });
}

/// Pure resolver mapping any backend tournament status string into a single
/// truthful Forged Mythic Slate badge specification.
///
/// Reconciles backend enum values (`DRAFT | PUBLISHED | REGISTRATION_OPEN |
/// ONGOING | COMPLETED` plus `WEIGH_IN` / `REGISTRATION_CLOSED` / `CANCELLED`)
/// so a `PUBLISHED` or `DRAFT` event never falsely advertises open registration.
EventStatusStyle resolveEventStatusStyle(
  String? rawStatus, {
  bool? registrationOpen,
  ArmSphereThemeTokens? tokens,
}) {
  final normalized = (rawStatus ?? '').trim().toUpperCase();
  final liveColor = tokens?.combatCrimson ?? AppTheme.combatEmberCrimson;
  final openColor = tokens?.semanticEmerald ?? AppTheme.emerald;
  final closedColor = tokens?.semanticAmber ?? AppTheme.amber;
  final publishedColor = tokens?.primaryAccent ?? AppTheme.mythicGold;
  final weighInColor = tokens?.combatSteelBlue ?? AppTheme.glacialSteelBlue;
  final completedColor = tokens?.textMuted ?? AppTheme.textMuted;
  final scheduledColor = tokens?.primaryAccent ?? AppTheme.goldPrimary;

  switch (normalized) {
    case 'LIVE':
    case 'IN_PROGRESS':
    case 'ONGOING':
    case 'ACTIVE':
      return EventStatusStyle(
        canonicalKey: 'LIVE',
        label: 'LIVE NOW',
        color: liveColor,
        icon: Icons.sensors_rounded,
        isLive: true,
      );
    case 'REGISTRATION_OPEN':
    case 'OPEN':
    case 'ACCEPTING_ENTRIES':
      return EventStatusStyle(
        canonicalKey: 'REGISTRATION_OPEN',
        label: 'REGISTRATION OPEN',
        color: openColor,
        icon: Icons.how_to_reg_rounded,
      );
    case 'REGISTRATION_CLOSED':
    case 'ENTRIES_CLOSED':
      return EventStatusStyle(
        canonicalKey: 'REGISTRATION_CLOSED',
        label: 'REGISTRATION CLOSED',
        color: closedColor,
        icon: Icons.lock_clock_outlined,
      );
    case 'PUBLISHED':
    case 'APPROVED':
    case 'RELEASED':
      if (registrationOpen == true) {
        return EventStatusStyle(
          canonicalKey: 'REGISTRATION_OPEN',
          label: 'REGISTRATION OPEN',
          color: openColor,
          icon: Icons.how_to_reg_rounded,
        );
      }
      if (registrationOpen == false) {
        return EventStatusStyle(
          canonicalKey: 'REGISTRATION_CLOSED',
          label: 'REGISTRATION CLOSED',
          color: closedColor,
          icon: Icons.lock_clock_outlined,
        );
      }
      return EventStatusStyle(
        canonicalKey: 'PUBLISHED',
        label: 'PUBLISHED',
        color: publishedColor,
        icon: Icons.campaign_outlined,
      );
    case 'WEIGH_IN':
    case 'WEIGH_IN_OPEN':
    case 'CHECK_IN':
    case 'CHECK_IN_OPEN':
      return EventStatusStyle(
        canonicalKey: 'WEIGH_IN',
        label: 'WEIGH-IN OPEN',
        color: weighInColor,
        icon: Icons.monitor_weight_outlined,
      );
    case 'COMPLETED':
    case 'FINISHED':
    case 'CLOSED':
      return EventStatusStyle(
        canonicalKey: 'COMPLETED',
        label: 'COMPLETED',
        color: completedColor,
        icon: Icons.verified_outlined,
      );
    case 'CANCELLED':
    case 'CANCELED':
      return EventStatusStyle(
        canonicalKey: 'CANCELLED',
        label: 'CANCELLED',
        color: liveColor,
        icon: Icons.cancel_outlined,
      );
    case 'DRAFT':
      return EventStatusStyle(
        canonicalKey: 'DRAFT',
        label: 'DRAFT',
        color: closedColor,
        icon: Icons.edit_note_rounded,
      );
    case 'UPCOMING':
    case 'SCHEDULED':
    default:
      return EventStatusStyle(
        canonicalKey: 'SCHEDULED',
        label: 'SCHEDULED',
        color: scheduledColor,
        icon: Icons.event_available_outlined,
      );
  }
}

/// Unified, WCAG-AA readable Event Status Badge (WO-08 / MYTH-01 / MYTH-06A).
class EventStatusBadge extends StatelessWidget {
  final String? status;
  final bool compact;
  final bool? registrationOpen;

  const EventStatusBadge({
    super.key,
    required this.status,
    this.compact = false,
    this.registrationOpen,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final spec = resolveEventStatusStyle(
      status,
      registrationOpen: registrationOpen,
      tokens: tokens,
    );
    final bool isJadeBadge = spec.canonicalKey == 'REGISTRATION_OPEN';
    return Semantics(
      label: 'Event status: ${spec.label}',
      // Isolate the badge into its own semantics node: with the default
      // implicit merging, the label would merge with the child Text's label
      // (e.g. "Event status: LIVE NOW\nLIVE NOW") and exact-label matchers
      // would no longer find the badge.
      container: true,
      explicitChildNodes: true,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 9,
          vertical: compact ? 3 : 4,
        ),
        decoration: BoxDecoration(
          color: isJadeBadge
              ? tokens.jadeBadgeSurface
              : spec.color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(compact ? 6 : 8),
          border: Border.all(
            color: isJadeBadge
                ? tokens.jadeBadgeBorder
                : spec.color.withValues(alpha: 0.55),
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              spec.icon,
              size: compact ? 11 : 12,
              color: spec.color,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                spec.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: compact ? 9.5 : 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: spec.color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
