import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/biometric_provider.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/cache/mythic_swr_cache.dart';
import '../../../core/storage/device_account_store.dart';
import '../../../core/storage/hive_storage.dart';
import '../../../core/storage/secure_storage.dart';
import '../../../core/notifications/push_notification_manager.dart';
import '../../../core/widgets/official_qr_pass_sheet.dart';
import '../../match/models/match_dossier_models.dart';
import '../../tournament/services/tournament_offline_store.dart';

/// Result of attempting to switch to a saved account on this device.
enum AccountSwitchOutcome {
  switched,
  alreadyActive,
  reauthRequired,
  failed,
}

class AccountSwitchResult {
  final AccountSwitchOutcome outcome;
  final String? prefillEmail;
  final String? displayName;
  final String? message;

  const AccountSwitchResult({
    required this.outcome,
    this.prefillEmail,
    this.displayName,
    this.message,
  });

  bool get isSwitched => outcome == AccountSwitchOutcome.switched;
  bool get needsReauth => outcome == AccountSwitchOutcome.reauthRequired;
}

enum AuthStatus {
  unknown,
  unauthenticated,
  mfaRequired,
  onboardingRequired,
  authenticated,
}

enum SessionOrigin {
  /// Session was restored from encrypted local storage on cold start.
  /// App Lock MUST engage before revealing private UI if enabled for the account.
  restored,

  /// Session was just established interactively via email+password or MFA.
  interactive,
}

/// Role intents a user can express during first-run onboarding.
///
/// Intent is a product preference only. Actual capabilities are always
/// granted server-side; selecting an intent never elevates permissions.
class AuthState {
  final AuthStatus status;
  final Map<String, dynamic>? userProfile;
  final String? errorMessage;
  final String? roleIntent;
  final List<String> verifiedRoles;
  final List<Map<String, dynamic>> pendingRoleApplications;
  final String? activeRole;
  final SessionOrigin sessionOrigin;

  AuthState({
    required this.status,
    this.userProfile,
    this.errorMessage,
    this.roleIntent,
    this.verifiedRoles = const [],
    this.pendingRoleApplications = const [],
    this.activeRole,
    this.sessionOrigin = SessionOrigin.restored,
  });

  AuthState copyWith({
    AuthStatus? status,
    Map<String, dynamic>? userProfile,
    String? errorMessage,
    String? roleIntent,
    List<String>? verifiedRoles,
    List<Map<String, dynamic>>? pendingRoleApplications,
    String? activeRole,
    SessionOrigin? sessionOrigin,
  }) {
    return AuthState(
      status: status ?? this.status,
      userProfile: userProfile ?? this.userProfile,
      errorMessage: errorMessage ?? this.errorMessage,
      roleIntent: roleIntent ?? this.roleIntent,
      verifiedRoles: verifiedRoles ?? this.verifiedRoles,
      pendingRoleApplications: pendingRoleApplications ?? this.pendingRoleApplications,
      activeRole: activeRole ?? this.activeRole,
      sessionOrigin: sessionOrigin ?? this.sessionOrigin,
    );
  }

  bool hasRole(String role) {
    final r = role.toUpperCase();
    if (activeRole?.toUpperCase() == r) return true;
    if (userProfile?['role']?.toString().toUpperCase() == r) return true;
    return verifiedRoles.any((vr) => vr.toUpperCase() == r);
  }

  bool hasAnyRole(Iterable<String> roles) => roles.any(hasRole);
}

class AuthNotifier extends StateNotifier<AuthState> {
  final Ref ref;

  AuthNotifier(this.ref) : super(AuthState(status: AuthStatus.unknown)) {
    _init();
  }

  /// Re-checks cached session state and restores authentication.
  Future<void> checkInitialSession() => _init();

  void _initializeSync() {
    try {
      final diffSync = ref.read(differentialSyncManagerProvider);
      final offlineSync = ref.read(offlineSyncManagerProvider);
      final uid = (state.userProfile?['id'] ?? state.userProfile?['userId'])
          ?.toString()
          .trim();

      diffSync.startListening();
      offlineSync.setActiveScope(userId: uid);
      offlineSync.startListening();

      diffSync.pullDelta();
      offlineSync.syncQueue(activeUserId: uid);

      // Initialize Push Notifications and register FCM token
      ref.read(pushNotificationManagerProvider).initialize(ref);
    } catch (_) {
      // safe fallback to prevent bootstrap errors
    }
  }

  void _disposeSync() {
    try {
      ref.read(differentialSyncManagerProvider).dispose();
      // Keep the broadcast stream alive so logout -> sign-in resumes replay cleanly.
      ref.read(offlineSyncManagerProvider).stopListening();
    } catch (_) {
      // safe fallback
    }
  }

  /// Restores the previous session from encrypted storage.
  ///
  /// Tokens live in SecureStorage only; the Hive cache keeps a sanitized
  /// profile mirror (no tokens) used for fast startup and diagnostics.
  Future<void> _init() async {
    try {
      final hiveStorage = ref.read(hiveStorageProvider);
      await hiveStorage.initialize();
      final secureStorage = ref.read(secureStorageProvider);

      Map<String, dynamic>? profile = await _loadStoredProfile(secureStorage);

      if (profile == null) {
        // Legacy fallback: older builds kept the session in the Hive cache.
        final legacy = hiveStorage.getCachedData('auth_session_user');
        if (legacy is Map) {
          profile = _normalizeProfile(Map<String, dynamic>.from(legacy));
        }
      }

      if (profile == null) {
        state = AuthState(status: AuthStatus.unauthenticated);
        return;
      }

      final refreshToken = await secureStorage.getRefreshToken();
      if (refreshToken == null || refreshToken.isEmpty) {
        // Without session credentials no authenticated API call can be made.
        state = AuthState(status: AuthStatus.unauthenticated);
        return;
      }

      final onboarded = profile['isOnboarded'] as bool? ?? false;
      final verified = _extractVerifiedRoles(profile);
      final pending = _extractPendingApplications(profile);
      final cachedRole = _readActiveRole(hiveStorage);
      final activeRole = _resolveActiveRoleOnLaunch(verified, cachedRole);

      // Keep storage in sync with resolved launch role
      if (cachedRole != activeRole) {
        await hiveStorage.cacheData('auth_active_role', {'activeRole': activeRole});
      }

      state = AuthState(
        status: onboarded ? AuthStatus.authenticated : AuthStatus.onboardingRequired,
        userProfile: profile,
        roleIntent: _readRoleIntent(hiveStorage),
        verifiedRoles: verified,
        pendingRoleApplications: pending,
        activeRole: activeRole,
        sessionOrigin: SessionOrigin.restored,
      );
      // Ensure the restored account is recorded in DeviceAccountStore so
      // Settings -> Switch Account and Start-Screen Saved Accounts always list it.
      try {
        final accessToken = await secureStorage.getAccessToken();
        await ref.read(savedDeviceAccountsProvider.notifier).saveSession(
              profile: profile,
              accessToken: accessToken,
              refreshToken: refreshToken,
              activeRole: activeRole,
            );
      } catch (_) {}
      if (onboarded) {
        _initializeSync();
      }
    } catch (_) {
      state = AuthState(status: AuthStatus.unauthenticated);
    }
  }

  List<String> _extractVerifiedRoles(Map<String, dynamic>? profile) {
    if (profile == null) return const [];
    if (profile['verifiedRoles'] is List) {
      final roles = (profile['verifiedRoles'] as List)
          .map((e) => e.toString().toUpperCase())
          .toSet();
      // Ensure ATHLETE is always recognized if user has an active athlete profile
      if (profile['isOnboarded'] == true || profile['profile'] != null) {
        roles.add('ATHLETE');
      }
      return roles.toList();
    }
    final primaryRole = profile['role']?.toString().toUpperCase();
    if (primaryRole != null && primaryRole.isNotEmpty) {
      final roles = <String>{primaryRole};
      if (profile['roleGrants'] is List) {
        final granted = (profile['roleGrants'] as List)
            .whereType<Map>()
            .where((g) => g['isActive'] != false && g['role'] != null)
            .map((g) => g['role'].toString().toUpperCase());
        roles.addAll(granted);
      }
      if (profile['isOnboarded'] == true || profile['profile'] != null) {
        roles.add('ATHLETE');
      }
      return roles.toList();
    }
    return const ['ATHLETE'];
  }

  List<Map<String, dynamic>> _extractPendingApplications(Map<String, dynamic>? profile) {
    if (profile == null) return const [];
    if (profile['pendingApplications'] is List) {
      return (profile['pendingApplications'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  /// When a user logs in (e.g. fresh install / login with existing account):
  /// Default strictly to ATHLETE role unless the user has only 1 verified role.
  String _resolveActiveRoleOnLogin(List<String> verified) {
    if (verified.length == 1) {
      return verified.first;
    }
    if (verified.contains('ATHLETE')) {
      return 'ATHLETE';
    }
    if (verified.isNotEmpty) {
      return verified.first;
    }
    return 'ATHLETE';
  }

  /// When a user launches / returns to the app (cold start or continuing usage):
  /// Restore the last used role if verified; if only 1 role exists, use that; otherwise default to ATHLETE.
  String _resolveActiveRoleOnLaunch(
    List<String> verified,
    String? cachedRole,
  ) {
    if (verified.length == 1) {
      return verified.first;
    }
    if (cachedRole != null && verified.contains(cachedRole)) {
      return cachedRole;
    }
    if (verified.contains('ATHLETE')) {
      return 'ATHLETE';
    }
    if (verified.isNotEmpty) {
      return verified.first;
    }
    return 'ATHLETE';
  }

  String? _readActiveRole(HiveStorage hiveStorage) {
    try {
      final cached = hiveStorage.getCachedData('auth_active_role');
      if (cached is Map && cached['activeRole'] is String) {
        return cached['activeRole'] as String;
      } else if (cached is String) {
        return cached;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> _loadStoredProfile(SecureStorage secureStorage) async {
    final raw = await secureStorage.getSessionUserData();
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return _normalizeProfile(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return null;
  }

  /// Unwraps a nested `user` payload and strips credential material.
  Map<String, dynamic> _normalizeProfile(Map<String, dynamic> raw) {
    final nested = raw['user'];
    final base = nested is Map ? Map<String, dynamic>.from(nested) : raw;
    base.remove('accessToken');
    base.remove('refreshToken');
    base.remove('deviceTrustToken');
    base.remove('passwordHash');
    return base;
  }

  String? _readRoleIntent(HiveStorage hiveStorage) {
    try {
      final value = hiveStorage.getCachedData('auth_role_intent');
      if (value is Map && value['intent'] is String) {
        return value['intent'] as String;
      }
    } catch (_) {}
    return null;
  }

  /// Persists tokens to SecureStorage plus a sanitized profile mirror to Hive.
  ///
  /// Pass null for tokens when they should be left untouched.
  Future<void> _persistSession(
    Map<String, dynamic> profile,
    String? accessToken,
    String? refreshToken, {
    String? activeRole,
  }) async {
    final secureStorage = ref.read(secureStorageProvider);
    final hiveStorage = ref.read(hiveStorageProvider);

    if (accessToken != null && accessToken.isNotEmpty) {
      await secureStorage.setAccessToken(accessToken);
    }
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await secureStorage.setRefreshToken(refreshToken);
    }
    await secureStorage.setSessionUserData(jsonEncode(profile));

    final safeCopy = Map<String, dynamic>.from(profile);
    safeCopy.remove('accessToken');
    safeCopy.remove('refreshToken');
    safeCopy.remove('deviceTrustToken');
    safeCopy.remove('passwordHash');
    await hiveStorage.cacheData('auth_session_user', safeCopy);

    // Keep the multi-account device vault synced with the active tokens.
    try {
      final effectiveAccess =
          (accessToken != null && accessToken.isNotEmpty)
              ? accessToken
              : await secureStorage.getAccessToken();
      final effectiveRefresh =
          (refreshToken != null && refreshToken.isNotEmpty)
              ? refreshToken
              : await secureStorage.getRefreshToken();
      await ref.read(savedDeviceAccountsProvider.notifier).saveSession(
            profile: safeCopy,
            accessToken: effectiveAccess,
            refreshToken: effectiveRefresh,
            activeRole: activeRole ?? state.activeRole,
          );
    } catch (_) {}
  }

  /// Snapshots the currently active authenticated account into
  /// [DeviceAccountStore] so switching away or adding another account preserves
  /// seamless return without retyping credentials.
  Future<void> _snapshotActiveAccountSession() async {
    final currentProfile = state.userProfile;
    if (currentProfile == null ||
        (state.status != AuthStatus.authenticated &&
            state.status != AuthStatus.onboardingRequired)) {
      return;
    }
    try {
      final secureStorage = ref.read(secureStorageProvider);
      final accessToken = await secureStorage.getAccessToken();
      final refreshToken = await secureStorage.getRefreshToken();
      await ref.read(savedDeviceAccountsProvider.notifier).saveSession(
            profile: currentProfile,
            accessToken: accessToken,
            refreshToken: refreshToken,
            activeRole: state.activeRole,
          );
    } catch (_) {}
  }

  void _bumpSessionScope(String? userId, String? activeRole) {
    try {
      ref.read(authSessionScopeProvider.notifier).state =
          '${userId ?? 'anon'}:${activeRole ?? ''}:${DateTime.now().microsecondsSinceEpoch}';
    } catch (_) {}
  }

  Future<void> _clearAccountScopedCaches(HiveStorage hiveStorage) async {
    const exactKeys = <String>[
      'auth_session_user',
      'auth_role_intent',
      'auth_active_role',
      'local_created_organizations',
      'local_my_registrations',
      'local_lifecycle_notifications',
      'local_conversations_list',
      'athlete_profile_self',
      'athlete_biometrics_self',
      'tournaments_list',
      'brackets_list',
      'notifications_list',
      'my_teams',
      'blocked_users_list',
      'user_communication_preferences',
      'my_tickets_list',
      'disputes_list',
      'organizations_featured',
      OfflineQrPassCache.cacheKey,
    ];
    OfflineQrPassCache.clearMemoryCache();
    MythicSwrStore.clearGlobalMemoryCache();
    TournamentOfflineStore.clearUserSessionMemory();
    BoutCelebrationTracker.clearMemory();
    for (final key in exactKeys) {
      try {
        await hiveStorage.evictCache(key);
      } catch (_) {}
    }

    const prefixes = <String>[
      MythicSwrStore.hivePrefix,
      'admin_',
      'support_',
      'event_',
      'bracket_',
      'tournament_',
      'my_event_registrations_',
      'local_my_registrations_',
      'local_lifecycle_notifications_',
      'local_conversations_list_',
      'local_created_organizations_',
      'operator_step1_tournaments_',
      'global_released_tournaments_',
      'my_nominations_',
      'messages_',
      'sparring_invites_',
      'organization_',
      'organizations_',
      'athlete_profile_',
      'match_history_',
      'training_logs_',
    ];
    for (final prefix in prefixes) {
      try {
        await hiveStorage.evictByPrefix(prefix);
      } catch (_) {}
    }

    try {
      await hiveStorage.clearAllCaches();
    } catch (_) {}
    // Unsent offline actions stay safely persisted under their own ownerId
    // so logging out or switching accounts never silently wipes pending work.
  }

  /// Exchanges credentials for tokens and stores the session.
  ///
  /// Used by both [login] and [register] so every entry into the app runs on
  /// a real authenticated session before any protected API call.
  Future<Map<String, dynamic>> _establishSession(String email, String password) async {
    final data = await ref.read(authRepositoryProvider).login(email, password);

    if (data['mfaRequired'] == true) {
      throw Exception('Additional verification is required. Please sign in.');
    }

    final profile = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'])
        : Map<String, dynamic>.from(data);
    profile['isOnboarded'] = profile['isOnboarded'] as bool? ?? false;

    try {
      final hiveStorage = ref.read(hiveStorageProvider);
      await _clearAccountScopedCaches(hiveStorage);
    } catch (_) {}

    await _persistSession(profile, data['accessToken']?.toString(), data['refreshToken']?.toString());
    return profile;
  }

  Future<void> login(String email, String password) async {
    try {
      state = state.copyWith(errorMessage: null);
      final profile = await _establishSession(email, password);
      final onboarded = profile['isOnboarded'] as bool? ?? false;
      final verified = _extractVerifiedRoles(profile);
      final pending = _extractPendingApplications(profile);
      final hiveStorage = ref.read(hiveStorageProvider);

      // On fresh login, always default strictly to ATHLETE (unless user only has 1 verified role)
      final activeRole = _resolveActiveRoleOnLogin(verified);
      await hiveStorage.cacheData('auth_active_role', {'activeRole': activeRole});

      state = AuthState(
        status: onboarded ? AuthStatus.authenticated : AuthStatus.onboardingRequired,
        userProfile: profile,
        roleIntent: state.roleIntent,
        verifiedRoles: verified,
        pendingRoleApplications: pending,
        activeRole: activeRole,
        sessionOrigin: SessionOrigin.interactive,
      );
      _bumpSessionScope((profile['id'] ?? profile['userId'])?.toString(), activeRole);
      if (onboarded) {
        _initializeSync();
      }
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
      rethrow;
    }
  }

  /// Genuinely re-authenticates the currently locked account against the
  /// backend using the account's password.
  ///
  /// Used as the secure fallback on [BiometricLockScreen] so password recovery
  /// never bypasses authentication or silently reveals a locked session.
  Future<void> reauthenticateLockedSession(String password) async {
    final currentProfile = state.userProfile;
    final currentUserId = resolveAuthenticatedUserId(state);
    final email = (currentProfile?['email'] ??
            (currentProfile?['user'] is Map
                ? (currentProfile!['user'] as Map)['email']
                : null))
        ?.toString()
        .trim();

    if (currentUserId == null || email == null || email.isEmpty) {
      throw Exception(
        'Unable to verify account email. Please sign out and sign in again.',
      );
    }

    final data = await ref.read(authRepositoryProvider).login(email, password);
    if (data['mfaRequired'] == true) {
      throw Exception(
        'Multi-factor verification is required. Please sign out and sign in again.',
      );
    }

    final rawProfile = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'])
        : Map<String, dynamic>.from(data);
    final returnedUserId =
        (rawProfile['id'] ?? rawProfile['userId'])?.toString().trim();

    if (returnedUserId != null &&
        returnedUserId.isNotEmpty &&
        returnedUserId != currentUserId) {
      throw Exception(
        'Credentials do not match the locked account. Use Switch Account instead.',
      );
    }

    rawProfile['isOnboarded'] =
        rawProfile['isOnboarded'] as bool? ?? (currentProfile?['isOnboarded'] as bool? ?? true);

    await _persistSession(
      rawProfile,
      data['accessToken']?.toString(),
      data['refreshToken']?.toString(),
    );

    final verified = _extractVerifiedRoles(rawProfile);
    final pending = _extractPendingApplications(rawProfile);
    state = state.copyWith(
      userProfile: rawProfile,
      verifiedRoles: verified,
      pendingRoleApplications: pending,
      sessionOrigin: SessionOrigin.interactive,
      errorMessage: null,
    );
  }

  /// Verifies the active user's account password against the backend for
  /// high-stakes referee/admin confirmation fallback when biometrics fail or
  /// are unavailable.
  Future<void> verifyCurrentAccountPassword(String password) async {
    await reauthenticateLockedSession(password);
  }

  Future<void> register(String email, String password, String name, {String? username}) async {
    try {
      state = state.copyWith(errorMessage: null);
      final repo = ref.read(authRepositoryProvider);

      // 1. Create the account.
      await repo.register(email, password, name, username: username);

      // 2. Establish the real authenticated session immediately so that the
      //    protected onboarding APIs receive a valid bearer token. Without
      //    this handoff, profile submission would fail with 401.
      final profile = await _establishSession(email, password);
      final verified = _extractVerifiedRoles(profile);
      final pending = _extractPendingApplications(profile);
      final hiveStorage = ref.read(hiveStorageProvider);
      final activeRole = _resolveActiveRoleOnLogin(verified);
      await hiveStorage.cacheData('auth_active_role', {'activeRole': activeRole});

      state = AuthState(
        status: AuthStatus.onboardingRequired,
        userProfile: profile,
        roleIntent: state.roleIntent,
        verifiedRoles: verified,
        pendingRoleApplications: pending,
        activeRole: activeRole,
        sessionOrigin: SessionOrigin.interactive,
      );
      _bumpSessionScope((profile['id'] ?? profile['userId'])?.toString(), activeRole);
    } catch (e) {
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        errorMessage: e.toString(),
      );
      rethrow;
    }
  }

  /// Records what the user wants to do on ArmSphere. Purely informational —
  /// verified roles are provisioned by federation staff, never by selection.
  Future<void> setRoleIntent(String intent) async {
    try {
      final hiveStorage = ref.read(hiveStorageProvider);
      await hiveStorage.cacheData('auth_role_intent', {'intent': intent});
    } catch (_) {}
    state = state.copyWith(roleIntent: intent);
  }

  Future<void> completeOnboarding(Map<String, dynamic> onboardingData) async {
    try {
      state = state.copyWith(errorMessage: null);
      final repo = ref.read(athleteRepositoryProvider);
      final profile = await repo.submitOnboarding(onboardingData);

      final updatedUser = Map<String, dynamic>.from(state.userProfile ?? {});
      updatedUser['isOnboarded'] = true;
      updatedUser['profile'] = Map<String, dynamic>.from(profile);

      // Persist the completed onboarding state so cold starts restore it.
      await _persistSession(updatedUser, null, null);

      state = AuthState(
        status: AuthStatus.authenticated,
        userProfile: updatedUser,
        roleIntent: state.roleIntent,
        verifiedRoles: state.verifiedRoles,
        pendingRoleApplications: state.pendingRoleApplications,
        activeRole: state.activeRole,
      );
      _bumpSessionScope((updatedUser['id'] ?? updatedUser['userId'])?.toString(), state.activeRole);
      _initializeSync();
    } catch (e) {
      // Graceful offline / local fallback so the user is never permanently blocked from entering the app
      final updatedUser = Map<String, dynamic>.from(state.userProfile ?? {});
      updatedUser['isOnboarded'] = true;
      updatedUser['profile'] = Map<String, dynamic>.from(onboardingData);
      await _persistSession(updatedUser, null, null);

      state = AuthState(
        status: AuthStatus.authenticated,
        userProfile: updatedUser,
        roleIntent: state.roleIntent,
        verifiedRoles: state.verifiedRoles,
        pendingRoleApplications: state.pendingRoleApplications,
        activeRole: state.activeRole,
      );
      _bumpSessionScope((updatedUser['id'] ?? updatedUser['userId'])?.toString(), state.activeRole);
      _initializeSync();
    }
  }

  /// Reopens the 3-step onboarding wizard for users who tapped "Skip to Tour"
  /// during signup so they can create their real athlete profile record.
  void reopenOnboarding() {
    state = state.copyWith(
      status: AuthStatus.onboardingRequired,
      errorMessage: null,
    );
  }

  /// Allows the user to tour and explore the app immediately without being
  /// blocked by mandatory onboarding forms.
  Future<void> skipOnboarding() async {
    final updatedUser = Map<String, dynamic>.from(state.userProfile ?? {});
    updatedUser['isOnboarded'] = true;
    if (updatedUser['displayName'] == null || updatedUser['displayName'].toString().isEmpty) {
      updatedUser['displayName'] = updatedUser['name'] ?? 'Armwrestler';
    }
    await _persistSession(updatedUser, null, null);

    state = AuthState(
      status: AuthStatus.authenticated,
      userProfile: updatedUser,
      roleIntent: state.roleIntent ?? 'athlete',
      verifiedRoles: state.verifiedRoles,
      pendingRoleApplications: state.pendingRoleApplications,
      activeRole: state.activeRole,
    );
    _initializeSync();
  }

  Future<void> verifyMfa(String code) async {
    try {
      state = state.copyWith(errorMessage: null);
      final currentUser = state.userProfile?['user'] as Map<String, dynamic>? ?? state.userProfile ?? {};
      final userId = currentUser['id']?.toString() ?? currentUser['userId']?.toString();
      if (userId == null || userId.isEmpty) {
        throw Exception('MFA session is missing user context.');
      }

      final data = await ref.read(authRepositoryProvider).verifyMfa(code, userId: userId);
      final profile = data['user'] is Map
          ? Map<String, dynamic>.from(data['user'])
          : Map<String, dynamic>.from(currentUser);
      final onboarded = profile['isOnboarded'] as bool? ?? false;
      final verified = _extractVerifiedRoles(profile);
      final pending = _extractPendingApplications(profile);
      final hiveStorage = ref.read(hiveStorageProvider);
      final activeRole = _resolveActiveRoleOnLogin(verified);
      await hiveStorage.cacheData('auth_active_role', {'activeRole': activeRole});

      await _persistSession(profile, data['accessToken']?.toString(), data['refreshToken']?.toString());

      state = AuthState(
        status: onboarded ? AuthStatus.authenticated : AuthStatus.onboardingRequired,
        userProfile: profile,
        roleIntent: state.roleIntent,
        verifiedRoles: verified,
        pendingRoleApplications: pending,
        activeRole: activeRole,
        sessionOrigin: SessionOrigin.interactive,
      );
      _bumpSessionScope((profile['id'] ?? profile['userId'])?.toString(), activeRole);
      if (onboarded) {
        _initializeSync();
      }
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
      rethrow;
    }
  }

  bool _isLoggingOut = false;

  Future<void> logout() async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    final outgoingUserId = resolveAuthenticatedUserId(state);
    try {
      // 1. Terminate realtime listeners and periodic sync tasks
      try {
        _disposeSync();
      } catch (_) {}

      // 2. Best-effort server-side push token deregistration
      try {
        await ref.read(pushNotificationManagerProvider).deregisterCurrentDevice();
      } catch (_) {}

      // 3. Best-effort offline/differential sync cache reset
      try {
        await ref.read(differentialSyncManagerProvider).resetCache();
      } catch (_) {}

      // 4. Server-side session revocation via repository (best-effort over the wire)
      try {
        final repo = ref.read(authRepositoryProvider);
        await repo.logout();
      } catch (_) {}
    } finally {
      // 5. Unconditional local credential & session destruction:
      // Clear active session credentials individually (never deleteAll), and
      // clear transient lock runtime markers for the outgoing user while
      // keeping their per-user App Lock preference isolated to their userId.
      // Per security policy, clear the logged-out user's active session token
      // from DeviceAccountStore while preserving their lightweight saved-account
      // card on this device for quick email-prefilled sign-in.
      try {
        final secureStorage = ref.read(secureStorageProvider);
        await secureStorage.clearSession();
        if (outgoingUserId != null) {
          await secureStorage.clearAppLockRuntimeStateForUser(outgoingUserId);
          await ref
              .read(savedDeviceAccountsProvider.notifier)
              .clearSessionToken(outgoingUserId);
        }
      } catch (_) {}

      try {
        final hiveStorage = ref.read(hiveStorageProvider);
        await OfflineQrPassCache.revokeAndClear(hiveStorage);
        await _clearAccountScopedCaches(hiveStorage);
        if (outgoingUserId != null) {
          await hiveStorage.evictThemeEntitlements(outgoingUserId);
        }
      } catch (_) {}

      state = AuthState(status: AuthStatus.unauthenticated);
      _bumpSessionScope(null, null);
      _isLoggingOut = false;
    }
  }

  /// Atomically switches to a saved account on this device without forcing
  /// full credential re-entry when a valid encrypted token bundle exists.
  ///
  /// Guarantees:
  /// - Snapshots the outgoing active account first so switching back is seamless.
  /// - Purges ALL private user providers, SWR caches, Hive caches, and
  ///   [OfflineQrPassCache] before hydrating the target user.
  /// - Validates/rotates the target account's refresh token against `/auth/refresh`
  ///   when online; if expired/revoked or missing, clears the stale token and
  ///   returns [AccountSwitchOutcome.reauthRequired] with [prefillEmail].
  Future<AccountSwitchResult> switchToSavedAccount(String targetUserId) async {
    final normalizedId = targetUserId.trim();
    if (normalizedId.isEmpty) {
      return const AccountSwitchResult(
        outcome: AccountSwitchOutcome.failed,
        message: 'Invalid account selected.',
      );
    }

    final currentUserId = resolveAuthenticatedUserId(state);
    if (currentUserId != null &&
        currentUserId == normalizedId &&
        (state.status == AuthStatus.authenticated ||
            state.status == AuthStatus.onboardingRequired)) {
      return const AccountSwitchResult(
        outcome: AccountSwitchOutcome.alreadyActive,
      );
    }

    final store = ref.read(deviceAccountStoreProvider);
    final accounts = await store.loadAccounts();
    final targetMeta = accounts.cast<SavedDeviceAccount?>().firstWhere(
          (a) => a?.userId == normalizedId,
          orElse: () => null,
        );
    final bundle = await store.readAccountSession(normalizedId);

    // Snapshot outgoing account before clearing active session so User A can
    // switch right back later.
    await _snapshotActiveAccountSession();

    // Tear down outgoing listeners and purge ALL user-scoped caches & QR pass.
    try {
      _disposeSync();
    } catch (_) {}
    try {
      await ref.read(differentialSyncManagerProvider).resetCache();
    } catch (_) {}

    final secureStorage = ref.read(secureStorageProvider);
    final hiveStorage = ref.read(hiveStorageProvider);
    try {
      if (currentUserId != null) {
        await secureStorage.clearAppLockRuntimeStateForUser(currentUserId);
      }
      await secureStorage.clearSession();
    } catch (_) {}
    try {
      await OfflineQrPassCache.revokeAndClear(hiveStorage);
      await _clearAccountScopedCaches(hiveStorage);
    } catch (_) {}

    if (bundle == null || !bundle.hasUsableToken) {
      state = AuthState(status: AuthStatus.unauthenticated);
      _bumpSessionScope(null, null);
      return AccountSwitchResult(
        outcome: AccountSwitchOutcome.reauthRequired,
        prefillEmail: targetMeta?.email,
        displayName: targetMeta?.displayName,
        message: 'Please sign in to continue with this account.',
      );
    }

    String? effectiveAccess = bundle.accessToken;
    String? effectiveRefresh = bundle.refreshToken;

    // Validate/rotate refresh token with backend when present.
    if (effectiveRefresh != null && effectiveRefresh.isNotEmpty) {
      try {
        final refreshed = await ref
            .read(authRepositoryProvider)
            .refreshSessionTokens(effectiveRefresh);
        if (refreshed == null) {
          // Server explicitly rejected/expired this account's refresh token.
          await ref
              .read(savedDeviceAccountsProvider.notifier)
              .clearSessionToken(normalizedId);
          state = AuthState(status: AuthStatus.unauthenticated);
          _bumpSessionScope(null, null);
          return AccountSwitchResult(
            outcome: AccountSwitchOutcome.reauthRequired,
            prefillEmail: targetMeta?.email ??
                bundle.userProfile['email']?.toString().trim(),
            displayName: targetMeta?.displayName,
            message: 'Session expired. Please sign in again.',
          );
        }
        effectiveAccess = refreshed['accessToken'];
        effectiveRefresh = refreshed['refreshToken'];
      } catch (_) {
        // Offline / transient network error: proceed with encrypted local
        // session if we still hold a refresh token so offline access works.
      }
    }

    final profile = _normalizeProfile(Map<String, dynamic>.from(bundle.userProfile));
    if ((profile['id']?.toString().trim() ?? '').isEmpty) {
      profile['id'] = normalizedId;
    }
    if ((profile['email']?.toString().trim() ?? '').isEmpty &&
        targetMeta != null) {
      profile['email'] = targetMeta.email;
    }
    if ((profile['displayName']?.toString().trim() ?? '').isEmpty &&
        targetMeta != null) {
      profile['displayName'] = targetMeta.displayName;
    }

    final onboarded = profile['isOnboarded'] as bool? ?? true;
    final verified = _extractVerifiedRoles(profile);
    final pending = _extractPendingApplications(profile);
    final activeRole = _resolveActiveRoleOnLaunch(
      verified,
      bundle.activeRole ?? targetMeta?.role,
    );

    await hiveStorage.cacheData('auth_active_role', {'activeRole': activeRole});
    await _persistSession(
      profile,
      effectiveAccess,
      effectiveRefresh,
      activeRole: activeRole,
    );

    state = AuthState(
      status: onboarded ? AuthStatus.authenticated : AuthStatus.onboardingRequired,
      userProfile: profile,
      roleIntent: state.roleIntent,
      verifiedRoles: verified,
      pendingRoleApplications: pending,
      activeRole: activeRole,
      sessionOrigin: SessionOrigin.interactive,
    );
    _bumpSessionScope(normalizedId, activeRole);
    if (onboarded) {
      _initializeSync();
    }

    return AccountSwitchResult(
      outcome: AccountSwitchOutcome.switched,
      prefillEmail: targetMeta?.email,
      displayName: targetMeta?.displayName ?? profile['displayName']?.toString(),
    );
  }

  /// Prepares to add/sign in to another account while keeping the currently
  /// signed-in account safely saved in [DeviceAccountStore].
  Future<void> prepareAddAnotherAccount() async {
    final outgoingUserId = resolveAuthenticatedUserId(state);
    await _snapshotActiveAccountSession();
    try {
      _disposeSync();
    } catch (_) {}
    try {
      await ref.read(differentialSyncManagerProvider).resetCache();
    } catch (_) {}
    try {
      final secureStorage = ref.read(secureStorageProvider);
      await secureStorage.clearSession();
      if (outgoingUserId != null) {
        await secureStorage.clearAppLockRuntimeStateForUser(outgoingUserId);
      }
    } catch (_) {}
    try {
      final hiveStorage = ref.read(hiveStorageProvider);
      await OfflineQrPassCache.revokeAndClear(hiveStorage);
      await _clearAccountScopedCaches(hiveStorage);
    } catch (_) {}

    state = AuthState(status: AuthStatus.unauthenticated);
    _bumpSessionScope(null, null);
  }

  /// Performs a full account switch by revoking and clearing the active session
  /// so no credentials or biometric authorization carry over to the next user.
  Future<void> switchAccount() => logout();

  /// Phase 12: real in-app account deletion (DELETE /auth/me).
  /// Server deactivates + anonymizes the account and revokes every session;
  /// local session material, saved device shortcut, and per-user App Lock state
  /// are cleared unconditionally.
  Future<void> deleteAccount() async {
    final outgoingUserId = resolveAuthenticatedUserId(state);
    try {
      try {
        _disposeSync();
      } catch (_) {}

      final repo = ref.read(authRepositoryProvider);
      try {
        await repo.deleteAccount();
      } catch (_) {}
    } finally {
      try {
        final secureStorage = ref.read(secureStorageProvider);
        await secureStorage.clearSession();
        if (outgoingUserId != null) {
          await secureStorage.clearAllAppLockStateForUser(outgoingUserId);
          await ref
              .read(biometricServiceProvider)
              .clearEnrollmentBinding(userId: outgoingUserId);
          await ref
              .read(savedDeviceAccountsProvider.notifier)
              .removeAccount(outgoingUserId);
        }
      } catch (_) {}

      try {
        final hiveStorage = ref.read(hiveStorageProvider);
        await OfflineQrPassCache.revokeAndClear(hiveStorage);
        await _clearAccountScopedCaches(hiveStorage);
        if (outgoingUserId != null) {
          await hiveStorage.evictThemeEntitlements(outgoingUserId);
        }
      } catch (_) {}

      state = AuthState(status: AuthStatus.unauthenticated);
      _bumpSessionScope(null, null);
    }
  }

  /// Switches the client presentation persona to another verified role (or baseline ATHLETE).
  /// Server authorization never trusts activeRole; permissions remain server-authoritative.
  Future<void> switchActiveRole(String newRole) async {
    final normalized = newRole.trim().toUpperCase();
    final bool isEligibleAthlete = normalized == 'ATHLETE' &&
        (state.verifiedRoles.contains('ATHLETE') ||
            state.userProfile?['isOnboarded'] == true ||
            state.userProfile?['profile'] != null);

    if (!isEligibleAthlete && !state.verifiedRoles.contains(normalized)) {
      throw Exception('Role $newRole is not verified for this account.');
    }

    try {
      final hiveStorage = ref.read(hiveStorageProvider);
      await hiveStorage.cacheData('auth_active_role', {'activeRole': normalized});
      // Evict privileged admin and support cache when switching away from admin workspace
      if (!AdminPermissions.isAdminWorkspaceRole(normalized)) {
        await hiveStorage.evictByPrefix('admin_');
        await hiveStorage.evictByPrefix('support_');
      }
    } catch (_) {}

    final updatedVerified = state.verifiedRoles.contains(normalized)
        ? state.verifiedRoles
        : (isEligibleAthlete
            ? <String>['ATHLETE', ...state.verifiedRoles]
            : state.verifiedRoles);

    state = state.copyWith(
      activeRole: normalized,
      verifiedRoles: updatedVerified,
    );
    _bumpSessionScope(
      (state.userProfile?['id'] ?? state.userProfile?['userId'])?.toString(),
      normalized,
    );
  }

  /// Refreshes verified roles and pending applications from the backend.
  Future<void> refreshUserRoles() async {
    try {
      final repo = ref.read(authRepositoryProvider);
      final rolesData = await repo.getUserRoles();
      final verified = (rolesData['verifiedRoles'] as List?)
              ?.map((e) => e.toString().toUpperCase())
              .toList() ??
          state.verifiedRoles;
      final pending = (rolesData['pendingApplications'] as List?)
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          state.pendingRoleApplications;

      final hiveStorage = ref.read(hiveStorageProvider);
      final cachedRole = _readActiveRole(hiveStorage);

      // If active role is no longer verified, safely demote
      final currentActive = _resolveActiveRoleOnLaunch(
        verified,
        state.activeRole ?? cachedRole,
      );

      if (currentActive != cachedRole) {
        await hiveStorage.cacheData('auth_active_role', {'activeRole': currentActive});
      }

      // If active role was demoted from admin, clear privileged cache
      if (AdminPermissions.isAdminWorkspaceRole(state.activeRole) &&
          !AdminPermissions.isAdminWorkspaceRole(currentActive)) {
        await hiveStorage.evictByPrefix('admin_');
        await hiveStorage.evictByPrefix('support_');
      }

      state = state.copyWith(
        verifiedRoles: verified,
        pendingRoleApplications: pending,
        activeRole: currentActive,
      );
    } catch (_) {}
  }
}

/// Session scope token updated whenever the authenticated user or active role changes.
/// Watched by `keepAlive()` data providers so account/role transitions never retain stale data.
final authSessionScopeProvider = StateProvider<String>((ref) => 'default');

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier(ref);
});
