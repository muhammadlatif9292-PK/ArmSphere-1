import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import '../security/biometric_keystore_bridge.dart';
import '../storage/secure_storage.dart';

/// Hardware and enrollment state of biometric authentication on the device.
enum BiometricCapability {
  /// Biometric hardware is present and active, and the user has enrolled
  /// credentials (fingerprint, face, etc.) in device settings.
  available,

  /// Device hardware supports biometrics or screen security, but no
  /// biometric credentials have been enrolled by the user in system settings.
  notEnrolled,

  /// Device lacks biometric hardware, is running on an unsupported platform
  /// (e.g. web), or biometrics are permanently disabled.
  unsupported,
}

/// Explicit authentication policy for biometric prompts.
enum BiometricAuthPolicy {
  /// Strict biometric-only verification (`biometricOnly: true`).
  ///
  /// Device PIN/pattern cannot silently satisfy the prompt; users who cannot
  /// authenticate biometrically (wet/chalk fingers, lockout, hardware error)
  /// must recover using their ArmSphere account password.
  biometricOnly,

  /// Permits OS device credentials (PIN/pattern/passcode) when explicitly
  /// opted into by a non-strict caller.
  biometricOrDeviceCredential,
}

/// Structured outcome of a biometric authentication attempt.
enum BiometricAuthStatus {
  /// User successfully verified their biometric identity.
  success,

  /// Authentication failed (e.g. sensor error or unrecognized biometric).
  failed,

  /// User dismissed, canceled, or backed out of the system biometric dialog.
  canceled,

  /// No biometrics enrolled in device settings.
  notEnrolled,

  /// Biometrics not supported on device or platform.
  unsupported,

  /// Temporary biometric lockout (typically 30s) due to too many failed attempts.
  lockedOut,

  /// Permanent biometric lockout until device PIN/password is entered in OS settings.
  permanentlyLockedOut,

  /// Platform Keystore detected that the device's enrolled biometric set changed.
  enrollmentChanged,

  /// Scoped SecureStorage read or write failed without deleting unrelated keys.
  storageError,
}

/// Encapsulates the result and user-facing diagnostic message from an authentication attempt.
class BiometricAuthResult {
  final BiometricAuthStatus status;
  final String? message;

  const BiometricAuthResult({
    required this.status,
    this.message,
  });

  bool get isSuccess => status == BiometricAuthStatus.success;

  bool get isLockedOut =>
      status == BiometricAuthStatus.lockedOut ||
      status == BiometricAuthStatus.permanentlyLockedOut;

  @override
  String toString() => 'BiometricAuthResult(status: $status, message: $message)';
}

/// Structured read result for an account's stored App Lock preference.
class BiometricPreferenceStatus {
  final bool enabled;
  final bool hasStorageError;
  final String? errorMessage;
  final bool enrollmentKeyBound;

  const BiometricPreferenceStatus({
    required this.enabled,
    this.hasStorageError = false,
    this.errorMessage,
    this.enrollmentKeyBound = false,
  });
}

/// Structured result of enabling or disabling App Lock for an account.
class BiometricToggleResult {
  final bool success;
  final bool enabled;
  final BiometricAuthStatus authStatus;
  final String? message;
  final bool enrollmentKeyBound;

  const BiometricToggleResult({
    required this.success,
    required this.enabled,
    required this.authStatus,
    this.message,
    this.enrollmentKeyBound = false,
  });
}

/// Canonical biometric service wrapping [LocalAuthentication], account-scoped
/// [SecureStorage], and Android Keystore enrollment-change detection.
///
/// Security & Platform Boundaries:
/// 1. The operating system owns actual fingerprint/Face ID enrollment; every
///    biometric enrolled on the device can satisfy a prompt. ArmSphere never
///    claims individual fingerprint enrollment.
/// 2. App Lock preferences and runtime lock state are strictly scoped per
///    authenticated `userId`.
/// 3. On Android API 24+, enabling App Lock provisions an `AndroidKeyStore`
///    AES-256/GCM key with `setInvalidatedByBiometricEnrollment(true)`. If the
///    enrolled biometric set changes later, [verifyEnrollmentIntegrity] reports
///    [KeystoreEnrollmentStatus.invalidated] so fresh password reauthentication
///    is required.
/// 4. SecureStorage errors never trigger destructive `deleteAll()`.
class BiometricService {
  final LocalAuthentication _localAuth;
  final SecureStorage _secureStorage;
  final BiometricKeystoreBridge _keystoreBridge;
  final bool _isWebOverride;

  BiometricService({
    LocalAuthentication? localAuth,
    SecureStorage? secureStorage,
    BiometricKeystoreBridge? keystoreBridge,
    bool? isWebOverride,
  })  : _localAuth = localAuth ?? LocalAuthentication(),
        _secureStorage = secureStorage ?? SecureStorage(),
        _keystoreBridge = keystoreBridge ?? const BiometricKeystoreBridge(),
        _isWebOverride = isWebOverride ?? false;

  bool get _isWeb => _isWebOverride || kIsWeb;

  /// Evaluates device hardware and enrollment capability.
  /// Safely catches platform exceptions so unsupported or corrupt environments never crash.
  Future<BiometricCapability> getCapability() async {
    if (_isWeb) {
      return BiometricCapability.unsupported;
    }

    try {
      final isSupported = await _localAuth.isDeviceSupported();
      if (!isSupported) {
        return BiometricCapability.unsupported;
      }

      final canCheck = await _localAuth.canCheckBiometrics;
      if (!canCheck) {
        return BiometricCapability.unsupported;
      }

      final availableBiometrics = await _localAuth.getAvailableBiometrics();
      if (availableBiometrics.isEmpty) {
        return BiometricCapability.notEnrolled;
      }

      return BiometricCapability.available;
    } on PlatformException catch (e) {
      if (e.code == auth_error.notEnrolled ||
          e.code == auth_error.passcodeNotSet ||
          (e.message != null &&
              e.message!.toLowerCase().contains('not enrolled'))) {
        return BiometricCapability.notEnrolled;
      }
      return BiometricCapability.unsupported;
    } catch (_) {
      return BiometricCapability.unsupported;
    }
  }

  /// Lists specific enrolled biometric types reported by the platform.
  Future<List<BiometricType>> getEnrolledBiometrics() async {
    if (_isWeb) return const [];
    try {
      return await _localAuth.getAvailableBiometrics();
    } catch (_) {
      return const [];
    }
  }

  /// Human-readable label for the platform-reported biometric modalities.
  String describeEnrolledBiometrics(List<BiometricType> types) {
    final hasFace = types.contains(BiometricType.face);
    final hasFingerprint = types.contains(BiometricType.fingerprint);
    final hasStrong = types.contains(BiometricType.strong);
    final hasIris = types.contains(BiometricType.iris);

    if (hasFace && hasFingerprint) return 'Face or Fingerprint';
    if (hasFace) return 'Face Recognition';
    if (hasFingerprint) return 'Fingerprint';
    if (hasIris) return 'Iris Recognition';
    if (hasStrong) return 'Device Biometrics';
    return 'Device Biometrics';
  }

  /// Reads the App Lock preference for [userId], preserving storage error visibility
  /// without ever deleting unrelated credentials.
  Future<BiometricPreferenceStatus> readAppLockPreference({
    required String userId,
  }) async {
    final normalized = userId.trim();
    if (normalized.isEmpty) {
      return const BiometricPreferenceStatus(enabled: false);
    }

    final enabledRes =
        await _secureStorage.readBiometricsEnabledForUser(normalized);
    if (enabledRes.hasError) {
      return BiometricPreferenceStatus(
        enabled: false,
        hasStorageError: true,
        errorMessage: enabledRes.errorMessage ??
            'Unable to read App Lock setting from secure storage.',
      );
    }

    final keyBoundRes =
        await _secureStorage.readAppLockKeyBoundForUser(normalized);
    return BiometricPreferenceStatus(
      enabled: enabledRes.value ?? false,
      hasStorageError: false,
      enrollmentKeyBound: keyBoundRes.isOk && (keyBoundRes.value ?? false),
    );
  }

  /// Returns true ONLY IF biometric unlock is supported & enrolled on the device
  /// AND [userId] has enabled App Lock in settings.
  Future<bool> isBiometricUnlockAvailable({required String userId}) async {
    try {
      final pref = await readAppLockPreference(userId: userId);
      if (pref.hasStorageError || !pref.enabled) return false;

      final capability = await getCapability();
      return capability == BiometricCapability.available;
    } catch (_) {
      return false;
    }
  }

  /// Reads whether [userId] has App Lock enabled in secure storage.
  Future<bool> isBiometricsEnabled({required String userId}) async {
    final pref = await readAppLockPreference(userId: userId);
    return !pref.hasStorageError && pref.enabled;
  }

  /// Checks whether the platform-bound Keystore key for [userId] is still valid
  /// or has been invalidated by an OS biometric enrollment change.
  Future<KeystoreEnrollmentStatus> verifyEnrollmentIntegrity({
    required String userId,
  }) async {
    final normalized = userId.trim();
    if (normalized.isEmpty) return KeystoreEnrollmentStatus.unsupported;
    final boundRes = await _secureStorage.readAppLockKeyBoundForUser(normalized);
    if (boundRes.hasError || boundRes.value != true) {
      return KeystoreEnrollmentStatus.unsupported;
    }
    return _keystoreBridge.verifyEnrollmentKey(normalized);
  }

  /// Deletes the platform-bound Keystore key and clears its binding flag for [userId].
  Future<void> clearEnrollmentBinding({required String userId}) async {
    final normalized = userId.trim();
    if (normalized.isEmpty) return;
    await _keystoreBridge.deleteEnrollmentKey(normalized);
    await _secureStorage.setAppLockKeyBoundForUser(normalized, false);
  }

  /// Enables or disables App Lock strictly for [userId].
  ///
  /// When enabling:
  /// 1. Checks device hardware & biometric enrollment.
  /// 2. Requires one successful biometric-only system confirmation (when
  ///    [requireVerification] is true, the default).
  /// 3. Provisions a per-account Android Keystore enrollment-change key where
  ///    supported by the platform.
  /// 4. Persists the preference strictly under [userId] only after authentication.
  Future<BiometricToggleResult> setBiometricsEnabledForUser(
    bool enabled, {
    required String userId,
    bool requireVerification = true,
    String? localizedReason,
  }) async {
    final normalized = userId.trim();
    if (normalized.isEmpty) {
      return const BiometricToggleResult(
        success: false,
        enabled: false,
        authStatus: BiometricAuthStatus.failed,
        message: 'Sign in to an account before configuring App Lock.',
      );
    }

    if (!enabled) {
      final writeRes =
          await _secureStorage.setBiometricsEnabledForUser(normalized, false);
      if (writeRes.hasError) {
        return BiometricToggleResult(
          success: false,
          enabled: true,
          authStatus: BiometricAuthStatus.storageError,
          message:
              'Could not update App Lock preference in secure storage. Existing credentials were preserved.',
        );
      }
      await _secureStorage.clearAppLockRuntimeStateForUser(normalized);
      await clearEnrollmentBinding(userId: normalized);
      return const BiometricToggleResult(
        success: true,
        enabled: false,
        authStatus: BiometricAuthStatus.success,
        message: 'App Lock disabled for this account.',
      );
    }

    final capability = await getCapability();
    if (capability == BiometricCapability.unsupported) {
      return const BiometricToggleResult(
        success: false,
        enabled: false,
        authStatus: BiometricAuthStatus.unsupported,
        message: 'Biometric authentication is not supported on this device.',
      );
    }
    if (capability == BiometricCapability.notEnrolled) {
      return const BiometricToggleResult(
        success: false,
        enabled: false,
        authStatus: BiometricAuthStatus.notEnrolled,
        message:
            'No fingerprint or face is enrolled on this device. Enroll one in system Settings first.',
      );
    }

    if (requireVerification) {
      final authResult = await authenticate(
        localizedReason: localizedReason ??
            'Confirm with your device biometrics to enable ArmSphere App Lock',
        policy: BiometricAuthPolicy.biometricOnly,
      );
      if (!authResult.isSuccess) {
        return BiometricToggleResult(
          success: false,
          enabled: false,
          authStatus: authResult.status,
          message: authResult.message ??
              'Biometric verification did not complete. App Lock remains off.',
        );
      }
    }

    // Bind a per-account AndroidKeyStore enrollment-change key where supported.
    final keyStatus = await _keystoreBridge.provisionEnrollmentKey(normalized);
    final isKeyBound = keyStatus == KeystoreEnrollmentStatus.valid;
    await _secureStorage.setAppLockKeyBoundForUser(normalized, isKeyBound);

    final writeRes =
        await _secureStorage.setBiometricsEnabledForUser(normalized, true);
    if (writeRes.hasError) {
      await clearEnrollmentBinding(userId: normalized);
      return const BiometricToggleResult(
        success: false,
        enabled: false,
        authStatus: BiometricAuthStatus.storageError,
        message:
            'Unable to save App Lock setting to secure storage. Your session credentials were not modified.',
      );
    }

    await _secureStorage.clearAppLockRuntimeStateForUser(normalized);
    return BiometricToggleResult(
      success: true,
      enabled: true,
      authStatus: BiometricAuthStatus.success,
      enrollmentKeyBound: isKeyBound,
      message: 'App Lock enabled for this account.',
    );
  }

  /// Convenience boolean wrapper around [setBiometricsEnabledForUser].
  Future<bool> setBiometricsEnabled(
    bool enabled, {
    required String userId,
    bool requireVerification = true,
    String? localizedReason,
  }) async {
    final result = await setBiometricsEnabledForUser(
      enabled,
      userId: userId,
      requireVerification: requireVerification,
      localizedReason: localizedReason,
    );
    return result.success;
  }

  /// Safely invokes OS biometric authentication under an explicit [policy].
  ///
  /// Default policy is [BiometricAuthPolicy.biometricOnly] so device PIN/pattern
  /// cannot silently bypass biometric confirmation; callers always provide an
  /// ArmSphere account-password recovery route on failure or lockout.
  ///
  /// Returns a structured [BiometricAuthResult] rather than throwing errors.
  Future<BiometricAuthResult> authenticate({
    required String localizedReason,
    BiometricAuthPolicy policy = BiometricAuthPolicy.biometricOnly,
    bool? allowDeviceCredentials,
  }) async {
    final effectiveAllowCredentials = allowDeviceCredentials ??
        (policy == BiometricAuthPolicy.biometricOrDeviceCredential);

    final capability = await getCapability();

    if (capability == BiometricCapability.unsupported) {
      return const BiometricAuthResult(
        status: BiometricAuthStatus.unsupported,
        message: 'Biometrics are not supported on this device.',
      );
    }

    if (capability == BiometricCapability.notEnrolled) {
      return const BiometricAuthResult(
        status: BiometricAuthStatus.notEnrolled,
        message:
            'No biometric credentials are enrolled in system settings. Sign in with your account password.',
      );
    }

    try {
      final didAuthenticate = await _localAuth.authenticate(
        localizedReason: localizedReason,
        options: AuthenticationOptions(
          biometricOnly: !effectiveAllowCredentials,
          stickyAuth: true,
          useErrorDialogs: false,
        ),
      );

      if (didAuthenticate) {
        return const BiometricAuthResult(status: BiometricAuthStatus.success);
      }
      return const BiometricAuthResult(
        status: BiometricAuthStatus.canceled,
        message: 'Authentication was canceled or dismissed.',
      );
    } on PlatformException catch (e) {
      switch (e.code) {
        case auth_error.notAvailable:
          return const BiometricAuthResult(
            status: BiometricAuthStatus.unsupported,
            message: 'Biometrics are currently unavailable on this device.',
          );
        case auth_error.notEnrolled:
        case auth_error.passcodeNotSet:
          return const BiometricAuthResult(
            status: BiometricAuthStatus.notEnrolled,
            message:
                'No biometric credentials are enrolled on this device. Use your account password instead.',
          );
        case auth_error.lockedOut:
          return const BiometricAuthResult(
            status: BiometricAuthStatus.lockedOut,
            message:
                'Biometrics are temporarily locked out after multiple failed attempts. Wait a moment or sign in with your account password.',
          );
        case auth_error.permanentlyLockedOut:
          return const BiometricAuthResult(
            status: BiometricAuthStatus.permanentlyLockedOut,
            message:
                'Biometrics are permanently locked out by the device until you unlock your phone with its passcode, or sign in with your ArmSphere password.',
          );
        default:
          final lower = (e.message ?? '').toLowerCase();
          if (lower.contains('cancel') ||
              lower.contains('user canceled') ||
              lower.contains('dismissed') ||
              lower.contains('negative button')) {
            return const BiometricAuthResult(
              status: BiometricAuthStatus.canceled,
              message: 'Authentication was canceled.',
            );
          }
          return BiometricAuthResult(
            status: BiometricAuthStatus.failed,
            message: e.message ??
                'Biometric recognition failed. Dry or wipe your hands and retry, or sign in with your password.',
          );
      }
    } catch (e) {
      return BiometricAuthResult(
        status: BiometricAuthStatus.failed,
        message: e.toString(),
      );
    }
  }
}
