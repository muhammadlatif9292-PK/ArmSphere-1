import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/biometric_provider.dart';
import '../../../core/security/biometric_lock_controller.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';

/// Configures account-scoped Biometric App Lock with clear device disclosures
/// and zero dead-end compatibility.
///
/// Enabling flow:
/// 1. Explains what App Lock protects (cold starts, background returns > 30s)
///    and explicitly informs the user that ANY biometric enrolled on this device
///    can unlock the app (ArmSphere does not enroll individual fingerprints).
/// 2. Requires one successful system biometric confirmation before saving.
/// 3. Persists the preference strictly under the authenticated `userId`.
/// 4. Keeps App Lock disabled with a clear explanation if hardware is missing
///    or no biometrics are enrolled.
/// 5. Exposes an explicit "Lock App Now" control when enabled so locking the
///    session stays clearly separated from Sign Out and Switch Account.
class BiometricSettingsTile extends ConsumerWidget {
  final int rowIndex;

  const BiometricSettingsTile({
    super.key,
    this.rowIndex = 1,
  });

  void _showNotEnrolledDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.overlayG6Surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          side: const BorderSide(color: AppTheme.overlayG6Border),
        ),
        title: const Row(
          children: [
            Icon(Icons.fingerprint, color: AppTheme.crimson),
            SizedBox(width: 8),
            Expanded(child: Text('No Biometrics Enrolled')),
          ],
        ),
        content: const Text(
          'Your device supports biometric security, but no fingerprint or face '
          'is enrolled in system settings.\n\nEnroll a biometric in your device '
          'Settings first, then return here to enable App Lock. You can always '
          'sign in with your ArmSphere account password.',
          style: TextStyle(
            fontSize: 13,
            color: AppTheme.textSecondary,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Understood'),
          ),
        ],
      ),
    );
  }

  void _showUnsupportedDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.overlayG6Surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          side: const BorderSide(color: AppTheme.overlayG6Border),
        ),
        title: const Row(
          children: [
            Icon(Icons.fingerprint, color: AppTheme.textMuted),
            SizedBox(width: 8),
            Expanded(child: Text('Biometrics Unavailable')),
          ],
        ),
        content: const Text(
          'Biometric hardware is not available on this device or platform. '
          'App Lock remains off, and your account continues to be protected by '
          'your password and server-side session security.',
          style: TextStyle(
            fontSize: 13,
            color: AppTheme.textSecondary,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<bool> _showEnableDisclosureDialog(
    BuildContext context, {
    required String biometricLabel,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.overlayG6Surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          side: const BorderSide(color: AppTheme.overlayG6Border),
        ),
        title: const Row(
          children: [
            Icon(Icons.shield_outlined, color: AppTheme.crimson, size: 22),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Enable Biometric App Lock',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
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
              'App Lock protects this account when ArmSphere opens or returns '
              'from the background after 30 seconds, using your device\'s $biometricLabel.',
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.textPrimary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.crimson.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppTheme.crimson.withValues(alpha: 0.35),
                ),
              ),
              child: const Text(
                'Important: Your device operating system manages biometric enrollment. '
                'Any fingerprint or face enrolled on this device can unlock ArmSphere. '
                'You can always recover access using your ArmSphere account password.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('biometric_enable_confirm_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.crimson,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Verify & Enable'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _handleToggle(
    BuildContext context,
    WidgetRef ref,
    bool newVal,
  ) async {
    if (newVal) {
      final service = ref.read(biometricServiceProvider);
      final enrolled = await service.getEnrolledBiometrics();
      if (!context.mounted) return;
      final label = service.describeEnrolledBiometrics(enrolled);
      final proceed = await _showEnableDisclosureDialog(
        context,
        biometricLabel: label,
      );
      if (!proceed || !context.mounted) return;
    }

    final result = await ref
        .read(biometricEnabledProvider.notifier)
        .toggleWithResult(newVal);

    if (!context.mounted) return;

    if (!result.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            result.message ??
                'Biometric verification did not complete. App Lock remained unchanged.',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: Text(
          newVal
              ? 'Biometric App Lock enabled for this account.'
              : 'Biometric App Lock disabled for this account.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capabilityAsync = ref.watch(biometricCapabilityProvider);
    final enabledAsync = ref.watch(biometricEnabledProvider);
    final enrolledAsync = ref.watch(enrolledBiometricsProvider);

    final Widget tileContent = capabilityAsync.when(
      loading: () => const ListTile(
        leading: Icon(Icons.fingerprint),
        title: Text('Biometric App Lock'),
        trailing: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      error: (_, __) => const ListTile(
        leading: Icon(Icons.fingerprint, color: AppTheme.textMuted),
        title: Text('Biometric App Lock'),
        subtitle: Text(
          'Unavailable on this device',
          style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
        ),
      ),
      data: (capability) {
        final isNotEnrolled = capability == BiometricCapability.notEnrolled;
        final isUnsupported = capability == BiometricCapability.unsupported;

        final hasStorageError = enabledAsync.hasError;
        final isEnabled = enabledAsync.valueOrNull ?? false;
        final isBusy = enabledAsync.isLoading;

        final service = ref.read(biometricServiceProvider);
        final bioLabel = service.describeEnrolledBiometrics(
          enrolledAsync.valueOrNull ?? const [],
        );

        final String subtitleText;
        if (hasStorageError) {
          subtitleText =
              'Could not read secure storage. Tap to retry; credentials were preserved.';
        } else if (isUnsupported) {
          subtitleText = 'Not supported on this device';
        } else if (isNotEnrolled) {
          subtitleText = 'No biometrics enrolled — tap for setup guidance';
        } else if (isEnabled) {
          subtitleText = 'Active • $bioLabel • 30s background grace period';
        } else {
          subtitleText = 'Off • Uses enrolled device $bioLabel';
        }

        final Color iconColor = isUnsupported
            ? AppTheme.textMuted
            : (isEnabled ? AppTheme.crimson : AppTheme.textSecondary);

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.fingerprint, color: iconColor),
              title: const Text(
                'Biometric App Lock',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                subtitleText,
                style: TextStyle(
                  fontSize: 11.5,
                  color: hasStorageError
                      ? AppTheme.crimson
                      : AppTheme.textMuted,
                ),
              ),
              onTap: hasStorageError
                  ? () => ref.read(biometricEnabledProvider.notifier).refresh()
                  : isNotEnrolled
                      ? () => _showNotEnrolledDialog(context)
                      : isUnsupported
                          ? () => _showUnsupportedDialog(context)
                          : null,
              trailing: isUnsupported || isNotEnrolled
                  ? Tooltip(
                      message: isNotEnrolled
                          ? 'Enroll biometrics in device settings'
                          : 'Biometric hardware unsupported',
                      child: Switch(
                        value: false,
                        onChanged: null,
                        trackColor: WidgetStateProperty.all(Colors.transparent),
                        trackOutlineColor: WidgetStateProperty.all(
                          const Color(0x59FFFFFF),
                        ),
                      ),
                    )
                  : Switch(
                      key: const ValueKey('biometric_app_lock_switch'),
                      value: isEnabled,
                      activeColor: AppTheme.crimson,
                      trackColor: WidgetStateProperty.all(Colors.transparent),
                      trackOutlineColor:
                          WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return AppTheme.crimson.withValues(alpha: 0.65);
                        }
                        return const Color(0x59FFFFFF);
                      }),
                      onChanged: isBusy
                          ? null
                          : (newVal) => _handleToggle(context, ref, newVal),
                    ),
            ),
            if (isEnabled && !isUnsupported && !isNotEnrolled) ...[
              const Divider(
                height: 1,
                thickness: 1,
                color: Color(0x18FFFFFF),
              ),
              ListTile(
                key: const ValueKey('settings_lock_app_now_tile'),
                dense: true,
                leading: const Icon(
                  Icons.lock_clock_outlined,
                  size: 20,
                  color: AppTheme.crimson,
                ),
                title: const Text(
                  'Lock App Now',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
                subtitle: const Text(
                  'Keep session signed in, require biometric unlock immediately',
                  style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppTheme.textMuted,
                ),
                onTap: () async {
                  HapticFeedback.mediumImpact();
                  await ref
                      .read(biometricLockControllerProvider.notifier)
                      .lockNow(autoPrompt: false);
                },
              ),
            ],
          ],
        );
      },
    );

    return CrystalSlashWrapper.sequentialRow(
      rowIndex: rowIndex,
      borderRadius: BorderRadius.zero,
      // The ElevatedActionCard ancestor paints its background via a
      // DecoratedBox; ListTile needs its own Material ancestor here or the
      // framework assertion fires and ink splashes are swallowed.
      child: Material(
        type: MaterialType.transparency,
        child: tileContent,
      ),
    );
  }
}
