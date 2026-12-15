// lib/features/verification/widgets/verification_status_widgets.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../models/verification_models.dart';
import '../providers/verification_provider.dart';

/// Displays an honest, non-hardcoded verification subtitle for an Athlete
/// Passport / Profile based strictly on backend status fields.
String formatHonestAthleteVerificationLabel({
  required bool isOfficial,
  required VerificationStatusSummary? verificationStatus,
  String? weightClass,
}) {
  if (isOfficial) return 'Certified Organization Official';

  final String weightSuffix =
      (weightClass != null && weightClass.trim().isNotEmpty)
          ? ' • ${weightClass.trim()}'
          : '';

  if (verificationStatus == null) {
    return 'ArmSphere Athlete$weightSuffix';
  }

  if (verificationStatus.officialEventEligible) {
    return 'Verified Athlete (Admin Reviewed)$weightSuffix';
  }

  switch (verificationStatus.identityVerificationStatus) {
    case IdentityVerificationStatus.pendingReview:
      return 'Identity Pending Admin Review$weightSuffix';
    case IdentityVerificationStatus.needsResubmission:
      return 'Identity Resubmission Needed$weightSuffix';
    case IdentityVerificationStatus.rejected:
      return 'Identity Not Approved$weightSuffix';
    case IdentityVerificationStatus.unverified:
      if (verificationStatus.phoneVerificationStatus ==
          PhoneVerificationStatus.verified) {
        return 'WhatsApp Verified • Identity Unverified$weightSuffix';
      }
      return 'Unverified Athlete$weightSuffix';
    case IdentityVerificationStatus.verified:
      return 'Identity Verified • Phone Unverified$weightSuffix';
  }
}

/// Compact Passport Card surfacing Tier 1 (Pakistani WhatsApp Phone) and Tier 2
/// (CNIC + Live Selfie Admin Review) statuses separately, plus a clear CTA to
/// start/continue verification or resume a pending official event application.
class AthletePassportVerificationCard extends ConsumerWidget {
  const AthletePassportVerificationCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = ArmSphereThemeTokens.of(context);
    final statusAsync = ref.watch(verificationStatusProvider);
    final pendingReturnRoute = ref.watch(pendingVerificationReturnRouteProvider);

    return statusAsync.when(
      loading: () => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: tokens.denseCardSurface,
          borderRadius: BorderRadius.circular(18),
          boxShadow: tokens.cardElevationShadows,
          border: Border.all(color: tokens.cardBorder),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: tokens.primaryAccent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Loading athlete verification status...',
                style: TextStyle(color: tokens.textSecondary, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
      error: (_, __) => _buildCard(
        context: context,
        ref: ref,
        tokens: tokens,
        status: VerificationStatusSummary.unverified(),
        pendingReturnRoute: pendingReturnRoute,
      ),
      data: (status) => _buildCard(
        context: context,
        ref: ref,
        tokens: tokens,
        status: status,
        pendingReturnRoute: pendingReturnRoute,
      ),
    );
  }

  Widget _buildCard({
    required BuildContext context,
    required WidgetRef ref,
    required ArmSphereThemeTokens tokens,
    required VerificationStatusSummary status,
    required String? pendingReturnRoute,
  }) {
    final bool eligible = status.officialEventEligible;
    final bool phoneOk =
        status.phoneVerificationStatus == PhoneVerificationStatus.verified;
    final Color accentColor = eligible
        ? tokens.semanticEmerald
        : (status.identityVerificationStatus ==
                    IdentityVerificationStatus.rejected ||
                status.identityVerificationStatus ==
                    IdentityVerificationStatus.needsResubmission
            ? tokens.combatCrimson
            : tokens.primaryAccent);
    final Color buttonForeground = accentColor.computeLuminance() > 0.34
        ? const Color(0xFF140E08)
        : const Color(0xFFFFFFFF);

    final String primaryCtaLabel;
    if (eligible && pendingReturnRoute != null && pendingReturnRoute.isNotEmpty) {
      primaryCtaLabel = 'Resume Event Application';
    } else if (eligible) {
      primaryCtaLabel = 'Manage Verification';
    } else if (!phoneOk) {
      primaryCtaLabel = 'Verify Athlete';
    } else if (status.identityVerificationStatus ==
        IdentityVerificationStatus.pendingReview) {
      primaryCtaLabel = 'View Review Status';
    } else if (status.identityVerificationStatus ==
            IdentityVerificationStatus.rejected ||
        status.identityVerificationStatus ==
            IdentityVerificationStatus.needsResubmission) {
      primaryCtaLabel = 'Resubmit Identity';
    } else {
      primaryCtaLabel = 'Verify Athlete';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.denseCardSurface,
        gradient: tokens.cardGlassGradient,
        borderRadius: BorderRadius.circular(18),
        boxShadow: tokens.cardElevationShadows,
        border: Border.all(color: accentColor.withValues(alpha: 0.42)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  eligible
                      ? Icons.verified_user_rounded
                      : Icons.shield_outlined,
                  size: 18,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ATHLETE VERIFICATION',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: tokens.textPure,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      eligible
                          ? 'Eligible for official events & tournaments'
                          : 'Required only for official events & tournaments',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Privacy & Data Protection',
                icon: Icon(
                  Icons.privacy_tip_outlined,
                  size: 18,
                  color: tokens.textMuted,
                ),
                onPressed: () => showVerificationPrivacySheet(context),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _TierStatusChip(
                  tierLabel: 'TIER 1 • WHATSAPP',
                  statusText: status.phoneVerificationStatus.displayLabel,
                  subText: status.maskedPhoneNumber ?? 'Not linked',
                  accentColor:
                      phoneOk ? tokens.semanticEmerald : tokens.primaryAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _TierStatusChip(
                  tierLabel: 'TIER 2 • CNIC REVIEW',
                  statusText: status.identityVerificationStatus.displayLabel,
                  subText: status.maskedCnic ?? 'Not submitted',
                  accentColor: status.identityVerificationStatus ==
                          IdentityVerificationStatus.verified
                      ? tokens.semanticEmerald
                      : (status.identityVerificationStatus ==
                                  IdentityVerificationStatus.rejected ||
                              status.identityVerificationStatus ==
                                  IdentityVerificationStatus.needsResubmission
                          ? tokens.combatCrimson
                          : tokens.primaryAccent),
                ),
              ),
            ],
          ),
          if (status.rejectionReason != null &&
              status.rejectionReason!.trim().isNotEmpty &&
              (status.identityVerificationStatus ==
                      IdentityVerificationStatus.rejected ||
                  status.identityVerificationStatus ==
                      IdentityVerificationStatus.needsResubmission)) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.combatCrimson.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: tokens.combatCrimson.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                'Admin Note: ${status.rejectionReason}',
                style: TextStyle(
                  fontSize: 11.5,
                  color: tokens.textPure,
                  height: 1.35,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: buttonForeground,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                if (eligible &&
                    pendingReturnRoute != null &&
                    pendingReturnRoute.isNotEmpty) {
                  final target = pendingReturnRoute;
                  ref.read(pendingVerificationReturnRouteProvider.notifier).state =
                      null;
                  context.push(target);
                  return;
                }
                context.push('/verification');
              },
              icon: Icon(
                eligible
                    ? Icons.arrow_forward_rounded
                    : Icons.verified_user_outlined,
                size: 18,
              ),
              label: Text(
                primaryCtaLabel,
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TierStatusChip extends StatelessWidget {
  final String tierLabel;
  final String statusText;
  final String subText;
  final Color accentColor;

  const _TierStatusChip({
    required this.tierLabel,
    required this.statusText,
    required this.subText,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.recessedSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tierLabel,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              color: tokens.textMuted,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            statusText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: accentColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Clear privacy, protection, deletion, and recovery notice for athletes.
Future<void> showVerificationPrivacySheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: const Color(0xF50B101B),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      side: BorderSide(color: Color(0x38FFFFFF)),
    ),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              children: [
                Icon(Icons.privacy_tip_rounded, color: AppTheme.goldPrimary),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Identity Verification Privacy & Data Protection',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPure,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const _PrivacyPoint(
              title: 'Why verification is needed',
              body:
                  'Prevents duplicate competition accounts, confirms age eligibility for official events, and protects fair bracket seeding. Non-event features (Arena, Discover, Community, Teams, Training Log, Friendly Matches) remain open without verification.',
            ),
            const _PrivacyPoint(
              title: 'What is collected',
              body:
                  'Your Pakistani WhatsApp number (for OTP confirmation), CNIC front photo, live front-camera selfie, legal name, CNIC number (stored only as a keyed hash + last 4 digits), and date of birth.',
            ),
            const _PrivacyPoint(
              title: 'Who reviews your submission',
              body:
                  'Only authorized ArmSphere Administrators review submissions via encrypted, private, short-lived signed image links. ArmSphere does NOT claim NADRA government authentication or automated facial recognition.',
            ),
            const _PrivacyPoint(
              title: 'Automatic image deletion',
              body:
                  'Raw CNIC and selfie images are automatically deleted from private storage once an Admin completes your final review decision. Only your verification status, masked CNIC, keyed anti-duplicate hash, DOB, and audit record are retained.',
            ),
            const _PrivacyPoint(
              title: 'Corrections & phone changes',
              body:
                  'If your submission is rejected or flagged for resubmission, you will see the Admin reason and can resubmit fresh photos. If you change your SIM or phone number, you can release your old number and verify a new one without losing your account.',
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.goldPrimary,
                  foregroundColor: Colors.black,
                ),
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text(
                  'Understood',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PrivacyPoint extends StatelessWidget {
  final String title;
  final String body;
  const _PrivacyPoint({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppTheme.goldPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            style: const TextStyle(
              fontSize: 12,
              color: AppTheme.textSecondary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Intercepts an unverified athlete tapping Apply/Register on an official
/// event or tournament, explains why verification is needed, saves `returnTo`,
/// and navigates into the guided verification flow.
Future<void> showOfficialEventVerificationGateDialog({
  required BuildContext context,
  required WidgetRef ref,
  required VerificationStatusSummary status,
  required String returnRoute,
  String? customMessage,
}) async {
  final bool phoneVerified =
      status.phoneVerificationStatus == PhoneVerificationStatus.verified;
  final bool isPending = status.identityVerificationStatus ==
      IdentityVerificationStatus.pendingReview;

  final String title = isPending
      ? 'Identity Under Admin Review'
      : 'Athlete Verification Required';
  final String message = customMessage ??
      (isPending
          ? 'Your CNIC and live selfie are waiting for an authorized ArmSphere Admin review. As soon as your verification is approved, you can return directly to complete your registration.'
          : !phoneVerified
              ? 'Official events and tournaments require a verified Pakistani WhatsApp number (Tier 1) and Admin-reviewed CNIC identity (Tier 2). You can continue exploring ArmSphere freely, or verify now to apply.'
              : 'Your WhatsApp number is verified. Complete Tier 2 (CNIC front photo + live selfie for Admin review) to apply to official events.');

  final String ctaLabel = isPending
      ? 'Check Verification Status'
      : (!phoneVerified ? 'Verify WhatsApp & Identity' : 'Verify Identity Now');

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: const Color(0xFF101622),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppTheme.goldPrimary.withValues(alpha: 0.45)),
      ),
      title: Row(
        children: [
          Icon(
            isPending
                ? Icons.hourglass_top_rounded
                : Icons.verified_user_outlined,
            color: AppTheme.goldPrimary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPure,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: const TextStyle(
              fontSize: 13,
              color: AppTheme.textSecondary,
              height: 1.45,
            ),
          ),
          if (status.rejectionReason != null &&
              status.rejectionReason!.trim().isNotEmpty &&
              (status.identityVerificationStatus ==
                      IdentityVerificationStatus.rejected ||
                  status.identityVerificationStatus ==
                      IdentityVerificationStatus.needsResubmission)) ...[
            const SizedBox(height: 10),
            Text(
              'Previous Admin note: ${status.rejectionReason}',
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.crimson,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogCtx).pop(),
          child: const Text(
            'Not Now',
            style: TextStyle(color: AppTheme.textMuted),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.goldPrimary,
            foregroundColor: Colors.black,
          ),
          onPressed: () {
            Navigator.of(dialogCtx).pop();
            ref.read(pendingVerificationReturnRouteProvider.notifier).state =
                returnRoute;
            final encoded = Uri.encodeQueryComponent(returnRoute);
            context.push('/verification?returnTo=$encoded');
          },
          child: Text(
            ctaLabel,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}

/// Canonical single verification gate guard for ALL official tournament
/// registration and division-update entry points (Organization Dossier,
/// Event Detail, Event Registration, Floating Bars, and Status Cards).
///
/// Fails closed if verification status cannot be fetched so unverified users
/// can never bypass Tier 1 (WhatsApp) + Tier 2 (CNIC Admin Review).
Future<bool> ensureOfficialEventVerified({
  required BuildContext context,
  required WidgetRef ref,
  required String returnRoute,
  String? customMessage,
}) async {
  VerificationStatusSummary verificationStatus;
  try {
    verificationStatus = await ref.read(verificationStatusProvider.future);
  } catch (_) {
    verificationStatus = VerificationStatusSummary.unverified();
  }
  if (!context.mounted) return false;
  if (!verificationStatus.officialEventEligible) {
    await showOfficialEventVerificationGateDialog(
      context: context,
      ref: ref,
      status: verificationStatus,
      returnRoute: returnRoute,
      customMessage: customMessage,
    );
    return false;
  }
  return true;
}

/// Visual representation of an athlete's truthful verification tier across
/// Arena Hero Card, Passport Header, and Athlete Dossier.
class AthleteVerificationBadgeInfo {
  final String label;
  final String semanticLabel;
  final Color color;
  final IconData icon;
  final bool isTier2Sanctioned;
  final bool requiresAction;

  const AthleteVerificationBadgeInfo({
    required this.label,
    required this.semanticLabel,
    required this.color,
    required this.icon,
    required this.isTier2Sanctioned,
    required this.requiresAction,
  });
}

/// Resolves truthful verification badge state from either a fetched
/// [VerificationStatusSummary] (preferred for self) or a backend athlete
/// profile map (`officialEventEligible`, `phoneVerificationStatus`,
/// `identityVerificationStatus`, `verifiedAthleteBadge`, `verificationStatus`).
///
/// Rule (WO-02): NEVER return green Tier 2 Verified unless Tier 2 Sanctioned
/// eligibility is explicitly confirmed.
AthleteVerificationBadgeInfo resolveAthleteVerificationBadge({
  VerificationStatusSummary? status,
  Map<String, dynamic>? profileMap,
  bool isSelf = true,
  bool isOfficial = false,
}) {
  if (isOfficial) {
    return const AthleteVerificationBadgeInfo(
      label: 'CERTIFIED OFFICIAL',
      semanticLabel: 'Certified Federation Official',
      color: AppTheme.goldPrimary,
      icon: Icons.verified_user_rounded,
      isTier2Sanctioned: true,
      requiresAction: false,
    );
  }

  PhoneVerificationStatus phoneStatus;
  IdentityVerificationStatus identityStatus;
  bool eligible;

  if (status != null) {
    phoneStatus = status.phoneVerificationStatus;
    identityStatus = status.identityVerificationStatus;
    eligible = status.officialEventEligible;
  } else if (profileMap != null) {
    phoneStatus = PhoneVerificationStatus.fromApi(
      profileMap['phoneVerificationStatus'],
    );
    identityStatus = IdentityVerificationStatus.fromApi(
      profileMap['identityVerificationStatus'] ??
          profileMap['verificationStatus'],
    );
    eligible = profileMap['officialEventEligible'] == true ||
        (phoneStatus == PhoneVerificationStatus.verified &&
            identityStatus == IdentityVerificationStatus.verified);
  } else {
    phoneStatus = PhoneVerificationStatus.unverified;
    identityStatus = IdentityVerificationStatus.unverified;
    eligible = false;
  }

  if (eligible) {
    return const AthleteVerificationBadgeInfo(
      label: 'TIER 2 SANCTIONED',
      semanticLabel: 'Tier 2 Sanctioned Verified Athlete',
      color: AppTheme.emerald,
      icon: Icons.verified_user_rounded,
      isTier2Sanctioned: true,
      requiresAction: false,
    );
  }

  switch (identityStatus) {
    case IdentityVerificationStatus.pendingReview:
      return const AthleteVerificationBadgeInfo(
        label: 'PENDING REVIEW',
        semanticLabel: 'Identity verification pending admin review',
        color: AppTheme.warning,
        icon: Icons.hourglass_top_rounded,
        isTier2Sanctioned: false,
        requiresAction: false,
      );
    case IdentityVerificationStatus.needsResubmission:
      return AthleteVerificationBadgeInfo(
        label: isSelf ? 'RESUBMIT ID' : 'UNVERIFIED',
        semanticLabel: isSelf
            ? 'Identity resubmission required'
            : 'Unverified athlete',
        color: isSelf ? AppTheme.crimson : AppTheme.textMuted,
        icon: isSelf ? Icons.refresh_rounded : Icons.shield_outlined,
        isTier2Sanctioned: false,
        requiresAction: isSelf,
      );
    case IdentityVerificationStatus.rejected:
      return AthleteVerificationBadgeInfo(
        label: isSelf ? 'ID NOT APPROVED' : 'UNVERIFIED',
        semanticLabel: isSelf
            ? 'Identity verification not approved'
            : 'Unverified athlete',
        color: isSelf ? AppTheme.crimson : AppTheme.textMuted,
        icon: isSelf ? Icons.gpp_bad_outlined : Icons.shield_outlined,
        isTier2Sanctioned: false,
        requiresAction: isSelf,
      );
    case IdentityVerificationStatus.verified:
      // Edge case: identity approved but phone released/unverified.
      return AthleteVerificationBadgeInfo(
        label: isSelf ? 'VERIFY WHATSAPP' : 'TIER 2 PENDING',
        semanticLabel: isSelf
            ? 'Verify Pakistani WhatsApp number to complete Tier 2 eligibility'
            : 'Phone verification pending',
        color: AppTheme.warning,
        icon: Icons.phone_android_rounded,
        isTier2Sanctioned: false,
        requiresAction: isSelf,
      );
    case IdentityVerificationStatus.unverified:
      if (phoneStatus == PhoneVerificationStatus.verified) {
        return AthleteVerificationBadgeInfo(
          label: isSelf ? 'TIER 1 • VERIFY ID' : 'TIER 1 WHATSAPP',
          semanticLabel: isSelf
              ? 'Tier 1 WhatsApp verified. Tap to complete Tier 2 CNIC verification'
              : 'Tier 1 WhatsApp verified athlete',
          color: AppTheme.warning,
          icon: Icons.verified_outlined,
          isTier2Sanctioned: false,
          requiresAction: isSelf,
        );
      }
      return AthleteVerificationBadgeInfo(
        label: isSelf ? 'VERIFY IDENTITY' : 'UNVERIFIED',
        semanticLabel: isSelf
            ? 'Identity unverified. Tap to start verification'
            : 'Unverified athlete',
        color: isSelf ? AppTheme.warning : AppTheme.textMuted,
        icon: Icons.shield_outlined,
        isTier2Sanctioned: false,
        requiresAction: isSelf,
      );
  }
}

/// Truthful, reusable beveled verification pill used on Arena Hero Card,
/// Passport, and Athlete Dossier.
class AthleteVerificationBadge extends StatelessWidget {
  final AthleteVerificationBadgeInfo info;
  final VoidCallback? onTap;
  final bool compact;

  const AthleteVerificationBadge({
    super.key,
    required this.info,
    this.onTap,
    this.compact = false,
  });

  factory AthleteVerificationBadge.fromStatus({
    Key? key,
    VerificationStatusSummary? status,
    Map<String, dynamic>? profileMap,
    bool isSelf = true,
    bool isOfficial = false,
    VoidCallback? onTap,
    bool compact = false,
  }) {
    return AthleteVerificationBadge(
      key: key,
      info: resolveAthleteVerificationBadge(
        status: status,
        profileMap: profileMap,
        isSelf: isSelf,
        isOfficial: isOfficial,
      ),
      onTap: onTap,
      compact: compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 5,
      ),
      decoration: ShapeDecoration(
        color: info.color.withValues(alpha: 0.10),
        shape: BeveledRectangleBorder(
          side: BorderSide(
            color: info.color.withValues(alpha: 0.55),
            width: 1.0,
          ),
          borderRadius: BorderRadius.circular(4.0),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(info.icon, size: compact ? 11 : 12, color: info.color),
            const SizedBox(width: 4),
            Text(
              info.label,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: compact ? 8.5 : 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: info.color,
              ),
            ),
            if (onTap != null && info.requiresAction) ...[
              const SizedBox(width: 3),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: compact ? 8 : 9,
                color: info.color,
              ),
            ],
          ],
        ),
      ),
    );

    return Semantics(
      label: info.semanticLabel,
      button: onTap != null,
      child: onTap != null
          ? InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(6),
              child: badge,
            )
          : badge,
    );
  }
}

