import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/theme/app_theme.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../verification/models/verification_models.dart';
import '../../verification/providers/verification_provider.dart';
import 'eval_status.dart';

/// Displays real official-event eligibility checks backed by
/// `verificationStatusProvider` and the tournament's actual registration record.
/// Never defaults missing verification statuses to VERIFIED.
class LiveEligibilityEngineCard extends ConsumerStatefulWidget {
  final Map<String, dynamic> tournament;

  const LiveEligibilityEngineCard({
    super.key,
    required this.tournament,
  });

  @override
  ConsumerState<LiveEligibilityEngineCard> createState() =>
      _LiveEligibilityEngineCardState();
}

class _LiveEligibilityEngineCardState
    extends ConsumerState<LiveEligibilityEngineCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _glowPulse;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);

    _glowPulse = Tween<double>(begin: 0.35, end: 0.95).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final verification = ref.watch(verificationStatusProvider).valueOrNull ??
        VerificationStatusSummary.unverified();
    final reg =
        (widget.tournament['userRegistration'] ?? widget.tournament['myRegistration'])
            as Map<String, dynamic>?;
    final catName = reg?['categoryName']?.toString() ??
        reg?['weightClass']?.toString() ??
        widget.tournament['category']?.toString() ??
        'Event Division';
    final weight = reg?['weighedWeight'] ?? reg?['weight'];

    final bool phoneOk = verification.phoneVerificationStatus ==
        PhoneVerificationStatus.verified;
    final bool identityOk = verification.identityVerificationStatus ==
        IdentityVerificationStatus.verified;
    final bool isPending = verification.identityVerificationStatus ==
        IdentityVerificationStatus.pendingReview;
    final bool isEligible = verification.officialEventEligible;

    final Color accentColor = isEligible
        ? AppTheme.emerald
        : (isPending ? AppTheme.goldPrimary : AppTheme.crimson);
    final String badgeLabel = isEligible
        ? 'ELIGIBLE'
        : (isPending ? 'UNDER REVIEW' : 'VERIFICATION REQUIRED');

    final EvalStatus phoneEval =
        phoneOk ? EvalStatus.greenCheck : EvalStatus.redError;
    final EvalStatus identityEval = identityOk
        ? EvalStatus.greenCheck
        : (isPending ? EvalStatus.amberWarning : EvalStatus.redError);

    final String tournamentId = widget.tournament['id']?.toString() ?? '';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppTheme.obsidianGlassCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.55),
          width: 1.4,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isEligible
                            ? Icons.verified_user_rounded
                            : Icons.shield_outlined,
                        color: accentColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'OFFICIAL EVENT ELIGIBILITY',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: 0.7,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Verified Phone, Identity & Event Rules',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                AnimatedBuilder(
                  animation: _glowPulse,
                  builder: (context, _) => Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: accentColor.withValues(alpha: _glowPulse.value),
                      ),
                    ),
                    child: Text(
                      badgeLabel,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        color: accentColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Divider(color: Colors.white12, height: 1),
            const SizedBox(height: 14),

            _buildRequirementRow(
              title: 'Tier 1: Pakistani WhatsApp',
              detail: phoneOk
                  ? 'Verified (${verification.maskedPhoneNumber ?? 'Linked'})'
                  : 'Unverified — confirm WhatsApp OTP',
              status: phoneEval,
            ),
            const SizedBox(height: 10),
            _buildRequirementRow(
              title: 'Tier 2: CNIC & Live Selfie Review',
              detail: identityOk
                  ? 'Approved by ArmSphere Admin (${verification.maskedCnic ?? 'On file'})'
                  : (isPending
                      ? 'Pending authorized Admin review'
                      : (verification.rejectionReason ??
                          'CNIC front + live selfie submission required')),
              status: identityEval,
            ),
            const SizedBox(height: 10),
            _buildRequirementRow(
              title: 'Weight Class & Weigh-In',
              detail: weight != null
                  ? 'Official Weight $weight kg • $catName'
                  : 'Weigh-in checked at venue • $catName',
              status: weight != null
                  ? EvalStatus.greenCheck
                  : EvalStatus.amberWarning,
            ),
            const SizedBox(height: 10),
            _buildRequirementRow(
              title: 'Age & Division Rules',
              detail: verification.submittedDateOfBirth != null
                  ? 'Evaluated server-side against competition date & event rules'
                  : 'Verified CNIC Date of Birth required for age rules',
              status: verification.submittedDateOfBirth != null && identityOk
                  ? EvalStatus.greenCheck
                  : EvalStatus.amberWarning,
            ),

            if (!isEligible) ...[
              const SizedBox(height: 14),
              TactilePressWrapper(
                onTap: () {
                  HapticFeedback.mediumImpact();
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
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: BoxDecoration(
                    color: accentColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: Text(
                      isPending
                          ? 'CHECK VERIFICATION STATUS'
                          : 'VERIFY ATHLETE TO APPLY',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                        color: Colors.black,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRequirementRow({
    required String title,
    required String detail,
    required EvalStatus status,
  }) {
    IconData icon;
    Color iconColor;

    switch (status) {
      case EvalStatus.greenCheck:
        icon = Icons.check_circle_rounded;
        iconColor = AppTheme.emerald;
        break;
      case EvalStatus.amberWarning:
        icon = Icons.warning_amber_rounded;
        iconColor = AppTheme.goldPrimary;
        break;
      case EvalStatus.redError:
        icon = Icons.cancel_rounded;
        iconColor = AppTheme.crimson;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.obsidianGlassWell,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.obsidianGlassBorder),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.toUpperCase(),
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textMuted,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
