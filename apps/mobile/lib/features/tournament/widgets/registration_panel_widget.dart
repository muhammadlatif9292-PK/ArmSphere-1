import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:mobile/core/theme/app_theme.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../auth/providers/auth_provider.dart';
import '../services/tournament_offline_store.dart';
import '../../verification/models/verification_models.dart';
import '../../verification/providers/verification_provider.dart';

/// Registration & verification status panel bound strictly to real backend
/// verification state (`verificationStatusProvider`) and real event
/// registration records (`tournament['myRegistration']`).
///
/// Never displays fabricated verification codes, fake medical sign-offs,
/// simulator toggles, or hardcoded biometric/CNIC pass banners.
class RegistrationPanelWidget extends ConsumerWidget {
  final Map<String, dynamic> tournament;

  const RegistrationPanelWidget({
    super.key,
    required this.tournament,
  });

  String _formatTournamentFee() {
    final dynamic rawPkr = tournament['entryFeePkr'];
    int feePkr = 0;
    if (rawPkr is num) {
      feePkr = rawPkr.toInt();
    } else if (rawPkr is String && int.tryParse(rawPkr.trim()) != null) {
      feePkr = int.parse(rawPkr.trim());
    } else {
      final dynamic rawCents = tournament['registrationFeeCents'];
      final int cents = rawCents is num
          ? rawCents.toInt()
          : (int.tryParse('${rawCents ?? ''}') ?? 0);
      feePkr = cents ~/ 100;
    }
    if (feePkr <= 0) return 'Free';
    final formatted = feePkr.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]},',
        );
    return 'PKR $formatted';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final verification = ref.watch(verificationStatusProvider).valueOrNull ??
        VerificationStatusSummary.unverified();
    final auth = ref.watch(authProvider);
    final hive = ref.watch(hiveStorageProvider);
    final athleteProf = ref.watch(athleteProfileProvider).valueOrNull;
    final myRegs = ref.watch(myRegistrationsProvider).valueOrNull;
    final Map<String, dynamic>? reg =
        TournamentOfflineStore.findAthleteRegistrationForTournament(
      tournament: tournament,
      tournamentIdOverride: tournament['id']?.toString(),
      userProfile: auth.userProfile,
      athleteProfile: athleteProf,
      myRegistrations: myRegs,
      hive: hive,
    );
    final bool isRegistered = reg != null &&
        !const <String>{'REJECTED', 'CANCELLED', 'WITHDRAWN'}
            .contains((reg['status'] ?? '').toString().toUpperCase());
    final String tournamentId = tournament['id']?.toString() ?? '';
    final bool phoneVerified = verification.phoneVerificationStatus ==
        PhoneVerificationStatus.verified;
    final bool identityVerified = verification.identityVerificationStatus ==
        IdentityVerificationStatus.verified;
    final bool eligible = verification.officialEventEligible;

    final Color accentColor = isRegistered
        ? AppTheme.emerald
        : (eligible ? AppTheme.goldPrimary : AppTheme.crimson);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppTheme.obsidianGlassCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.45),
          width: 1.2,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18.0),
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
                    border: Border.all(color: accentColor.withValues(alpha: 0.5)),
                  ),
                  child: Icon(
                    isRegistered
                        ? Icons.verified_rounded
                        : (eligible
                            ? Icons.app_registration_rounded
                            : Icons.shield_outlined),
                    color: accentColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'OFFICIAL REGISTRATION STATUS',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 0.7,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isRegistered
                            ? 'Registered (${(reg['status'] ?? 'PENDING').toString().toUpperCase()})'
                            : (eligible
                                ? 'Verified & eligible to apply • ${_formatTournamentFee()}'
                                : (verification.isFaceVideoOnlyMode
                                    ? 'Complete quick 10s face video verification to apply'
                                    : 'Complete Tier 1 & Tier 2 verification to apply')),
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Divider(color: Colors.white10, height: 1),
            const SizedBox(height: 14),

            // Real Verification & Registration Requirements
            if (verification.isFaceVideoOnlyMode)
              _RequirementTile(
                title: 'Athlete Face Video Verification (Admin Review)',
                subtitle: identityVerified
                    ? 'Approved by ArmSphere Admin — eligible for official events & Referee certification'
                    : (verification.identityVerificationStatus ==
                            IdentityVerificationStatus.pendingReview
                        ? 'Submitted — awaiting authorized Admin review'
                        : (verification.rejectionReason ??
                            'Quick 10-second front-camera video required (no CNIC or OTP needed)')),
                statusLabel: verification.identityVerificationStatus.apiValue
                    .replaceAll('_', ' '),
                isComplete: identityVerified,
              )
            else ...[
              _RequirementTile(
                title: 'Tier 1: Pakistani WhatsApp Phone',
                subtitle: phoneVerified
                    ? 'Verified (${verification.maskedPhoneNumber ?? 'Linked'})'
                    : 'Required before applying to official events',
                statusLabel: verification.phoneVerificationStatus.apiValue,
                isComplete: phoneVerified,
              ),
              const SizedBox(height: 8),
              _RequirementTile(
                title: 'Tier 2: CNIC & Live Selfie (Admin Review)',
                subtitle: identityVerified
                    ? 'Approved by ArmSphere Admin (${verification.maskedCnic ?? 'On file'})'
                    : (verification.identityVerificationStatus ==
                            IdentityVerificationStatus.pendingReview
                        ? 'Submitted — awaiting authorized Admin review'
                        : (verification.rejectionReason ??
                            'CNIC front photo + live selfie required')),
                statusLabel: verification.identityVerificationStatus.apiValue
                    .replaceAll('_', ' '),
                isComplete: identityVerified,
              ),
            ],
            if (isRegistered) ...[
              const SizedBox(height: 8),
              _RequirementTile(
                title: 'Event Registration Record',
                subtitle:
                    '${reg['weightClass'] ?? 'Division'} • ${reg['arm'] ?? 'Arm'} • Fee: ${_formatTournamentFee()}',
                statusLabel: (reg['status'] ?? 'PENDING').toString().toUpperCase(),
                isComplete: true,
              ),
            ],

            const SizedBox(height: 14),
            TactilePressWrapper(
              onTap: () {
                HapticFeedback.selectionClick();
                if (!eligible) {
                  final returnRoute = tournamentId.isNotEmpty
                      ? '/tournament/$tournamentId/register'
                      : '';
                  if (returnRoute.isNotEmpty) {
                    ref
                        .read(pendingVerificationReturnRouteProvider.notifier)
                        .state = returnRoute;
                    context.push(
                      '/verification?returnTo=${Uri.encodeQueryComponent(returnRoute)}',
                    );
                  } else {
                    context.push('/verification');
                  }
                  return;
                }
                if (tournamentId.isNotEmpty) {
                  context.push('/tournament/$tournamentId/register', extra: tournament);
                }
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: accentColor,
                ),
                child: Center(
                  child: Text(
                    !eligible
                        ? 'COMPLETE ATHLETE VERIFICATION'
                        : (isRegistered
                            ? 'MANAGE EVENT REGISTRATION'
                            : 'APPLY TO COMPETE'),
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.black,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RequirementTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String statusLabel;
  final bool isComplete;

  const _RequirementTile({
    required this.title,
    required this.subtitle,
    required this.statusLabel,
    required this.isComplete,
  });

  @override
  Widget build(BuildContext context) {
    final Color accent = isComplete ? AppTheme.emerald : AppTheme.goldPrimary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.obsidianGlassWell,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            isComplete
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 18,
            color: accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            statusLabel,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 9,
              fontWeight: FontWeight.w900,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}
