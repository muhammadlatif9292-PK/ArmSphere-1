import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/verification_models.dart';
import '../providers/verification_provider.dart';

/// Tracks users who already received the gentle face-verification reminder
/// during the current app process lifetime ("once in the round of using ArmSphere").
final Set<String> _promptedUserIdsThisSession = <String>{};

@visibleForTesting
void resetVerificationSessionPromptMemory() {
  _promptedUserIdsThisSession.clear();
}

/// Shows a gentle, dismissible bottom sheet once per app session for
/// authenticated athletes who skipped face-video verification and are not yet
/// verified or pending review.
Future<void> maybeShowVerificationSessionPrompt(
  BuildContext context,
  WidgetRef ref,
) async {
  final auth = ref.read(authProvider);
  if (auth.status != AuthStatus.authenticated) return;
  final userId =
      (auth.userProfile?['id'] ?? auth.userProfile?['userId'] ?? '')
          .toString()
          .trim();
  if (userId.isEmpty || _promptedUserIdsThisSession.contains(userId)) return;

  final role = (auth.activeRole ?? auth.userProfile?['role'] ?? 'ATHLETE')
      .toString()
      .toUpperCase();
  if (AdminPermissions.isAdminWorkspaceRole(role)) return;

  VerificationStatusSummary status;
  try {
    status = await ref.read(verificationStatusProvider.future);
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  if (status.officialEventEligible ||
      status.identityVerificationStatus == IdentityVerificationStatus.verified ||
      status.identityVerificationStatus ==
          IdentityVerificationStatus.pendingReview) {
    _promptedUserIdsThisSession.add(userId);
    return;
  }

  _promptedUserIdsThisSession.add(userId);
  final bool faceOnly = status.isFaceVideoOnlyMode;

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      final tokens = ArmSphereThemeTokens.of(sheetCtx);
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: tokens.modalSurface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: tokens.primaryAccent.withValues(alpha: 0.42),
            width: 1.1,
          ),
          boxShadow: tokens.cardElevationShadows,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tokens.primaryAccent.withValues(alpha: 0.14),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Icon(
                    faceOnly ? Icons.videocam_rounded : Icons.verified_user_rounded,
                    color: tokens.primaryAccent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Verify Your Athlete Profile',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: tokens.textPure,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        faceOnly
                            ? 'Quick 10-second live face video'
                            : 'Required for official tournaments',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              faceOnly
                  ? 'Record a short face video so Admin can verify your account. Verified athletes unlock official tournaments and can apply to become a Referee. No CNIC or WhatsApp OTP needed right now.'
                  : 'Complete athlete verification so Admin can approve your account for official tournaments and Referee certification.',
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            BiomechanicalPrimaryButton(
              label: faceOnly ? 'RECORD FACE VIDEO' : 'VERIFY NOW',
              icon: faceOnly
                  ? Icons.videocam_outlined
                  : Icons.verified_user_outlined,
              onPressed: () {
                Navigator.pop(sheetCtx);
                if (context.mounted) {
                  context.push('/verification');
                }
              },
            ),
            const SizedBox(height: 6),
            TextButton(
              key: const Key('verification_prompt_later_button'),
              onPressed: () => Navigator.pop(sheetCtx),
              child: Text(
                'Maybe Later',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w700,
                  color: tokens.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
