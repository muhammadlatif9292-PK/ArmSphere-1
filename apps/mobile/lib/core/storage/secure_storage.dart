import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Structured outcome of a scoped [SecureStorage] read or write operation.
///
/// Allows security-critical callers (such as App Lock) to distinguish a missing
/// preference from a storage read/write failure without ever triggering a
/// destructive `deleteAll()`.
class SecureStorageResult<T> {
  final T? value;
  final bool hasError;
  final String? errorMessage;

  const SecureStorageResult.ok(this.value)
      : hasError = false,
        errorMessage = null;

  const SecureStorageResult.failure(this.errorMessage, {this.value})
      : hasError = true;

  bool get isOk => !hasError;
}

/// Typed exception surfaced when a scoped secure storage write cannot complete.
class SecureStorageException implements Exception {
  final String key;
  final String operation;
  final Object cause;

  const SecureStorageException({
    required this.key,
    required this.operation,
    required this.cause,
  });

  @override
  String toString() =>
      'SecureStorageException($operation failed for key "$key": $cause)';
}

/// Encrypted key-value wrapper around [FlutterSecureStorage].
///
/// Security & Integrity Guarantees:
/// - **No destructive fallbacks:** A failed read or write on one key NEVER calls
///   `deleteAll()`, preserving authentication tokens, refresh tokens, other
///   accounts' preferences, and the Hive encryption key.
/// - **Account-scoped App Lock keys:** Biometric preferences and lock runtime
///   metadata are strictly namespaced by authenticated `userId`.
class SecureStorage {
  final FlutterSecureStorage _storage;

  SecureStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                encryptedSharedPreferences: true,
              ),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock,
              ),
            );

  static const String _accessTokenKey = 'access_token';
  static const String _refreshTokenKey = 'refresh_token';
  static const String _sessionUserKey = 'session_user_data';
  static const String _hiveEncryptionKeyName = 'hive_encryption_key';

  // Per-account App Lock namespaces (v2 — strictly scoped per userId).
  static const String _biometricsEnabledPrefix = 'biometrics_enabled_v2::';
  static const String _appLockLockedPrefix = 'app_lock_locked_v2::';
  static const String _appLockBgTsPrefix = 'app_lock_bg_ts_v2::';
  static const String _appLockKeyBoundPrefix = 'app_lock_key_bound_v2::';
  static const String _appInstallIdKey = 'armsphere_app_install_id_v1';

  // Multi-account device switcher storage (metadata index + encrypted per-user
  // token vault). NEVER stores plaintext passwords and NEVER touched by
  // clearSession().
  static const String _savedAccountsIndexKey = 'saved_device_accounts_index_v1';
  static const String _savedAccountSessionPrefix = 'saved_account_session_v1::';

  String _scopedKey(String prefix, String userId) {
    final normalized = userId.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(userId, 'userId', 'Must not be empty');
    }
    return '$prefix${Uri.encodeComponent(normalized)}';
  }

  /// Reads a single key safely without ever deleting unrelated keys on failure.
  Future<SecureStorageResult<String>> _readKey(String key) async {
    try {
      final value = await _storage.read(key: key);
      return SecureStorageResult<String>.ok(value);
    } catch (e) {
      return SecureStorageResult<String>.failure(e.toString());
    }
  }

  /// Writes a single key safely. If an existing entry for this exact key is
  /// unreadable/corrupt, retries deleting ONLY this specific key before writing.
  /// Never calls `deleteAll()`.
  Future<SecureStorageResult<void>> _writeKey(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
      return const SecureStorageResult<void>.ok(null);
    } catch (firstError) {
      // Scoped single-key recovery only — never touch unrelated keys.
      try {
        await _storage.delete(key: key);
        await _storage.write(key: key, value: value);
        return const SecureStorageResult<void>.ok(null);
      } catch (secondError) {
        return SecureStorageResult<void>.failure(secondError.toString());
      }
    }
  }

  /// Deletes a single key safely without touching any other key.
  Future<SecureStorageResult<void>> _deleteKey(String key) async {
    try {
      await _storage.delete(key: key);
      return const SecureStorageResult<void>.ok(null);
    } catch (e) {
      return SecureStorageResult<void>.failure(e.toString());
    }
  }

  Future<String?> _safeRead(String key) async {
    final result = await _readKey(key);
    return result.value;
  }

  Future<void> _safeWrite(String key, String value) async {
    final result = await _writeKey(key, value);
    if (result.hasError) {
      throw SecureStorageException(
        key: key,
        operation: 'write',
        cause: result.errorMessage ?? 'unknown error',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Hive & Session Credentials
  // ---------------------------------------------------------------------------

  Future<void> setHiveEncryptionKey(String base64Key) async {
    await _safeWrite(_hiveEncryptionKeyName, base64Key);
  }

  Future<String?> getHiveEncryptionKey() async {
    return await _safeRead(_hiveEncryptionKeyName);
  }

  Future<void> setAccessToken(String token) async {
    await _safeWrite(_accessTokenKey, token);
  }

  Future<String?> getAccessToken() async {
    return await _safeRead(_accessTokenKey);
  }

  Future<void> setRefreshToken(String token) async {
    await _safeWrite(_refreshTokenKey, token);
  }

  Future<String?> getRefreshToken() async {
    return await _safeRead(_refreshTokenKey);
  }

  Future<void> setSessionUserData(String jsonStr) async {
    await _safeWrite(_sessionUserKey, jsonStr);
  }

  Future<String?> getSessionUserData() async {
    return await _safeRead(_sessionUserKey);
  }

  // ---------------------------------------------------------------------------
  // Account-Scoped App Lock & Biometric Preferences
  // ---------------------------------------------------------------------------

  /// Reads whether App Lock is enabled for [userId], distinguishing a missing
  /// preference from a SecureStorage failure.
  Future<SecureStorageResult<bool>> readBiometricsEnabledForUser(
    String userId,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<bool>.ok(false);
    }
    final key = _scopedKey(_biometricsEnabledPrefix, userId);
    final res = await _readKey(key);
    if (res.hasError) {
      return SecureStorageResult<bool>.failure(res.errorMessage);
    }
    return SecureStorageResult<bool>.ok(res.value == 'true');
  }

  /// Persists the App Lock enabled preference strictly for [userId].
  Future<SecureStorageResult<void>> setBiometricsEnabledForUser(
    String userId,
    bool enabled,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<void>.failure(
        'Cannot save App Lock preference without an authenticated userId.',
      );
    }
    final key = _scopedKey(_biometricsEnabledPrefix, userId);
    return _writeKey(key, enabled.toString());
  }

  /// Persists whether the authenticated session for [userId] is currently locked
  /// so process termination or device restart restores the locked gate.
  Future<SecureStorageResult<void>> setAppLockLockedForUser(
    String userId,
    bool locked,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<void>.ok(null);
    }
    final key = _scopedKey(_appLockLockedPrefix, userId);
    return _writeKey(key, locked.toString());
  }

  Future<SecureStorageResult<bool>> readAppLockLockedForUser(
    String userId,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<bool>.ok(false);
    }
    final key = _scopedKey(_appLockLockedPrefix, userId);
    final res = await _readKey(key);
    if (res.hasError) {
      return SecureStorageResult<bool>.failure(res.errorMessage);
    }
    return SecureStorageResult<bool>.ok(res.value == 'true');
  }

  /// Persists the foreground-exit timestamp (epoch ms) for [userId] so background
  /// grace-period checks survive OS process termination.
  Future<SecureStorageResult<void>> setAppLockBackgroundTimestampForUser(
    String userId,
    int? epochMs,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<void>.ok(null);
    }
    final key = _scopedKey(_appLockBgTsPrefix, userId);
    if (epochMs == null) {
      return _deleteKey(key);
    }
    return _writeKey(key, epochMs.toString());
  }

  Future<SecureStorageResult<int?>> readAppLockBackgroundTimestampForUser(
    String userId,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<int?>.ok(null);
    }
    final key = _scopedKey(_appLockBgTsPrefix, userId);
    final res = await _readKey(key);
    if (res.hasError) {
      return SecureStorageResult<int?>.failure(res.errorMessage);
    }
    if (res.value == null || res.value!.isEmpty) {
      return const SecureStorageResult<int?>.ok(null);
    }
    return SecureStorageResult<int?>.ok(int.tryParse(res.value!));
  }

  /// Records whether a platform Keystore enrollment-change key was bound for [userId].
  Future<SecureStorageResult<void>> setAppLockKeyBoundForUser(
    String userId,
    bool bound,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<void>.ok(null);
    }
    final key = _scopedKey(_appLockKeyBoundPrefix, userId);
    return _writeKey(key, bound.toString());
  }

  Future<SecureStorageResult<bool>> readAppLockKeyBoundForUser(
    String userId,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<bool>.ok(false);
    }
    final key = _scopedKey(_appLockKeyBoundPrefix, userId);
    final res = await _readKey(key);
    if (res.hasError) {
      return SecureStorageResult<bool>.failure(res.errorMessage);
    }
    return SecureStorageResult<bool>.ok(res.value == 'true');
  }

  /// Clears transient lock runtime metadata (locked flag + background timestamp)
  /// for [userId] while preserving their saved App Lock preference.
  Future<void> clearAppLockRuntimeStateForUser(String userId) async {
    if (userId.trim().isEmpty) return;
    await _deleteKey(_scopedKey(_appLockLockedPrefix, userId));
    await _deleteKey(_scopedKey(_appLockBgTsPrefix, userId));
  }

  /// Removes all App Lock preferences and runtime state for [userId] (e.g. account deletion).
  Future<void> clearAllAppLockStateForUser(String userId) async {
    if (userId.trim().isEmpty) return;
    await _deleteKey(_scopedKey(_biometricsEnabledPrefix, userId));
    await _deleteKey(_scopedKey(_appLockLockedPrefix, userId));
    await _deleteKey(_scopedKey(_appLockBgTsPrefix, userId));
    await _deleteKey(_scopedKey(_appLockKeyBoundPrefix, userId));
  }

  /// Convenience accessor requiring [userId]. Never reads a global unscoped key
  /// so another user's preference can never leak across accounts.
  Future<bool> getBiometricsEnabled({String? userId}) async {
    if (userId == null || userId.trim().isEmpty) return false;
    final res = await readBiometricsEnabledForUser(userId);
    return res.isOk && (res.value ?? false);
  }

  /// Convenience setter requiring [userId]. Refuses unscoped writes.
  Future<void> setBiometricsEnabled(bool enabled, {String? userId}) async {
    if (userId == null || userId.trim().isEmpty) {
      throw ArgumentError.value(
        userId,
        'userId',
        'App Lock preference must be scoped to an authenticated userId.',
      );
    }
    final res = await setBiometricsEnabledForUser(userId, enabled);
    if (res.hasError) {
      throw SecureStorageException(
        key: _scopedKey(_biometricsEnabledPrefix, userId),
        operation: 'write',
        cause: res.errorMessage ?? 'unknown error',
      );
    }
  }

  /// Reads the app-scoped random install ID used as an advisory anti-abuse
  /// device-binding signal (never IMEI, serial number, or MAC address).
  Future<String?> readAppInstallId() => _safeRead(_appInstallIdKey);

  /// Persists the app-scoped random install ID safely without touching unrelated keys.
  Future<void> writeAppInstallId(String installId) =>
      _safeWrite(_appInstallIdKey, installId);

  // ---------------------------------------------------------------------------
  // Multi-Account Device Switcher Vault (Encrypted, Never Plaintext Passwords)
  // ---------------------------------------------------------------------------

  Future<String?> getSavedAccountsIndexJson() =>
      _safeRead(_savedAccountsIndexKey);

  Future<SecureStorageResult<void>> setSavedAccountsIndexJson(String jsonStr) =>
      _writeKey(_savedAccountsIndexKey, jsonStr);

  Future<SecureStorageResult<void>> clearSavedAccountsIndex() =>
      _deleteKey(_savedAccountsIndexKey);

  Future<String?> getSavedAccountSessionJson(String userId) async {
    if (userId.trim().isEmpty) return null;
    return _safeRead(_scopedKey(_savedAccountSessionPrefix, userId));
  }

  Future<SecureStorageResult<void>> setSavedAccountSessionJson(
    String userId,
    String jsonStr,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<void>.failure(
        'Cannot store saved account session without userId.',
      );
    }
    return _writeKey(_scopedKey(_savedAccountSessionPrefix, userId), jsonStr);
  }

  Future<SecureStorageResult<void>> deleteSavedAccountSession(
    String userId,
  ) async {
    if (userId.trim().isEmpty) {
      return const SecureStorageResult<void>.ok(null);
    }
    return _deleteKey(_scopedKey(_savedAccountSessionPrefix, userId));
  }

  /// Clears ONLY active session credentials individually.
  ///
  /// NEVER calls `deleteAll()`, preserving:
  /// - Hive encryption key
  /// - Saved device accounts index & other accounts' encrypted session vaults
  /// - Per-account App Lock preferences (so User A's preference restores on re-login
  ///   while User B never inherits it)
  Future<void> clearSession() async {
    await _deleteKey(_accessTokenKey);
    await _deleteKey(_refreshTokenKey);
    await _deleteKey(_sessionUserKey);
  }

  /// Explicit full wipe (only for factory-reset / diagnostic clear).
  Future<void> clearAll() async {
    try {
      await _storage.deleteAll();
    } catch (_) {}
  }
}
