import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../providers/biometric_provider.dart';
import '../providers/dependency_providers.dart';
import '../storage/secure_storage.dart';

/// Lifecycle phase of the authenticated App Lock gate.
enum BiometricLockPhase {
  /// Private application content may be rendered normally.
  unlocked,

  /// Cold-start / session-restore is evaluating the user's App Lock preference.
  /// An opaque shield is shown so zero frames of private content leak.
  checking,

  /// Authenticated session is actively locked behind the App Lock screen.
  locked,
}

/// Explains why the lock gate engaged so the UI can guide the owner clearly.
enum BiometricLockReason {
  coldStart,
  backgroundTimeout,
  manualLock,
  enrollmentChanged,
  storageFailure,
  biometricUnavailable,
}

/// Immutable state driving [BiometricLockGate] and [BiometricLockScreen].
class BiometricLockState {
  final BiometricLockPhase phase;
  final String? lockedUserId;
  final String? lockedUserDisplayName;
  final String? lockedUserEmail;
  final BiometricLockReason? reason;
  final BiometricAuthStatus? lastAuthStatus;
  final String? statusMessage;
  final bool isAuthenticating;
  final bool enrollmentChanged;
  final bool requiresPasswordFallback;
  final bool isPasswordSubmitting;
  final String? passwordError;
  final DateTime? backgroundedAt;
  final List<BiometricType> enrolledBiometrics;

  const BiometricLockState({
    required this.phase,
    this.lockedUserId,
    this.lockedUserDisplayName,
    this.lockedUserEmail,
    this.reason,
    this.lastAuthStatus,
    this.statusMessage,
    this.isAuthenticating = false,
    this.enrollmentChanged = false,
    this.requiresPasswordFallback = false,
    this.isPasswordSubmitting = false,
    this.passwordError,
    this.backgroundedAt,
    this.enrolledBiometrics = const [],
  });

  const BiometricLockState.unlocked() : this(phase: BiometricLockPhase.unlocked);

  bool get isBlocking => phase != BiometricLockPhase.unlocked;

  bool get canAttemptBiometrics =>
      phase == BiometricLockPhase.locked &&
      !enrollmentChanged &&
      reason != BiometricLockReason.storageFailure &&
      reason != BiometricLockReason.biometricUnavailable &&
      lastAuthStatus != BiometricAuthStatus.permanentlyLockedOut &&
      lastAuthStatus != BiometricAuthStatus.notEnrolled &&
      lastAuthStatus != BiometricAuthStatus.unsupported;

  BiometricLockState copyWith({
    BiometricLockPhase? phase,
    String? lockedUserId,
    bool clearLockedUser = false,
    String? lockedUserDisplayName,
    String? lockedUserEmail,
    BiometricLockReason? reason,
    bool clearReason = false,
    BiometricAuthStatus? lastAuthStatus,
    bool clearLastAuthStatus = false,
    String? statusMessage,
    bool clearStatusMessage = false,
    bool? isAuthenticating,
    bool? enrollmentChanged,
    bool? requiresPasswordFallback,
    bool? isPasswordSubmitting,
    String? passwordError,
    bool clearPasswordError = false,
    DateTime? backgroundedAt,
    bool clearBackgroundedAt = false,
    List<BiometricType>? enrolledBiometrics,
  }) {
    return BiometricLockState(
      phase: phase ?? this.phase,
      lockedUserId: clearLockedUser ? null : (lockedUserId ?? this.lockedUserId),
      lockedUserDisplayName: clearLockedUser
          ? null
          : (lockedUserDisplayName ?? this.lockedUserDisplayName),
      lockedUserEmail:
          clearLockedUser ? null : (lockedUserEmail ?? this.lockedUserEmail),
      reason: clearReason ? null : (reason ?? this.reason),
      lastAuthStatus: clearLastAuthStatus
          ? null
          : (lastAuthStatus ?? this.lastAuthStatus),
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
      isAuthenticating: isAuthenticating ?? this.isAuthenticating,
      enrollmentChanged: enrollmentChanged ?? this.enrollmentChanged,
      requiresPasswordFallback:
          requiresPasswordFallback ?? this.requiresPasswordFallback,
      isPasswordSubmitting: isPasswordSubmitting ?? this.isPasswordSubmitting,
      passwordError:
          clearPasswordError ? null : (passwordError ?? this.passwordError),
      backgroundedAt: clearBackgroundedAt
          ? null
          : (backgroundedAt ?? this.backgroundedAt),
      enrolledBiometrics: enrolledBiometrics ?? this.enrolledBiometrics,
    );
  }
}

/// Injectable clock provider for deterministic background grace-period tests.
final biometricLockClockProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// Configurable background unlock grace period (default: 30 seconds).
final biometricLockGracePeriodProvider = Provider<Duration>((ref) {
  return const Duration(seconds: 30);
});

/// Single canonical controller managing authenticated App Lock enforcement
/// across cold start, background/resume grace periods, manual lock, enrollment
/// changes, storage failures, and real password re-authentication recovery.
class BiometricLockController extends StateNotifier<BiometricLockState> {
  final Ref _ref;
  final BiometricService _biometricService;
  final SecureStorage _secureStorage;
  final DateTime Function() _clock;
  final Duration _gracePeriod;

  bool _isPromptInFlight = false;
  int _evaluationEpoch = 0;
  String? _lastHandledUserId;
  AuthStatus? _lastHandledAuthStatus;

  BiometricLockController({
    required Ref ref,
    required BiometricService biometricService,
    required SecureStorage secureStorage,
    required DateTime Function() clock,
    required Duration gracePeriod,
  })  : _ref = ref,
        _biometricService = biometricService,
        _secureStorage = secureStorage,
        _clock = clock,
        _gracePeriod = gracePeriod,
        super(const BiometricLockState.unlocked()) {
    // Evaluate initial auth state immediately so cold starts never leak a frame.
    handleAuthStateChanged(_ref.read(authProvider));

    _ref.listen<AuthState>(authProvider, (previous, next) {
      handleAuthStateChanged(next);
    });
  }

  /// Exposed for deterministic testing and auth-state transitions.
  void handleAuthStateChanged(AuthState authState) {
    final uid = resolveAuthenticatedUserId(authState);
    final isAuthenticatedLike = authState.status == AuthStatus.authenticated ||
        authState.status == AuthStatus.onboardingRequired;

    if (!isAuthenticatedLike || uid == null) {
      _evaluationEpoch++;
      _lastHandledUserId = null;
      _lastHandledAuthStatus = authState.status;
      _isPromptInFlight = false;
      if (state.phase != BiometricLockPhase.unlocked ||
          state.lockedUserId != null ||
          state.backgroundedAt != null) {
        state = const BiometricLockState.unlocked();
      }
      return;
    }

    final userChanged = _lastHandledUserId != uid;
    final transitionedIntoAuth =
        _lastHandledAuthStatus != AuthStatus.authenticated &&
            _lastHandledAuthStatus != AuthStatus.onboardingRequired;

    _lastHandledUserId = uid;
    _lastHandledAuthStatus = authState.status;

    if (!userChanged && !transitionedIntoAuth) {
      return;
    }

    final displayName = _extractDisplayName(authState.userProfile);
    final email = _extractEmail(authState.userProfile);

    // Fresh interactive sign-in (user just verified password/MFA): do not
    // immediately block them, but reset any stale lock runtime markers and
    // restore their account-scoped preference for future locks.
    if (authState.sessionOrigin == SessionOrigin.interactive) {
      _evaluationEpoch++;
      _isPromptInFlight = false;
      state = const BiometricLockState.unlocked();
      unawaited(_secureStorage.clearAppLockRuntimeStateForUser(uid));
      return;
    }

    // Cold start / restored session: block private content SYNCHRONOUSLY before
    // any frame of the authenticated dashboard can paint.
    final epoch = ++_evaluationEpoch;
    state = BiometricLockState(
      phase: BiometricLockPhase.checking,
      lockedUserId: uid,
      lockedUserDisplayName: displayName,
      lockedUserEmail: email,
    );

    unawaited(_evaluateColdStartLock(
      epoch: epoch,
      userId: uid,
      displayName: displayName,
      email: email,
    ));
  }

  Future<void> _evaluateColdStartLock({
    required int epoch,
    required String userId,
    required String? displayName,
    required String? email,
  }) async {
    final pref = await _biometricService.readAppLockPreference(userId: userId);
    if (!mounted || epoch != _evaluationEpoch) return;

    if (pref.hasStorageError) {
      state = BiometricLockState(
        phase: BiometricLockPhase.locked,
        lockedUserId: userId,
        lockedUserDisplayName: displayName,
        lockedUserEmail: email,
        reason: BiometricLockReason.storageFailure,
        lastAuthStatus: BiometricAuthStatus.storageError,
        requiresPasswordFallback: true,
        statusMessage:
            'Unable to verify your App Lock setting from secure storage. Sign in with your account password to continue. Your credentials were preserved.',
      );
      return;
    }

    if (!pref.enabled) {
      // Also check if the user had explicitly locked the app before process kill
      final lockedRes = await _secureStorage.readAppLockLockedForUser(userId);
      if (!mounted || epoch != _evaluationEpoch) return;
      if (lockedRes.hasError) {
        state = BiometricLockState(
          phase: BiometricLockPhase.locked,
          lockedUserId: userId,
          lockedUserDisplayName: displayName,
          lockedUserEmail: email,
          reason: BiometricLockReason.storageFailure,
          lastAuthStatus: BiometricAuthStatus.storageError,
          requiresPasswordFallback: true,
          statusMessage:
              'Unable to verify lock state from secure storage. Please sign in with your account password.',
        );
        return;
      }
      state = const BiometricLockState.unlocked();
      return;
    }

    await _engageLockForUser(
      epoch: epoch,
      userId: userId,
      displayName: displayName,
      email: email,
      reason: BiometricLockReason.coldStart,
      autoPrompt: true,
    );
  }

  Future<void> _engageLockForUser({
    required int epoch,
    required String userId,
    required String? displayName,
    required String? email,
    required BiometricLockReason reason,
    required bool autoPrompt,
  }) async {
    await _secureStorage.setAppLockLockedForUser(userId, true);
    if (!mounted || epoch != _evaluationEpoch) return;

    // 1. Check AndroidKeyStore enrollment-change integrity when bound.
    final keyStatus =
        await _biometricService.verifyEnrollmentIntegrity(userId: userId);
    if (!mounted || epoch != _evaluationEpoch) return;

    if (keyStatus == KeystoreEnrollmentStatus.invalidated) {
      state = BiometricLockState(
        phase: BiometricLockPhase.locked,
        lockedUserId: userId,
        lockedUserDisplayName: displayName,
        lockedUserEmail: email,
        reason: BiometricLockReason.enrollmentChanged,
        lastAuthStatus: BiometricAuthStatus.enrollmentChanged,
        enrollmentChanged: true,
        requiresPasswordFallback: true,
        statusMessage:
            'Your device biometric enrollment changed since App Lock was enabled. Verify your account password to unlock and re-enable App Lock.',
      );
      return;
    }

    // 2. Verify hardware & enrollment availability.
    final capability = await _biometricService.getCapability();
    if (!mounted || epoch != _evaluationEpoch) return;

    if (capability != BiometricCapability.available) {
      final authStatus = capability == BiometricCapability.notEnrolled
          ? BiometricAuthStatus.notEnrolled
          : BiometricAuthStatus.unsupported;
      state = BiometricLockState(
        phase: BiometricLockPhase.locked,
        lockedUserId: userId,
        lockedUserDisplayName: displayName,
        lockedUserEmail: email,
        reason: BiometricLockReason.biometricUnavailable,
        lastAuthStatus: authStatus,
        requiresPasswordFallback: true,
        statusMessage: capability == BiometricCapability.notEnrolled
            ? 'No biometrics are currently enrolled on this device. Sign in with your account password to unlock.'
            : 'Biometric hardware is unavailable on this device. Sign in with your account password to unlock.',
      );
      return;
    }

    final enrolledTypes = await _biometricService.getEnrolledBiometrics();
    if (!mounted || epoch != _evaluationEpoch) return;

    state = BiometricLockState(
      phase: BiometricLockPhase.locked,
      lockedUserId: userId,
      lockedUserDisplayName: displayName,
      lockedUserEmail: email,
      reason: reason,
      enrolledBiometrics: enrolledTypes,
    );

    if (autoPrompt) {
      await authenticateToUnlock(autoTriggered: true);
    }
  }

  /// Handles foreground/background transitions while preventing duplicate
  /// prompts or OS BiometricPrompt lifecycle loops.
  Future<void> onAppLifecycleStateChanged(AppLifecycleState lifecycle) async {
    // System biometric prompts briefly transition the app through inactive/
    // paused/resumed on Android & iOS; ignore lifecycle ticks while a prompt
    // is active to prevent authentication loops.
    if (_isPromptInFlight) return;

    final authState = _ref.read(authProvider);
    final uid = resolveAuthenticatedUserId(authState);
    if (uid == null) return;

    if (lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.hidden) {
      if (state.phase == BiometricLockPhase.unlocked &&
          state.backgroundedAt == null) {
        final now = _clock();
        state = state.copyWith(backgroundedAt: now);
        unawaited(
          _secureStorage.setAppLockBackgroundTimestampForUser(
            uid,
            now.millisecondsSinceEpoch,
          ),
        );
      }
      return;
    }

    if (lifecycle == AppLifecycleState.resumed) {
      // If already locked (e.g. user canceled or locked manually), do not spam
      // another prompt automatically on resume.
      if (state.phase != BiometricLockPhase.unlocked) {
        return;
      }

      DateTime? bgTime = state.backgroundedAt;
      if (bgTime == null) {
        final persistedTs =
            await _secureStorage.readAppLockBackgroundTimestampForUser(uid);
        if (!mounted) return;
        if (persistedTs.isOk && persistedTs.value != null) {
          bgTime = DateTime.fromMillisecondsSinceEpoch(persistedTs.value!);
        }
      }

      state = state.copyWith(clearBackgroundedAt: true);
      unawaited(_secureStorage.setAppLockBackgroundTimestampForUser(uid, null));

      if (bgTime == null) return;

      final elapsed = _clock().difference(bgTime);
      if (elapsed < _gracePeriod) {
        // Short transition (e.g., checking WhatsApp for a code): remain unlocked.
        return;
      }

      final pref = await _biometricService.readAppLockPreference(userId: uid);
      if (!mounted) return;

      final displayName = _extractDisplayName(authState.userProfile);
      final email = _extractEmail(authState.userProfile);

      if (pref.hasStorageError) {
        state = BiometricLockState(
          phase: BiometricLockPhase.locked,
          lockedUserId: uid,
          lockedUserDisplayName: displayName,
          lockedUserEmail: email,
          reason: BiometricLockReason.storageFailure,
          lastAuthStatus: BiometricAuthStatus.storageError,
          requiresPasswordFallback: true,
          statusMessage:
              'Unable to verify your App Lock setting from secure storage. Sign in with your account password to continue.',
        );
        return;
      }

      if (!pref.enabled) return;

      final epoch = ++_evaluationEpoch;
      await _engageLockForUser(
        epoch: epoch,
        userId: uid,
        displayName: displayName,
        email: email,
        reason: BiometricLockReason.backgroundTimeout,
        autoPrompt: true,
      );
    }
  }

  /// Explicitly locks the active authenticated session without signing out.
  /// Preserves session tokens so the owner can unlock with biometrics or password.
  Future<void> lockNow({bool autoPrompt = false}) async {
    final authState = _ref.read(authProvider);
    final uid = resolveAuthenticatedUserId(authState);
    if (uid == null) return;

    final epoch = ++_evaluationEpoch;
    await _engageLockForUser(
      epoch: epoch,
      userId: uid,
      displayName: _extractDisplayName(authState.userProfile),
      email: _extractEmail(authState.userProfile),
      reason: BiometricLockReason.manualLock,
      autoPrompt: autoPrompt,
    );
  }

  /// Triggers a single native biometric verification attempt to release the lock.
  Future<BiometricAuthResult> authenticateToUnlock({
    bool autoTriggered = false,
  }) async {
    if (_isPromptInFlight) {
      return const BiometricAuthResult(
        status: BiometricAuthStatus.canceled,
        message: 'Biometric prompt already active.',
      );
    }
    if (state.phase != BiometricLockPhase.locked) {
      return const BiometricAuthResult(status: BiometricAuthStatus.success);
    }

    final uid = state.lockedUserId ??
        resolveAuthenticatedUserId(_ref.read(authProvider));
    if (uid == null) {
      state = const BiometricLockState.unlocked();
      return const BiometricAuthResult(status: BiometricAuthStatus.success);
    }

    if (state.enrollmentChanged) {
      return const BiometricAuthResult(
        status: BiometricAuthStatus.enrollmentChanged,
        message:
            'Device biometrics changed. Sign in with your account password to unlock.',
      );
    }

    if (state.reason == BiometricLockReason.storageFailure) {
      return const BiometricAuthResult(
        status: BiometricAuthStatus.storageError,
        message:
            'Secure storage check failed. Sign in with your account password to unlock.',
      );
    }

    _isPromptInFlight = true;
    state = state.copyWith(
      isAuthenticating: true,
      clearPasswordError: true,
    );

    try {
      // Re-verify enrollment integrity immediately before biometric prompt.
      final keyStatus =
          await _biometricService.verifyEnrollmentIntegrity(userId: uid);
      if (!mounted) {
        return const BiometricAuthResult(status: BiometricAuthStatus.canceled);
      }
      if (keyStatus == KeystoreEnrollmentStatus.invalidated) {
        state = state.copyWith(
          isAuthenticating: false,
          reason: BiometricLockReason.enrollmentChanged,
          lastAuthStatus: BiometricAuthStatus.enrollmentChanged,
          enrollmentChanged: true,
          requiresPasswordFallback: true,
          statusMessage:
              'Your device biometric enrollment changed. Verify your account password to unlock and re-enable App Lock.',
        );
        return const BiometricAuthResult(
          status: BiometricAuthStatus.enrollmentChanged,
          message: 'Device biometric enrollment changed.',
        );
      }

      final result = await _biometricService.authenticate(
        localizedReason: 'Unlock ArmSphere to access your account',
        policy: BiometricAuthPolicy.biometricOnly,
      );

      if (!mounted) return result;

      if (result.isSuccess) {
        await _secureStorage.clearAppLockRuntimeStateForUser(uid);
        state = const BiometricLockState.unlocked();
        return result;
      }

      final mustUsePassword = result.isLockedOut ||
          result.status == BiometricAuthStatus.notEnrolled ||
          result.status == BiometricAuthStatus.unsupported;

      String feedback;
      switch (result.status) {
        case BiometricAuthStatus.canceled:
          feedback = autoTriggered
              ? 'Authentication canceled. Tap Unlock with Biometrics to retry, or use your account password.'
              : 'Biometric prompt canceled. You can retry or sign in with your account password.';
          break;
        case BiometricAuthStatus.lockedOut:
          feedback = result.message ??
              'Biometrics are temporarily locked out. Wait a moment or sign in with your account password.';
          break;
        case BiometricAuthStatus.permanentlyLockedOut:
          feedback = result.message ??
              'Biometrics are permanently locked out by the device. Sign in with your ArmSphere account password.';
          break;
        case BiometricAuthStatus.notEnrolled:
        case BiometricAuthStatus.unsupported:
          feedback = result.message ??
              'Biometrics are unavailable on this device. Sign in with your account password.';
          break;
        default:
          feedback = result.message ??
              'Biometric recognition failed. If your hands are wet or chalky, wipe the sensor and retry, or sign in with your password.';
          break;
      }

      state = state.copyWith(
        isAuthenticating: false,
        lastAuthStatus: result.status,
        statusMessage: feedback,
        requiresPasswordFallback: mustUsePassword || state.requiresPasswordFallback,
      );
      return result;
    } finally {
      _isPromptInFlight = false;
      if (mounted && state.isAuthenticating) {
        state = state.copyWith(isAuthenticating: false);
      }
    }
  }

  /// Secure recovery fallback: genuinely re-authenticates the locked account's
  /// password against the backend before releasing the lock screen.
  ///
  /// NEVER dismisses the lock screen unless real password verification succeeds.
  Future<bool> recoverWithPassword(String password) async {
    final trimmed = password;
    if (trimmed.isEmpty) {
      state = state.copyWith(passwordError: 'Please enter your account password.');
      return false;
    }

    final uid = state.lockedUserId ??
        resolveAuthenticatedUserId(_ref.read(authProvider));
    if (uid == null) {
      state = const BiometricLockState.unlocked();
      return true;
    }

    state = state.copyWith(
      isPasswordSubmitting: true,
      clearPasswordError: true,
    );

    try {
      await _ref
          .read(authProvider.notifier)
          .reauthenticateLockedSession(trimmed);

      if (!mounted) return true;

      // If enrollment had changed, cleanly disable the invalidated App Lock
      // binding so the owner can re-enable App Lock with fresh verification.
      if (state.enrollmentChanged) {
        await _biometricService.setBiometricsEnabledForUser(
          false,
          userId: uid,
          requireVerification: false,
        );
        try {
          await _ref.read(biometricEnabledProvider.notifier).refresh();
        } catch (_) {}
      }

      await _secureStorage.clearAppLockRuntimeStateForUser(uid);
      state = const BiometricLockState.unlocked();
      return true;
    } catch (e) {
      if (!mounted) return false;
      final clean = e.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(
        isPasswordSubmitting: false,
        passwordError: clean.isEmpty
            ? 'Invalid password. Please try again or switch accounts.'
            : clean,
      );
      return false;
    }
  }

  /// Full account sign-out / switch from the lock screen so the owner is never
  /// trapped (e.g., if they forgot their password and need Forgot Password).
  Future<void> signOutAndSwitchAccount() async {
    _isPromptInFlight = false;
    _evaluationEpoch++;
    await _ref.read(authProvider.notifier).logout();
    if (mounted) {
      state = const BiometricLockState.unlocked();
    }
  }

  String? _extractDisplayName(Map<String, dynamic>? profile) {
    if (profile == null) return null;
    final raw = profile['displayName'] ??
        profile['fullName'] ??
        profile['name'] ??
        (profile['profile'] is Map
            ? (profile['profile'] as Map)['displayName']
            : null);
    final str = raw?.toString().trim();
    return (str == null || str.isEmpty) ? null : str;
  }

  String? _extractEmail(Map<String, dynamic>? profile) {
    if (profile == null) return null;
    final raw = profile['email'] ??
        (profile['user'] is Map ? (profile['user'] as Map)['email'] : null);
    final str = raw?.toString().trim();
    return (str == null || str.isEmpty) ? null : str;
  }
}

/// Canonical Riverpod provider for the authenticated App Lock controller.
final biometricLockControllerProvider =
    StateNotifierProvider<BiometricLockController, BiometricLockState>((ref) {
  final biometricService = ref.watch(biometricServiceProvider);
  final secureStorage = ref.watch(secureStorageProvider);
  final clock = ref.watch(biometricLockClockProvider);
  final gracePeriod = ref.watch(biometricLockGracePeriodProvider);

  return BiometricLockController(
    ref: ref,
    biometricService: biometricService,
    secureStorage: secureStorage,
    clock: clock,
    gracePeriod: gracePeriod,
  );
});
