import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Result of checking a platform-bound biometric cryptographic key.
enum KeystoreEnrollmentStatus {
  /// The hardware-backed key exists and matches the current OS biometric enrollment set.
  valid,

  /// The OS permanently invalidated the key because biometrics were added or removed.
  invalidated,

  /// No key has been provisioned yet for this account on this device.
  missing,

  /// Platform or API level does not support biometric-enrollment-invalidated keys.
  unsupported,

  /// Keystore check encountered an unexpected platform error.
  error,
}

/// Bridge to native platform Keystore enrollment-change detection.
///
/// On Android API 24+, this uses an `AndroidKeyStore` AES-256/GCM key created with
/// `setInvalidatedByBiometricEnrollment(true)` (and `AUTH_BIOMETRIC_STRONG` on API 30+).
/// Whenever the device's enrolled biometric set changes (e.g., a new fingerprint or face
/// is added or removed), `verifyEnrollmentKey` detects `KeyPermanentlyInvalidatedException`
/// and returns [KeystoreEnrollmentStatus.invalidated].
///
/// Security limitation: Even with enrollment-change detection, the OS never identifies
/// *which* enrolled individual authenticated — any biometric enrolled at the time App Lock
/// was enabled can unlock the device. On unsupported platforms (Web, Android API < 24, or
/// platforms without a native channel), this bridge safely returns [KeystoreEnrollmentStatus.unsupported].
class BiometricKeystoreBridge {
  static const MethodChannel _defaultChannel =
      MethodChannel('com.armsphere.app/biometric_keystore');

  final MethodChannel _channel;
  final bool _isWebOverride;

  const BiometricKeystoreBridge({
    MethodChannel? channel,
    bool? isWebOverride,
  })  : _channel = channel ?? _defaultChannel,
        _isWebOverride = isWebOverride ?? false;

  bool get _isWeb => _isWebOverride || kIsWeb;

  Future<bool> isEnrollmentDetectionSupported() async {
    if (_isWeb) return false;
    try {
      final supported =
          await _channel.invokeMethod<bool>('isEnrollmentDetectionSupported');
      return supported == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<KeystoreEnrollmentStatus> provisionEnrollmentKey(String userId) async {
    final normalized = userId.trim();
    if (_isWeb || normalized.isEmpty) {
      return KeystoreEnrollmentStatus.unsupported;
    }
    try {
      final raw = await _channel.invokeMethod<String>(
        'provisionEnrollmentKey',
        <String, dynamic>{'userId': normalized},
      );
      return _parseStatus(raw);
    } on MissingPluginException {
      return KeystoreEnrollmentStatus.unsupported;
    } on PlatformException {
      return KeystoreEnrollmentStatus.error;
    } catch (_) {
      return KeystoreEnrollmentStatus.error;
    }
  }

  Future<KeystoreEnrollmentStatus> verifyEnrollmentKey(String userId) async {
    final normalized = userId.trim();
    if (_isWeb || normalized.isEmpty) {
      return KeystoreEnrollmentStatus.unsupported;
    }
    try {
      final raw = await _channel.invokeMethod<String>(
        'verifyEnrollmentKey',
        <String, dynamic>{'userId': normalized},
      );
      return _parseStatus(raw);
    } on MissingPluginException {
      return KeystoreEnrollmentStatus.unsupported;
    } on PlatformException {
      return KeystoreEnrollmentStatus.error;
    } catch (_) {
      return KeystoreEnrollmentStatus.error;
    }
  }

  Future<bool> deleteEnrollmentKey(String userId) async {
    final normalized = userId.trim();
    if (_isWeb || normalized.isEmpty) return false;
    try {
      final deleted = await _channel.invokeMethod<bool>(
        'deleteEnrollmentKey',
        <String, dynamic>{'userId': normalized},
      );
      return deleted == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  KeystoreEnrollmentStatus _parseStatus(String? raw) {
    switch (raw) {
      case 'valid':
        return KeystoreEnrollmentStatus.valid;
      case 'invalidated':
        return KeystoreEnrollmentStatus.invalidated;
      case 'missing':
        return KeystoreEnrollmentStatus.missing;
      case 'unsupported':
        return KeystoreEnrollmentStatus.unsupported;
      default:
        return KeystoreEnrollmentStatus.error;
    }
  }
}
