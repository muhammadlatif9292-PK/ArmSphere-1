import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../security/biometric_keystore_bridge.dart';
import '../services/biometric_service.dart';
import 'dependency_providers.dart';

export '../security/biometric_keystore_bridge.dart';
export '../services/biometric_service.dart';

/// Resolves the canonical authenticated user ID from [AuthState], or null when
/// unauthenticated.
String? resolveAuthenticatedUserId(AuthState authState) {
  if (authState.status != AuthStatus.authenticated &&
      authState.status != AuthStatus.onboardingRequired) {
    return null;
  }
  final profile = authState.userProfile;
  if (profile == null) return null;
  final nestedUser = profile['user'];
  final rawId = profile['id'] ??
      profile['userId'] ??
      (nestedUser is Map ? (nestedUser['id'] ?? nestedUser['userId']) : null);
  final normalized = rawId?.toString().trim();
  if (normalized == null || normalized.isEmpty) return null;
  return normalized;
}

/// Platform Keystore bridge provider (Android API 24+ enrollment-change detection).
final biometricKeystoreBridgeProvider = Provider<BiometricKeystoreBridge>((ref) {
  return const BiometricKeystoreBridge();
});

/// Single canonical provider for [BiometricService] used across Settings,
/// App Lock, Login, Referee, and Admin flows.
final biometricServiceProvider = Provider<BiometricService>((ref) {
  final secureStorage = ref.watch(secureStorageProvider);
  final keystoreBridge = ref.watch(biometricKeystoreBridgeProvider);
  return BiometricService(
    secureStorage: secureStorage,
    keystoreBridge: keystoreBridge,
  );
});

/// Evaluates device hardware support and user credential enrollment.
final biometricCapabilityProvider = FutureProvider<BiometricCapability>((ref) async {
  final service = ref.watch(biometricServiceProvider);
  return await service.getCapability();
});

/// Lists platform-reported enrolled biometric types (face, fingerprint, etc.).
final enrolledBiometricsProvider = FutureProvider<List<BiometricType>>((ref) async {
  final service = ref.watch(biometricServiceProvider);
  return await service.getEnrolledBiometrics();
});

/// Manages the authenticated account's App Lock toggle state, strictly scoped
/// to [userId]. Never inherits another account's preference.
class BiometricEnabledNotifier extends StateNotifier<AsyncValue<bool>> {
  final BiometricService _service;
  final String? _userId;

  BiometricEnabledNotifier(
    this._service, {
    String? userId,
  })  : _userId = userId?.trim().isEmpty == true ? null : userId?.trim(),
        super(const AsyncValue.loading()) {
    _load();
  }

  String? get userId => _userId;

  Future<void> _load() async {
    final uid = _userId;
    if (uid == null) {
      if (mounted) state = const AsyncValue.data(false);
      return;
    }
    try {
      final pref = await _service.readAppLockPreference(userId: uid);
      if (!mounted) return;
      if (pref.hasStorageError) {
        state = AsyncValue.error(
          StateError(pref.errorMessage ?? 'Unable to read App Lock setting.'),
          StackTrace.current,
        );
      } else {
        state = AsyncValue.data(pref.enabled);
      }
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  /// Toggles App Lock for the active account and returns detailed outcome metadata.
  Future<BiometricToggleResult> toggleWithResult(
    bool enable, {
    String? localizedReason,
  }) async {
    final uid = _userId;
    if (uid == null) {
      return const BiometricToggleResult(
        success: false,
        enabled: false,
        authStatus: BiometricAuthStatus.failed,
        message: 'Sign in before changing App Lock settings.',
      );
    }

    if (mounted) state = const AsyncValue.loading();
    try {
      final result = await _service.setBiometricsEnabledForUser(
        enable,
        userId: uid,
        localizedReason: localizedReason,
      );
      final pref = await _service.readAppLockPreference(userId: uid);
      if (mounted) {
        if (pref.hasStorageError) {
          state = AsyncValue.error(
            StateError(pref.errorMessage ?? 'Unable to read App Lock setting.'),
            StackTrace.current,
          );
        } else {
          state = AsyncValue.data(pref.enabled);
        }
      }
      return result;
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
      return BiometricToggleResult(
        success: false,
        enabled: false,
        authStatus: BiometricAuthStatus.failed,
        message: e.toString(),
      );
    }
  }

  /// Boolean convenience wrapper around [toggleWithResult].
  Future<bool> toggle(bool enable, {String? localizedReason}) async {
    final result = await toggleWithResult(
      enable,
      localizedReason: localizedReason,
    );
    return result.success;
  }

  /// Refreshes state from storage (e.g. after enrollment change or recovery).
  Future<void> refresh() => _load();
}

/// Reactive account-scoped provider for the App Lock enabled preference.
///
/// Automatically resets and reloads whenever the authenticated user changes.
final biometricEnabledProvider =
    StateNotifierProvider<BiometricEnabledNotifier, AsyncValue<bool>>((ref) {
  final service = ref.watch(biometricServiceProvider);
  final userId = ref.watch(
    authProvider.select((authState) => resolveAuthenticatedUserId(authState)),
  );
  return BiometricEnabledNotifier(service, userId: userId);
});
