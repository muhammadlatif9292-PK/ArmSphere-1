import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/biometric_provider.dart';
import '../security/biometric_lock_controller.dart';
import '../theme/app_theme.dart';

/// Application-wide lifecycle gate that wraps the routed widget tree inside
/// [MaterialApp.router.builder].
///
/// Guarantees:
/// - **Zero-frame private content leak:** While [BiometricLockPhase.checking] or
///   [BiometricLockPhase.locked], the protected child is kept [Offstage] with
///   tickers disabled and pointer events blocked behind an opaque obsidian shield.
/// - **Deep-link & navigation preservation:** GoRouter's route state remains
///   intact beneath the gate and is immediately revealed upon successful unlock.
/// - **Lifecycle observation:** Tracks foreground/background transitions for the
///   30-second grace period without duplicate prompts or authentication loops.
class BiometricLockGate extends ConsumerStatefulWidget {
  final Widget child;

  const BiometricLockGate({
    super.key,
    required this.child,
  });

  @override
  ConsumerState<BiometricLockGate> createState() => _BiometricLockGateState();
}

class _BiometricLockGateState extends ConsumerState<BiometricLockGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref
        .read(biometricLockControllerProvider.notifier)
        .onAppLifecycleStateChanged(state);
  }

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(biometricLockControllerProvider);
    final isBlocking = lockState.isBlocking;

    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: isBlocking,
          child: TickerMode(
            enabled: !isBlocking,
            child: AbsorbPointer(
              absorbing: isBlocking,
              child: widget.child,
            ),
          ),
        ),
        if (lockState.phase == BiometricLockPhase.checking)
          const _BiometricCheckingShield(),
        if (lockState.phase == BiometricLockPhase.locked)
          BiometricLockScreen(lockState: lockState),
      ],
    );
  }
}

/// Opaque obsidian shield displayed during cold-start App Lock verification so
/// zero frames of private dashboard content ever appear before authentication.
class _BiometricCheckingShield extends StatelessWidget {
  const _BiometricCheckingShield();

  @override
  Widget build(BuildContext context) {
    return const Material(
      key: ValueKey('biometric_lock_checking_shield'),
      color: AppTheme.voidBackground,
      child: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.shield_outlined,
                color: AppTheme.crimson,
                size: 36,
              ),
              SizedBox(height: 16),
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  valueColor: AlwaysStoppedAnimation<Color>(AppTheme.crimson),
                ),
              ),
              SizedBox(height: 14),
              Text(
                'Securing session...',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean, focused obsidian/charcoal App Locked screen with restrained crimson
/// accents, one primary biometric action, and a genuine password recovery route.
class BiometricLockScreen extends ConsumerStatefulWidget {
  final BiometricLockState lockState;

  const BiometricLockScreen({
    super.key,
    required this.lockState,
  });

  @override
  ConsumerState<BiometricLockScreen> createState() =>
      _BiometricLockScreenState();
}

class _BiometricLockScreenState extends ConsumerState<BiometricLockScreen> {
  final _passwordController = TextEditingController();
  bool _showPasswordForm = false;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _showPasswordForm = widget.lockState.requiresPasswordFallback ||
        !widget.lockState.canAttemptBiometrics;
  }

  @override
  void didUpdateWidget(covariant BiometricLockScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.lockState.requiresPasswordFallback ||
            !widget.lockState.canAttemptBiometrics) &&
        !_showPasswordForm) {
      _showPasswordForm = true;
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleUnlockWithBiometrics() async {
    HapticFeedback.lightImpact();
    await ref
        .read(biometricLockControllerProvider.notifier)
        .authenticateToUnlock(autoTriggered: false);
  }

  Future<void> _handlePasswordSubmit() async {
    HapticFeedback.lightImpact();
    final ok = await ref
        .read(biometricLockControllerProvider.notifier)
        .recoverWithPassword(_passwordController.text);
    if (ok && mounted) {
      _passwordController.clear();
    }
  }

  Future<void> _handleSignOutAndSwitch() async {
    HapticFeedback.mediumImpact();
    await ref
        .read(biometricLockControllerProvider.notifier)
        .signOutAndSwitchAccount();
  }

  @override
  Widget build(BuildContext context) {
    final lockState = widget.lockState;
    final bioService = ref.watch(biometricServiceProvider);
    final bioLabel =
        bioService.describeEnrolledBiometrics(lockState.enrolledBiometrics);
    final accountLabel = lockState.lockedUserDisplayName ??
        lockState.lockedUserEmail ??
        'Authenticated Account';

    final String subtitle;
    switch (lockState.reason) {
      case BiometricLockReason.enrollmentChanged:
        subtitle =
            'Device biometrics changed since App Lock was enabled. Verify your password to regain access.';
        break;
      case BiometricLockReason.storageFailure:
        subtitle =
            'Secure storage could not confirm your App Lock state. Verify your password to continue safely.';
        break;
      case BiometricLockReason.biometricUnavailable:
        subtitle =
            'Device biometrics are unavailable or not enrolled. Verify your account password to unlock.';
        break;
      case BiometricLockReason.backgroundTimeout:
        subtitle =
            'Session locked after being away from ArmSphere. Verify to resume where you left off.';
        break;
      case BiometricLockReason.manualLock:
        subtitle =
            'Your session is locked. Verify to return to your account.';
        break;
      case BiometricLockReason.coldStart:
      case null:
        subtitle =
            'Confirm your identity to access your ArmSphere account.';
        break;
    }

    return PopScope(
      canPop: false,
      child: Material(
        key: const ValueKey('biometric_lock_screen'),
        color: AppTheme.voidBackground,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF0A0D14),
                AppTheme.voidBackground,
                Color(0xFF06080D),
              ],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E121B),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0x28FFFFFF),
                        width: 1,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Locked indicator badge
                        Center(
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: AppTheme.crimson.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppTheme.crimson.withValues(alpha: 0.55),
                                width: 1.4,
                              ),
                            ),
                            child: const Icon(
                              Icons.lock_outline_rounded,
                              color: AppTheme.crimson,
                              size: 26,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'ARMSPHERE LOCKED',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          accountLabel,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        if (lockState.lockedUserEmail != null &&
                            lockState.lockedUserEmail != accountLabel) ...[
                          const SizedBox(height: 2),
                          Text(
                            lockState.lockedUserEmail!,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: AppTheme.textSecondary,
                          ),
                        ),

                        // Diagnostic / lockout / failure message
                        if (lockState.statusMessage != null &&
                            lockState.statusMessage!.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Container(
                            key: const ValueKey('biometric_lock_status_banner'),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.crimson.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppTheme.crimson.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 1),
                                  child: Icon(
                                    Icons.info_outline_rounded,
                                    size: 16,
                                    color: AppTheme.crimson,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    lockState.statusMessage!,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      height: 1.4,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 20),

                        // Primary Biometric Unlock Action
                        if (lockState.canAttemptBiometrics) ...[
                          SizedBox(
                            height: 48,
                            child: ElevatedButton.icon(
                              key: const ValueKey('biometric_unlock_primary_btn'),
                              onPressed: lockState.isAuthenticating ||
                                      lockState.isPasswordSubmitting
                                  ? null
                                  : _handleUnlockWithBiometrics,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.crimson,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor:
                                    AppTheme.crimson.withValues(alpha: 0.4),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 0,
                              ),
                              icon: lockState.isAuthenticating
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Colors.white,
                                        ),
                                      ),
                                    )
                                  : const Icon(Icons.fingerprint, size: 20),
                              label: Text(
                                lockState.isAuthenticating
                                    ? 'Verifying...'
                                    : 'Unlock with $bioLabel',
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Account Password Recovery Route
                        if (!_showPasswordForm)
                          OutlinedButton.icon(
                            key: const ValueKey('biometric_recovery_toggle_btn'),
                            onPressed: lockState.isAuthenticating
                                ? null
                                : () {
                                    setState(() => _showPasswordForm = true);
                                  },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.textPrimary,
                              side: const BorderSide(
                                color: Color(0x33FFFFFF),
                                width: 1,
                              ),
                              minimumSize: const Size(double.infinity, 46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.password_rounded, size: 18),
                            label: const Text(
                              'Sign in with Password',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF090C13),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0x26FFFFFF),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'ACCOUNT PASSWORD RECOVERY',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                    color: AppTheme.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  key: const ValueKey(
                                      'biometric_recovery_password_input'),
                                  controller: _passwordController,
                                  obscureText: _obscurePassword,
                                  enabled: !lockState.isPasswordSubmitting,
                                  onSubmitted: (_) => _handlePasswordSubmit(),
                                  style: const TextStyle(
                                    color: AppTheme.textPrimary,
                                    fontSize: 14,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: 'Account Password',
                                    errorText: lockState.passwordError,
                                    prefixIcon: const Icon(
                                      Icons.lock_outline,
                                      size: 18,
                                      color: AppTheme.textSecondary,
                                    ),
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                        size: 18,
                                        color: AppTheme.textMuted,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _obscurePassword = !_obscurePassword;
                                        });
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  height: 44,
                                  child: ElevatedButton(
                                    key: const ValueKey(
                                        'biometric_recovery_submit_btn'),
                                    onPressed: lockState.isPasswordSubmitting
                                        ? null
                                        : _handlePasswordSubmit,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: lockState
                                              .canAttemptBiometrics
                                          ? const Color(0xFF1D2433)
                                          : AppTheme.crimson,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      elevation: 0,
                                    ),
                                    child: lockState.isPasswordSubmitting
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                Colors.white,
                                              ),
                                            ),
                                          )
                                        : const Text(
                                            'Verify Password & Unlock',
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 14),
                        TextButton(
                          key: const ValueKey('biometric_switch_account_btn'),
                          onPressed: lockState.isPasswordSubmitting
                              ? null
                              : _handleSignOutAndSwitch,
                          child: const Text(
                            'Sign Out or Switch Account',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Any biometric enrolled on this device can unlock ArmSphere while App Lock is enabled.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
