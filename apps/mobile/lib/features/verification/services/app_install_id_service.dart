// lib/features/verification/services/app_install_id_service.dart
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/storage/secure_storage.dart';

/// Provides a persistent, privacy-safe app-install UUID for advisory anti-abuse
/// device-binding signals.
///
/// Explicitly does NOT collect IMEI, hardware serial numbers, or MAC addresses.
class AppInstallIdService {
  final SecureStorage _secureStorage;
  static const Uuid _uuid = Uuid();

  AppInstallIdService(this._secureStorage);

  Future<String> getOrCreateInstallId() async {
    final existing = await _secureStorage.readAppInstallId();
    if (existing != null && existing.trim().isNotEmpty) {
      return existing.trim();
    }
    final generated = _uuid.v4();
    try {
      await _secureStorage.writeAppInstallId(generated);
    } catch (_) {
      // Non-fatal: still return generated session-scoped install ID
    }
    return generated;
  }

  String currentPlatformLabel() {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return defaultTargetPlatform.name;
    }
  }
}

final appInstallIdServiceProvider = Provider<AppInstallIdService>((ref) {
  return AppInstallIdService(ref.watch(secureStorageProvider));
});
