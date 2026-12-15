import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/dependency_providers.dart';
import 'secure_storage.dart';

/// Lightweight profile metadata for an account remembered on this device.
///
/// Security contract:
/// - NEVER stores plaintext passwords, PINs, or raw tokens.
/// - Per-account session tokens live strictly in encrypted [SecureStorage]
///   under a scoped per-`userId` key (`saved_account_session_v1::<userId>`).
class SavedDeviceAccount {
  final String userId;
  final String displayName;
  final String email;
  final String? avatarUrl;
  final String role;
  final DateTime lastUsedAt;
  final bool hasSavedSession;

  const SavedDeviceAccount({
    required this.userId,
    required this.displayName,
    required this.email,
    this.avatarUrl,
    this.role = 'ATHLETE',
    required this.lastUsedAt,
    this.hasSavedSession = false,
  });

  String get initials {
    final clean = displayName.trim();
    if (clean.isEmpty) {
      return email.isNotEmpty ? email[0].toUpperCase() : 'A';
    }
    final parts = clean.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return clean.substring(0, clean.length >= 2 ? 2 : 1).toUpperCase();
  }

  SavedDeviceAccount copyWith({
    String? userId,
    String? displayName,
    String? email,
    String? avatarUrl,
    bool clearAvatar = false,
    String? role,
    DateTime? lastUsedAt,
    bool? hasSavedSession,
  }) {
    return SavedDeviceAccount(
      userId: userId ?? this.userId,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      role: role ?? this.role,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      hasSavedSession: hasSavedSession ?? this.hasSavedSession,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'userId': userId,
        'displayName': displayName,
        'email': email,
        if (avatarUrl != null && avatarUrl!.trim().isNotEmpty)
          'avatarUrl': avatarUrl!.trim(),
        'role': role,
        'lastUsedAt': lastUsedAt.toUtc().toIso8601String(),
        'hasSavedSession': hasSavedSession,
      };

  static SavedDeviceAccount? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final userId = map['userId']?.toString().trim() ?? '';
    final email = map['email']?.toString().trim() ?? '';
    if (userId.isEmpty || email.isEmpty) return null;
    final displayNameRaw = map['displayName']?.toString().trim() ?? '';
    final avatarRaw = map['avatarUrl']?.toString().trim();
    final roleRaw = map['role']?.toString().trim().toUpperCase() ?? 'ATHLETE';
    final parsedTs = DateTime.tryParse(map['lastUsedAt']?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return SavedDeviceAccount(
      userId: userId,
      displayName: displayNameRaw.isNotEmpty ? displayNameRaw : email.split('@').first,
      email: email,
      avatarUrl: (avatarRaw != null && avatarRaw.isNotEmpty) ? avatarRaw : null,
      role: roleRaw.isNotEmpty ? roleRaw : 'ATHLETE',
      lastUsedAt: parsedTs.toUtc(),
      hasSavedSession: map['hasSavedSession'] == true,
    );
  }
}

/// Encrypted per-account token bundle stored inside [SecureStorage].
///
/// Never contains passwords or sensitive credentials outside active JWT tokens
/// plus a sanitized profile snapshot for immediate session restoration.
class SavedAccountSessionBundle {
  final String userId;
  final String? accessToken;
  final String? refreshToken;
  final Map<String, dynamic> userProfile;
  final String? activeRole;

  const SavedAccountSessionBundle({
    required this.userId,
    required this.accessToken,
    required this.refreshToken,
    required this.userProfile,
    this.activeRole,
  });

  bool get hasUsableToken =>
      (refreshToken != null && refreshToken!.trim().isNotEmpty) ||
      (accessToken != null && accessToken!.trim().isNotEmpty);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'userId': userId,
        if (accessToken != null && accessToken!.trim().isNotEmpty)
          'accessToken': accessToken!.trim(),
        if (refreshToken != null && refreshToken!.trim().isNotEmpty)
          'refreshToken': refreshToken!.trim(),
        'userProfile': _sanitizeProfile(userProfile),
        if (activeRole != null && activeRole!.trim().isNotEmpty)
          'activeRole': activeRole!.trim().toUpperCase(),
      };

  static Map<String, dynamic> _sanitizeProfile(Map<String, dynamic> source) {
    final sanitized = Map<String, dynamic>.from(source);
    sanitized.remove('password');
    sanitized.remove('passwordHash');
    sanitized.remove('accessToken');
    sanitized.remove('refreshToken');
    sanitized.remove('deviceTrustToken');
    return sanitized;
  }

  static SavedAccountSessionBundle? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final userId = map['userId']?.toString().trim() ?? '';
    if (userId.isEmpty) return null;
    final profileRaw = map['userProfile'];
    final profile = profileRaw is Map
        ? _sanitizeProfile(Map<String, dynamic>.from(profileRaw))
        : <String, dynamic>{};
    return SavedAccountSessionBundle(
      userId: userId,
      accessToken: map['accessToken']?.toString().trim(),
      refreshToken: map['refreshToken']?.toString().trim(),
      userProfile: profile,
      activeRole: map['activeRole']?.toString().trim(),
    );
  }
}

/// Manages remembered accounts on this device using [SecureStorage].
///
/// Guarantees:
/// 1. Survives `HiveStorage.clearAllCaches()` and `SecureStorage.clearSession()`.
/// 2. Resets cleanly on OS app data clear.
/// 3. NEVER persists plaintext passwords.
/// 4. Scopes every account's refresh/access token to its own encrypted key so
///    switching accounts or logging out cleanly revokes or isolates credentials.
class DeviceAccountStore {
  final SecureStorage _secureStorage;

  static const int maxSavedAccounts = 8;

  const DeviceAccountStore(this._secureStorage);

  /// Extracts a canonical [SavedDeviceAccount] from a user profile payload.
  static SavedDeviceAccount? extractFromProfile(
    Map<String, dynamic>? profile, {
    String? activeRole,
    bool hasSavedSession = false,
    DateTime? now,
  }) {
    if (profile == null) return null;
    final nestedUser =
        profile['user'] is Map ? Map<String, dynamic>.from(profile['user'] as Map) : null;
    final nestedAthlete = profile['profile'] is Map
        ? Map<String, dynamic>.from(profile['profile'] as Map)
        : null;

    final userId = (profile['id'] ??
            profile['userId'] ??
            nestedUser?['id'] ??
            nestedUser?['userId'] ??
            '')
        .toString()
        .trim();
    final email = (profile['email'] ?? nestedUser?['email'] ?? '').toString().trim();
    if (userId.isEmpty || email.isEmpty) return null;

    final displayName = (nestedAthlete?['displayName'] ??
            profile['displayName'] ??
            profile['fullName'] ??
            nestedUser?['fullName'] ??
            profile['name'] ??
            nestedUser?['name'] ??
            profile['username'] ??
            nestedUser?['username'] ??
            email.split('@').first)
        .toString()
        .trim();

    final avatarUrl = (nestedAthlete?['avatarUrl'] ??
            profile['avatarUrl'] ??
            nestedUser?['avatarUrl'])
        ?.toString()
        .trim();

    final role = (activeRole ??
            profile['role'] ??
            nestedUser?['role'] ??
            'ATHLETE')
        .toString()
        .trim()
        .toUpperCase();

    return SavedDeviceAccount(
      userId: userId,
      displayName: displayName.isNotEmpty ? displayName : email.split('@').first,
      email: email,
      avatarUrl: (avatarUrl != null && avatarUrl.isNotEmpty) ? avatarUrl : null,
      role: role.isNotEmpty ? role : 'ATHLETE',
      lastUsedAt: (now ?? DateTime.now()).toUtc(),
      hasSavedSession: hasSavedSession,
    );
  }

  /// Loads all saved device accounts sorted by most recently used first.
  Future<List<SavedDeviceAccount>> loadAccounts() async {
    final raw = await _secureStorage.getSavedAccountsIndexJson();
    if (raw == null || raw.trim().isEmpty) return const <SavedDeviceAccount>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <SavedDeviceAccount>[];
      final accounts = decoded
          .map(SavedDeviceAccount.fromJson)
          .whereType<SavedDeviceAccount>()
          .toList();
      accounts.sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
      return accounts;
    } catch (_) {
      return const <SavedDeviceAccount>[];
    }
  }

  Future<void> _saveAccountsIndex(List<SavedDeviceAccount> accounts) async {
    final sorted = List<SavedDeviceAccount>.from(accounts)
      ..sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
    final trimmed = sorted.length > maxSavedAccounts
        ? sorted.sublist(0, maxSavedAccounts)
        : sorted;
    await _secureStorage.setSavedAccountsIndexJson(
      jsonEncode(trimmed.map((a) => a.toJson()).toList()),
    );
  }

  /// Upserts lightweight profile metadata and (when tokens are provided) stores
  /// the encrypted token bundle in this user's scoped SecureStorage vault.
  Future<List<SavedDeviceAccount>> saveAccountSession({
    required Map<String, dynamic> profile,
    String? accessToken,
    String? refreshToken,
    String? activeRole,
    DateTime? now,
  }) async {
    final hasTokens = (refreshToken != null && refreshToken.trim().isNotEmpty) ||
        (accessToken != null && accessToken.trim().isNotEmpty);

    final extracted = extractFromProfile(
      profile,
      activeRole: activeRole,
      hasSavedSession: hasTokens,
      now: now,
    );
    if (extracted == null) {
      return loadAccounts();
    }

    final existing = await loadAccounts();
    final existingEntry = existing.cast<SavedDeviceAccount?>().firstWhere(
          (a) => a?.userId == extracted.userId,
          orElse: () => null,
        );

    if (hasTokens) {
      final bundle = SavedAccountSessionBundle(
        userId: extracted.userId,
        accessToken: accessToken?.trim(),
        refreshToken: refreshToken?.trim(),
        userProfile: profile,
        activeRole: activeRole ?? extracted.role,
      );
      await _secureStorage.setSavedAccountSessionJson(
        extracted.userId,
        jsonEncode(bundle.toJson()),
      );
    }

    final merged = extracted.copyWith(
      avatarUrl: extracted.avatarUrl ?? existingEntry?.avatarUrl,
      hasSavedSession: hasTokens || (existingEntry?.hasSavedSession ?? false),
    );

    final updated = <SavedDeviceAccount>[
      merged,
      ...existing.where((a) => a.userId != merged.userId),
    ];
    await _saveAccountsIndex(updated);
    return updated;
  }

  /// Reads the encrypted token bundle for [userId], or null if missing/revoked.
  Future<SavedAccountSessionBundle?> readAccountSession(String userId) async {
    final normalized = userId.trim();
    if (normalized.isEmpty) return null;
    final raw = await _secureStorage.getSavedAccountSessionJson(normalized);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return SavedAccountSessionBundle.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  /// Clears ONLY the encrypted tokens for [userId] (e.g., on explicit Log Out
  /// or expired refresh token) while keeping their lightweight saved-account
  /// shortcut card on this device so they can sign back in with email pre-filled.
  Future<List<SavedDeviceAccount>> clearSessionTokenForAccount(
    String userId,
  ) async {
    final normalized = userId.trim();
    if (normalized.isEmpty) return loadAccounts();
    await _secureStorage.deleteSavedAccountSession(normalized);
    final accounts = await loadAccounts();
    final updated = accounts.map((a) {
      if (a.userId != normalized) return a;
      return a.copyWith(hasSavedSession: false);
    }).toList();
    await _saveAccountsIndex(updated);
    return updated;
  }

  /// Removes an account completely from this device's saved switcher list and
  /// deletes its encrypted session bundle (never deletes the server account).
  Future<List<SavedDeviceAccount>> removeAccount(String userId) async {
    final normalized = userId.trim();
    if (normalized.isEmpty) return loadAccounts();
    await _secureStorage.deleteSavedAccountSession(normalized);
    final accounts = await loadAccounts();
    final updated = accounts.where((a) => a.userId != normalized).toList();
    await _saveAccountsIndex(updated);
    return updated;
  }
}

class SavedDeviceAccountsNotifier extends StateNotifier<List<SavedDeviceAccount>> {
  final DeviceAccountStore _store;

  SavedDeviceAccountsNotifier(this._store) : super(const <SavedDeviceAccount>[]) {
    refresh();
  }

  Future<void> refresh() async {
    try {
      final loaded = await _store.loadAccounts();
      if (mounted) {
        state = loaded;
      }
    } catch (_) {}
  }

  Future<void> saveSession({
    required Map<String, dynamic> profile,
    String? accessToken,
    String? refreshToken,
    String? activeRole,
  }) async {
    try {
      final updated = await _store.saveAccountSession(
        profile: profile,
        accessToken: accessToken,
        refreshToken: refreshToken,
        activeRole: activeRole,
      );
      if (mounted) {
        state = updated;
      }
    } catch (_) {}
  }

  Future<void> clearSessionToken(String userId) async {
    try {
      final updated = await _store.clearSessionTokenForAccount(userId);
      if (mounted) {
        state = updated;
      }
    } catch (_) {}
  }

  Future<void> removeAccount(String userId) async {
    try {
      final updated = await _store.removeAccount(userId);
      if (mounted) {
        state = updated;
      }
    } catch (_) {}
  }
}

final deviceAccountStoreProvider = Provider<DeviceAccountStore>((ref) {
  return DeviceAccountStore(ref.watch(secureStorageProvider));
});

final savedDeviceAccountsProvider =
    StateNotifierProvider<SavedDeviceAccountsNotifier, List<SavedDeviceAccount>>(
  (ref) => SavedDeviceAccountsNotifier(ref.watch(deviceAccountStoreProvider)),
);
