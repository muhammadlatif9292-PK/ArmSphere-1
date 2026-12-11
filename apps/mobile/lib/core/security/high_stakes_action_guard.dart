import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../providers/biometric_provider.dart';
import '../theme/app_theme.dart';

/// High-stakes official and administrative operations guarded by device-side
/// biometric confirmation (with genuine account-password fallback).
enum HighStakesActionType {
  refereeMatchSubmission,
  matchResultOverride48h,
  adminAthleteVerification,
  adminRolePermissionChange,
  officialDisputeResolution,
  tournamentPaymentVerification,
}

/// Verification method that satisfied a [HighStakesActionGuard] check.
enum HighStakesVerificationMethod {
  biometric,
  accountPassword,
  unavailableUnauthenticatedFallback,
}

/// Outcome of a high-stakes confirmation prompt.
class HighStakesConfirmationResult {
  final bool confirmed;
  final HighStakesVerificationMethod? method;
  final BiometricAuthStatus? biometricStatus;
  final String? message;

  const HighStakesConfirmationResult({
    required this.confirmed,
    this.method,
    this.biometricStatus,
    this.message,
  });

  const HighStakesConfirmationResult.confirmed(
    HighStakesVerificationMethod this.method, {
    this.biometricStatus,
    this.message,
  }) : confirmed = true;

  const HighStakesConfirmationResult.canceled({
    this.biometricStatus,
    this.message,
  })  : confirmed = false,
        method = null;
}

/// Reusable device-side confirmation service for high-stakes Referee and Admin
/// actions.
///
/// Security boundary (documented explicitly):
/// - A local biometric prompt provides device-side confirmation against
///   accidental taps or unauthorized use of an unlocked tournament-floor phone.
/// - It is NOT cryptographic proof to the backend that a specific physical
///   individual authorized an API call; all backend endpoints must continue to
///   enforce server-side JWT authentication, role permissions, and audit logs.
/// - When biometric verification fails, locks out, detects an OS enrollment
///   change, or is unavailable on the device, an authenticated official must
///   verify their real ArmSphere account password against the backend.
class HighStakesActionGuard {
  final Ref _ref;
  final BiometricService _biometricService;

  const HighStakesActionGuard({
    required Ref ref,
    required BiometricService biometricService,
  })  : _ref = ref,
        _biometricService = biometricService;

  String _actionTitle(HighStakesActionType action) {
    switch (action) {
      case HighStakesActionType.refereeMatchSubmission:
        return 'Confirm Official Match Result';
      case HighStakesActionType.matchResultOverride48h:
        return 'Confirm 48-Hour Match Override';
      case HighStakesActionType.adminAthleteVerification:
        return 'Confirm Athlete Verification Change';
      case HighStakesActionType.adminRolePermissionChange:
        return 'Confirm Role & Permission Change';
      case HighStakesActionType.officialDisputeResolution:
        return 'Confirm Official Dispute Ruling';
      case HighStakesActionType.tournamentPaymentVerification:
        return 'Confirm Tournament Payment Decision';
    }
  }

  String _localizedReason(HighStakesActionType action, String summary) {
    final trimmed = summary.trim();
    final title = _actionTitle(action);
    return trimmed.isEmpty ? title : '$title: $trimmed';
  }

  /// Requests confirmation right when the user confirms a sensitive action.
  ///
  /// Never call this when opening a screen; call it immediately before the
  /// destructive or official mutation executes.
  Future<HighStakesConfirmationResult> confirm({
    required BuildContext context,
    required HighStakesActionType action,
    required String summary,
  }) async {
    final authState = _ref.read(authProvider);
    final userId = resolveAuthenticatedUserId(authState);
    final email = _extractEmail(authState.userProfile);

    final capability = await _biometricService.getCapability();
    if (capability == BiometricCapability.available) {
      // Check AndroidKeyStore enrollment-change integrity when bound for this user.
      if (userId != null) {
        final keyStatus =
            await _biometricService.verifyEnrollmentIntegrity(userId: userId);
        if (keyStatus == KeystoreEnrollmentStatus.invalidated) {
          if (!context.mounted) {
            return const HighStakesConfirmationResult.canceled(
              biometricStatus: BiometricAuthStatus.enrollmentChanged,
            );
          }
          return _promptPasswordFallback(
            context: context,
            action: action,
            summary: summary,
            notice:
                'Device biometrics changed. Confirm with your ArmSphere account password.',
            biometricStatus: BiometricAuthStatus.enrollmentChanged,
            hasAccountEmail: email != null && email.isNotEmpty,
          );
        }
      }

      final authResult = await _biometricService.authenticate(
        localizedReason: _localizedReason(action, summary),
        policy: BiometricAuthPolicy.biometricOnly,
      );

      if (authResult.isSuccess) {
        return const HighStakesConfirmationResult.confirmed(
          HighStakesVerificationMethod.biometric,
          biometricStatus: BiometricAuthStatus.success,
        );
      }

      if (authResult.status == BiometricAuthStatus.canceled) {
        return HighStakesConfirmationResult.canceled(
          biometricStatus: BiometricAuthStatus.canceled,
          message: 'Action canceled before authorization.',
        );
      }

      // Wet/chalk fingers, lockout, or sensor error -> genuine password fallback.
      if (!context.mounted) {
        return HighStakesConfirmationResult.canceled(
          biometricStatus: authResult.status,
          message: authResult.message,
        );
      }
      return _promptPasswordFallback(
        context: context,
        action: action,
        summary: summary,
        notice: authResult.message ??
            'Biometric verification failed. Confirm with your ArmSphere account password.',
        biometricStatus: authResult.status,
        hasAccountEmail: email != null && email.isNotEmpty,
      );
    }

    // Biometrics unsupported or not enrolled on this device.
    final isAuthenticated = authState.status == AuthStatus.authenticated ||
        authState.status == AuthStatus.onboardingRequired;
    if (!isAuthenticated || email == null || email.isEmpty) {
      return const HighStakesConfirmationResult.confirmed(
        HighStakesVerificationMethod.unavailableUnauthenticatedFallback,
      );
    }

    if (!context.mounted) {
      return const HighStakesConfirmationResult.canceled(
        biometricStatus: BiometricAuthStatus.unsupported,
      );
    }
    return _promptPasswordFallback(
      context: context,
      action: action,
      summary: summary,
      notice: capability == BiometricCapability.notEnrolled
          ? 'No biometrics enrolled on this device. Confirm with your account password.'
          : 'Biometrics are unavailable on this device. Confirm with your account password.',
      biometricStatus: capability == BiometricCapability.notEnrolled
          ? BiometricAuthStatus.notEnrolled
          : BiometricAuthStatus.unsupported,
      hasAccountEmail: true,
    );
  }

  Future<HighStakesConfirmationResult> _promptPasswordFallback({
    required BuildContext context,
    required HighStakesActionType action,
    required String summary,
    required String notice,
    required BiometricAuthStatus biometricStatus,
    required bool hasAccountEmail,
  }) async {
    if (!hasAccountEmail) {
      return HighStakesConfirmationResult.canceled(
        biometricStatus: biometricStatus,
        message: 'Biometric confirmation failed and no account email is available for password verification.',
      );
    }

    String password = '';
    bool isSubmitting = false;
    bool obscure = true;
    String? errorText;

    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> submit() async {
            final pwd = password;
              if (pwd.isEmpty) {
                setDialogState(() {
                  errorText = 'Enter your ArmSphere account password.';
                });
                return;
              }
              setDialogState(() {
                isSubmitting = true;
                errorText = null;
              });
              try {
                await _ref
                    .read(authProvider.notifier)
                    .verifyCurrentAccountPassword(pwd);
                if (dialogCtx.mounted) {
                  Navigator.of(dialogCtx).pop(true);
                }
              } catch (e) {
                if (dialogCtx.mounted) {
                  setDialogState(() {
                    isSubmitting = false;
                    errorText = e.toString().replaceFirst('Exception: ', '');
                  });
                }
              }
            }

            return AlertDialog(
              key: const ValueKey('high_stakes_password_dialog'),
              backgroundColor: AppTheme.overlayG6Surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                side: const BorderSide(color: AppTheme.overlayG6Border),
              ),
              title: Row(
                children: [
                  const Icon(
                    Icons.verified_user_outlined,
                    color: AppTheme.crimson,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _actionTitle(action),
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (summary.trim().isNotEmpty) ...[
                    Text(
                      summary.trim(),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    notice,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey('high_stakes_password_input'),
                    obscureText: obscure,
                    onChanged: (value) => password = value,
                    enabled: !isSubmitting,
                    onSubmitted: (_) => submit(),
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Account Password',
                      errorText: errorText,
                      prefixIcon: const Icon(
                        Icons.lock_outline,
                        size: 18,
                        color: AppTheme.textSecondary,
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
                          color: AppTheme.textMuted,
                        ),
                        onPressed: () {
                          setDialogState(() => obscure = !obscure);
                        },
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  key: const ValueKey('high_stakes_password_cancel_btn'),
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.of(dialogCtx).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  key: const ValueKey('high_stakes_password_confirm_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.crimson,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: isSubmitting ? null : submit,
                  child: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Text('Verify & Proceed'),
                ),
              ],
            );
          },
        );
      },
    );

    if (verified == true) {
      return HighStakesConfirmationResult.confirmed(
        HighStakesVerificationMethod.accountPassword,
        biometricStatus: biometricStatus,
      );
    }
    return HighStakesConfirmationResult.canceled(
      biometricStatus: biometricStatus,
      message: 'Action canceled before password verification.',
    );
  }

  String? _extractEmail(Map<String, dynamic>? profile) {
    if (profile == null) return null;
    final raw = profile['email'] ??
        (profile['user'] is Map ? (profile['user'] as Map)['email'] : null);
    final str = raw?.toString().trim();
    return (str == null || str.isEmpty) ? null : str;
  }
}

/// Canonical Riverpod provider for high-stakes Referee/Admin confirmation.
final highStakesActionGuardProvider = Provider<HighStakesActionGuard>((ref) {
  final biometricService = ref.watch(biometricServiceProvider);
  return HighStakesActionGuard(
    ref: ref,
    biometricService: biometricService,
  );
});
