import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../utils/display_formatters.dart';
import 'crystal_slash_painter.dart';
import 'elevated_action_card.dart';
import 'hold_to_peek_text.dart';
import 'mythic_fighter_avatar.dart';
import 'organization_crest_avatar.dart';
import 'status_chip.dart';

/// Resolves a normalized issuer summary from any backend certification map.
({
  String issuerType,
  String issuerName,
  String? issuerAbbreviation,
  String? logoUrl,
  String badgeLabel,
}) resolveCertificationIssuerInfo(Map<String, dynamic> cert) {
  final rawType = (cert['issuerType'] ?? '').toString().trim().toUpperCase();
  final rawOrgName = (cert['issuingOrganizationName'] ??
          cert['issuerDisplayName'] ??
          cert['issuingBody'] ??
          '')
      .toString()
      .trim();
  final rawTeamName = (cert['issuingTeamName'] ??
          cert['teamName'] ??
          (rawType == 'TEAM' ? cert['issuerDisplayName'] : null) ??
          '')
      .toString()
      .trim();
  final explicitAbbr = (cert['issuingOrganizationAbbreviation'] ??
          cert['issuerAbbreviation'] ??
          '')
      .toString()
      .trim();
  final logoUrl = (cert['issuingOrganizationLogoUrl'] ??
          cert['organizationLogoUrl'] ??
          cert['issuerLogoUrl'] ??
          '')
      .toString()
      .trim();

  String issuerType = rawType;
  if (issuerType.isEmpty) {
    if (cert['issuingTeamId'] != null || rawTeamName.isNotEmpty) {
      issuerType = 'TEAM';
    } else if (cert['issuingOrganizationId'] != null ||
        (rawOrgName.isNotEmpty &&
            !rawOrgName.toLowerCase().contains('armsphere'))) {
      issuerType = 'ORGANIZATION';
    } else {
      issuerType = 'ARMSPHERE';
    }
  }

  String issuerName;
  if (issuerType == 'ARMSPHERE') {
    issuerName = 'ArmSphere';
  } else if (issuerType == 'TEAM') {
    issuerName = rawTeamName.isNotEmpty
        ? rawTeamName
        : (rawOrgName.isNotEmpty ? rawOrgName : 'Eligible Team');
  } else {
    issuerName = ArmSphereFormatters.formatOrganizationName(
      rawOrgName,
      fallback: 'Sanctioning Organization',
    );
  }

  final abbr = issuerType == 'ORGANIZATION'
      ? ArmSphereFormatters.formatOrganizationAbbreviation(
          issuerName,
          explicitAbbreviation: explicitAbbr.isNotEmpty ? explicitAbbr : null,
          fallback: 'ORG',
        )
      : (explicitAbbr.isNotEmpty ? explicitAbbr : null);

  final rawBadge = (cert['badgeLabel'] ?? '').toString().trim();
  final shortIssuerLabel = (issuerType == 'ORGANIZATION' && abbr != null && abbr.isNotEmpty)
      ? abbr
      : issuerName;
  final badgeLabel = rawBadge.isNotEmpty
      ? rawBadge
      : 'Certified by $shortIssuerLabel';

  return (
    issuerType: issuerType,
    issuerName: issuerName,
    issuerAbbreviation: abbr,
    logoUrl: logoUrl.isNotEmpty ? logoUrl : null,
    badgeLabel: badgeLabel,
  );
}

/// Shared dual-theme card displaying a single referee certification record
/// with its issuer crest (`OrganizationCrestAvatar`, ArmSphere seal, or Team badge),
/// `"Certified by ..."` badge label, level, dates, status, and override/revocation note.
class RefereeCertificationListCard extends StatelessWidget {
  final Map<String, dynamic> cert;
  final CrystalSlashVariant? slashVariant;
  final bool compact;

  const RefereeCertificationListCard({
    super.key,
    required this.cert,
    this.slashVariant,
    this.compact = false,
  });

  StatusType _resolveStatusType(String status) {
    final upper = status.toUpperCase();
    if (upper == 'ACTIVE') return StatusType.success;
    if (upper == 'PENDING' || upper == 'SUSPENDED') return StatusType.warning;
    return StatusType.error;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final info = resolveCertificationIssuerInfo(cert);
    final level = (cert['certificationLevel'] ??
            cert['legacyTierLabel'] ??
            'OFFICIAL REFEREE')
        .toString()
        .trim();
    final status = (cert['status'] ?? 'ACTIVE').toString().trim().toUpperCase();

    final issuedRaw = cert['issuedAt']?.toString();
    final issuedDate =
        (issuedRaw != null && issuedRaw.isNotEmpty && issuedRaw != 'null')
            ? issuedRaw.split('T').first
            : null;
    final expiresRaw = cert['expiresAt']?.toString();
    final expiresDate =
        (expiresRaw != null && expiresRaw.isNotEmpty && expiresRaw != 'null')
            ? expiresRaw.split('T').first
            : null;

    final overrideNote = (cert['overrideNote'] ?? '').toString().trim();
    final revokedReason = (cert['revokedReason'] ?? '').toString().trim();

    final Widget crestWidget;
    if (info.issuerType == 'ORGANIZATION') {
      crestWidget = OrganizationCrestAvatar(
        logoUrl: info.logoUrl,
        organizationName: info.issuerName,
        abbreviation: info.issuerAbbreviation,
        size: compact ? 38 : 42,
        semanticLabel: '${info.issuerName} certification issuer crest',
      );
    } else if (info.issuerType == 'TEAM') {
      crestWidget = OrganizationCrestAvatar(
        logoUrl: info.logoUrl,
        organizationName: info.issuerName,
        size: compact ? 38 : 42,
        borderColor: tokens.semanticEmerald.withValues(alpha: 0.75),
        semanticLabel: '${info.issuerName} team issuer crest',
      );
    } else {
      crestWidget = Container(
        width: compact ? 38 : 42,
        height: compact ? 38 : 42,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tokens.denseCardSurface,
          border: Border.all(
            color: tokens.primaryAccent.withValues(alpha: 0.75),
            width: 1.4,
          ),
        ),
        child: Icon(
          Icons.verified_rounded,
          color: tokens.primaryAccent,
          size: compact ? 20 : 22,
        ),
      );
    }

    return ElevatedActionCard(
      slashVariant: slashVariant,
      padding: EdgeInsets.all(compact ? 12 : 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          crestWidget,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: HoldToPeekText(
                        level,
                        label: 'Credential',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: compact ? 13.5 : 14.5,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusChip(
                      label: status,
                      type: _resolveStatusType(status),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                HoldToPeekText(
                  info.badgeLabel,
                  label: 'Issuing Authority',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.primaryAccent,
                  ),
                ),
                if (info.issuerType == 'ORGANIZATION' &&
                    info.issuerName != info.issuerAbbreviation &&
                    !info.badgeLabel.contains(info.issuerName)) ...[
                  const SizedBox(height: 2),
                  HoldToPeekText(
                    info.issuerName,
                    label: 'Organization',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
                if (issuedDate != null || expiresDate != null) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      if (issuedDate != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.calendar_today_outlined,
                              size: 11.5,
                              color: tokens.textMuted,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Issued $issuedDate',
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.textSecondary,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.event_outlined,
                            size: 12,
                            color: tokens.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            expiresDate != null
                                ? 'Expires $expiresDate'
                                : 'Active Credential',
                            style: TextStyle(
                              fontSize: 11,
                              color: tokens.textMuted,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
                if (overrideNote.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Override note: $overrideNote',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
                if (status == 'REVOKED' && revokedReason.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Revoked reason: $revokedReason',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: tokens.combatCrimson,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Subtle collapsible `(i) Badge & Ring Key` legend explaining all 4 circular
/// avatar verification/role rings cleanly without visual clutter.
class AvatarRingLegendButton extends StatefulWidget {
  final String label;
  final bool initiallyExpanded;

  const AvatarRingLegendButton({
    super.key,
    this.label = 'Badge & Ring Key',
    this.initiallyExpanded = false,
  });

  @override
  State<AvatarRingLegendButton> createState() => _AvatarRingLegendButtonState();
}

class _AvatarRingLegendButtonState extends State<AvatarRingLegendButton> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            key: const ValueKey<String>('avatar_ring_legend_toggle'),
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _expanded = !_expanded);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 14.5,
                    color: tokens.primaryAccent,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    widget.label,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                      letterSpacing: 0.3,
                      color: tokens.primaryAccent,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 15,
                    color: tokens.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 6),
          ElevatedActionCard(
            key: const ValueKey<String>('avatar_ring_legend_panel'),
            enableSlashes: false,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final ringState in ArmSphereAvatarRingState.values)
                  _RingLegendRow(
                    spec: resolveAvatarRingSpec(ringState, tokens),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _RingLegendRow extends StatelessWidget {
  final ArmSphereAvatarRingSpec spec;

  const _RingLegendRow({required this.spec});

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    Widget swatch = Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: tokens.canvas,
        border: Border.all(
          color: spec.innerColor,
          width: spec.state == ArmSphereAvatarRingState.unverifiedAthlete
              ? 1.2
              : 1.8,
        ),
      ),
    );
    if (spec.outerColor != null) {
      swatch = Container(
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tokens.canvas,
          border: Border.all(
            color: spec.outerColor!,
            width: 1.6,
          ),
        ),
        child: swatch,
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: Center(child: swatch),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${spec.shortLabel} — ${spec.legendDescription}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: tokens.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
