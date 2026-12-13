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
}) {
  final normalized = (rawStatus ?? '').trim().toUpperCase();
  switch (normalized) {
    case 'LIVE':
    case 'IN_PROGRESS':
    case 'ONGOING':
    case 'ACTIVE':
      return const EventStatusStyle(
        canonicalKey: 'LIVE',
        label: 'LIVE NOW',
        color: AppTheme.combatEmberCrimson,
        icon: Icons.sensors_rounded,
        isLive: true,
      );
    case 'REGISTRATION_OPEN':
    case 'OPEN':
    case 'ACCEPTING_ENTRIES':
      return const EventStatusStyle(
        canonicalKey: 'REGISTRATION_OPEN',
        label: 'REGISTRATION OPEN',
        color: AppTheme.emerald,
        icon: Icons.how_to_reg_rounded,
      );
    case 'REGISTRATION_CLOSED':
    case 'ENTRIES_CLOSED':
      return const EventStatusStyle(
        canonicalKey: 'REGISTRATION_CLOSED',
        label: 'REGISTRATION CLOSED',
        color: AppTheme.amber,
        icon: Icons.lock_clock_outlined,
      );
    case 'PUBLISHED':
    case 'APPROVED':
    case 'RELEASED':
      if (registrationOpen == true) {
        return const EventStatusStyle(
          canonicalKey: 'REGISTRATION_OPEN',
          label: 'REGISTRATION OPEN',
          color: AppTheme.emerald,
          icon: Icons.how_to_reg_rounded,
        );
      }
      if (registrationOpen == false) {
        return const EventStatusStyle(
          canonicalKey: 'REGISTRATION_CLOSED',
          label: 'REGISTRATION CLOSED',
          color: AppTheme.amber,
          icon: Icons.lock_clock_outlined,
        );
      }
      return const EventStatusStyle(
        canonicalKey: 'PUBLISHED',
        label: 'PUBLISHED',
        color: AppTheme.mythicGold,
        icon: Icons.campaign_outlined,
      );
    case 'WEIGH_IN':
    case 'WEIGH_IN_OPEN':
    case 'CHECK_IN':
    case 'CHECK_IN_OPEN':
      return const EventStatusStyle(
        canonicalKey: 'WEIGH_IN',
        label: 'WEIGH-IN OPEN',
        color: AppTheme.glacialSteelBlue,
        icon: Icons.monitor_weight_outlined,
      );
    case 'COMPLETED':
    case 'FINISHED':
    case 'CLOSED':
      return const EventStatusStyle(
        canonicalKey: 'COMPLETED',
        label: 'COMPLETED',
        color: AppTheme.textMuted,
        icon: Icons.verified_outlined,
      );
    case 'CANCELLED':
    case 'CANCELED':
      return const EventStatusStyle(
        canonicalKey: 'CANCELLED',
        label: 'CANCELLED',
        color: AppTheme.error,
        icon: Icons.cancel_outlined,
      );
    case 'DRAFT':
      return const EventStatusStyle(
        canonicalKey: 'DRAFT',
        label: 'DRAFT',
        color: AppTheme.amber,
        icon: Icons.edit_note_rounded,
      );
    case 'UPCOMING':
    case 'SCHEDULED':
    default:
      return const EventStatusStyle(
        canonicalKey: 'SCHEDULED',
        label: 'SCHEDULED',
        color: AppTheme.goldPrimary,
        icon: Icons.event_available_outlined,
      );
  }
}

/// Unified, WCAG-AA readable Event Status Badge (WO-08 / MYTH-01).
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
    final spec = resolveEventStatusStyle(
      status,
      registrationOpen: registrationOpen,
    );
    return Semantics(
      label: 'Event status: ${spec.label}',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 9,
          vertical: compact ? 3 : 4,
        ),
        decoration: BoxDecoration(
          color: spec.color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(compact ? 6 : 8),
          border: Border.all(
            color: spec.color.withValues(alpha: 0.55),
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
            Text(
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
          ],
        ),
      ),
    );
  }
}
