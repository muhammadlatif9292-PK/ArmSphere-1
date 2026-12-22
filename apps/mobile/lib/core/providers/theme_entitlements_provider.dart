import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../api/dio_client.dart';
import '../storage/hive_storage.dart';
import '../theme/armsphere_theme_tokens.dart';
import 'dependency_providers.dart';
import 'visual_theme_provider.dart';

/// Server-authoritative cosmetic theme entitlement state for the signed-in user.
///
/// SECURITY INVARIANT:
/// - Cosmetic only: never affects rankings, verification, match eligibility,
///   QR security, moderation, or payments.
/// - Server is the sole source of truth (`GET /me/theme-entitlements`).
/// - Local cache stores only the last-valid server response keyed per `userId`
///   for offline continuity; it never fabricates grants locally.
/// - While loading or unentitled, [canRenderForgedMythic] is `false` so callers
///   fall back safely to [ArmSphereVisualTheme.classicArena].
@immutable
class ThemeEntitlementsState {
  final String? userId;
  final bool isLoading;
  final bool isLoaded;
  final bool hasForgedMythic;
  final String cohort;
  final int? founderNumber;
  final String? founderBadgeLabel;
  final bool isFromOfflineCache;
  final String? errorMessage;

  const ThemeEntitlementsState({
    this.userId,
    this.isLoading = false,
    this.isLoaded = false,
    this.hasForgedMythic = false,
    this.cohort = 'standard',
    this.founderNumber,
    this.founderBadgeLabel,
    this.isFromOfflineCache = false,
    this.errorMessage,
  });

  /// Unauthenticated / safe default state (always `classicArena` only).
  factory ThemeEntitlementsState.initial() => const ThemeEntitlementsState();

  /// Loading-state safeguard: prevents briefly rendering or selecting
  /// `forgedMythic` while server entitlements are still resolving.
  factory ThemeEntitlementsState.loading({required String userId}) =>
      ThemeEntitlementsState(
        userId: userId,
        isLoading: true,
        isLoaded: false,
        hasForgedMythic: false,
        cohort: 'standard',
      );

  /// Parses the response from `GET /me/theme-entitlements`.
  /// Accepts either `{ success: true, data: { ... } }` or the unwrapped object.
  factory ThemeEntitlementsState.fromApiPayload(
    Map<String, dynamic> payload, {
    required String userId,
    bool isFromOfflineCache = false,
  }) {
    final dynamic nested = payload['data'];
    final data = nested is Map
        ? Map<String, dynamic>.from(nested)
        : Map<String, dynamic>.from(payload);

    final rawThemes = data['entitledThemes'];
    final themeList = rawThemes is List
        ? rawThemes.map((e) => e.toString().trim()).toList()
        : const <String>[];

    final hasForged =
        data['hasForgedMythic'] == true || themeList.contains('forged_mythic');
    final rawCohort = data['cohort']?.toString().trim() ?? 'standard';
    const validCohorts = <String>{
      'founder_50',
      'launch_wave',
      'admin_grant',
      'standard',
    };
    final cohort = hasForged && validCohorts.contains(rawCohort)
        ? rawCohort
        : 'standard';

    final rawFounderNum = data['founderNumber'];
    final founderNumber = hasForged && rawFounderNum is num
        ? rawFounderNum.toInt()
        : null;

    final rawBadge = data['founderBadgeLabel']?.toString().trim();
    final founderBadgeLabel = hasForged &&
            founderNumber != null &&
            rawBadge != null &&
            rawBadge.isNotEmpty
        ? rawBadge
        : (hasForged && founderNumber != null
            ? 'Founder #${founderNumber.toString().padLeft(3, '0')}'
            : null);

    return ThemeEntitlementsState(
      userId: userId,
      isLoading: false,
      isLoaded: true,
      hasForgedMythic: hasForged,
      cohort: cohort,
      founderNumber: founderNumber,
      founderBadgeLabel: founderBadgeLabel,
      isFromOfflineCache: isFromOfflineCache,
    );
  }

  /// Convenience factory for deterministic unit/widget test fixtures.
  factory ThemeEntitlementsState.forTesting({
    String userId = 'test_user',
    bool hasForgedMythic = false,
    String cohort = 'standard',
    int? founderNumber,
    String? founderBadgeLabel,
    bool isLoading = false,
    bool isLoaded = true,
    bool isFromOfflineCache = false,
  }) =>
      ThemeEntitlementsState(
        userId: userId,
        isLoading: isLoading,
        isLoaded: isLoaded,
        hasForgedMythic: hasForgedMythic,
        cohort: hasForgedMythic ? cohort : 'standard',
        founderNumber: hasForgedMythic ? founderNumber : null,
        founderBadgeLabel: hasForgedMythic
            ? (founderBadgeLabel ??
                (founderNumber != null
                    ? 'Founder #${founderNumber.toString().padLeft(3, '0')}'
                    : null))
            : null,
        isFromOfflineCache: isFromOfflineCache,
      );

  /// Only `true` after server (or same-user offline fallback) confirms access.
  bool get canRenderForgedMythic => !isLoading && isLoaded && hasForgedMythic;

  /// Whether [theme] is permitted for the active user right now.
  bool isEntitled(ArmSphereVisualTheme theme) {
    if (theme == ArmSphereVisualTheme.classicArena) return true;
    return canRenderForgedMythic;
  }

  /// Short UI badge label describing how `forgedMythic` was unlocked.
  String? get badgeLabel {
    if (!canRenderForgedMythic) return null;
    if (founderBadgeLabel != null && founderBadgeLabel!.isNotEmpty) {
      return founderBadgeLabel;
    }
    switch (cohort) {
      case 'launch_wave':
        return 'Launch Wave';
      case 'admin_grant':
        return 'Unlocked';
      case 'founder_50':
        return founderNumber != null
            ? 'Founder #${founderNumber.toString().padLeft(3, '0')}'
            : 'Founder';
      default:
        return null;
    }
  }

  /// JSON shape saved in the per-user offline fallback cache.
  Map<String, dynamic> toCacheJson() => <String, dynamic>{
        'hasForgedMythic': hasForgedMythic,
        'entitledThemes': hasForgedMythic
            ? const <String>['classic_arena', 'forged_mythic']
            : const <String>['classic_arena'],
        'cohort': cohort,
        'founderNumber': founderNumber,
        'founderBadgeLabel': founderBadgeLabel,
      };
}

/// Callback signature allowing clean network-free test injection.
typedef ThemeEntitlementsFetcher = Future<Map<String, dynamic>> Function();

final themeEntitlementsFetcherProvider = Provider<ThemeEntitlementsFetcher>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  return () async {
    final response = await dioClient.get<dynamic>('/me/theme-entitlements');
    final body = response.data;
    if (body is Map) {
      return Map<String, dynamic>.from(body);
    }
    throw const FormatException('Invalid theme entitlements response payload.');
  };
});

class ThemeEntitlementsNotifier extends StateNotifier<ThemeEntitlementsState> {
  final Ref _ref;
  final HiveStorage _hiveStorage;
  final ThemeEntitlementsFetcher _fetcher;
  final bool _fixedMode;
  String? _activeUserId;
  int _requestGeneration = 0;
  DateTime? _lastLiveFetchAt;
  ProviderSubscription<AuthState>? _authSubscription;

  ThemeEntitlementsNotifier({
    required Ref ref,
    required HiveStorage hiveStorage,
    required ThemeEntitlementsFetcher fetcher,
  })  : _ref = ref,
        _hiveStorage = hiveStorage,
        _fetcher = fetcher,
        _fixedMode = false,
        super(ThemeEntitlementsState.initial()) {
    _authSubscription = _ref.listen<AuthState>(authProvider, (prev, next) {
      _handleAuthState(next);
    });
    _handleAuthState(_ref.read(authProvider));
  }

  /// Fixed-state constructor for deterministic widget/unit tests.
  ThemeEntitlementsNotifier.fixed({
    required Ref ref,
    required ThemeEntitlementsState initialState,
  })  : _ref = ref,
        _hiveStorage = HiveStorage(),
        _fetcher = (() async => initialState.toCacheJson()),
        _fixedMode = true,
        _activeUserId = initialState.userId,
        super(initialState);

  static String cacheKeyForUser(String userId) => userId;

  String? _extractUserId(AuthState authState) {
    if (authState.status != AuthStatus.authenticated) return null;
    final raw = authState.userProfile?['id']?.toString().trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  void _handleAuthState(AuthState authState) {
    if (_fixedMode) return;
    final nextUserId = _extractUserId(authState);

    if (nextUserId == null) {
      _activeUserId = null;
      _requestGeneration++;
      _lastLiveFetchAt = null;
      state = ThemeEntitlementsState.initial();
      return;
    }

    if (nextUserId == _activeUserId && (state.isLoading || state.isLoaded)) {
      return;
    }

    _activeUserId = nextUserId;
    _requestGeneration++;
    _lastLiveFetchAt = null;
    // Loading-state safeguard: reset immediately to classicArena fallback
    // whenever signing in or switching accounts until the server responds.
    state = ThemeEntitlementsState.loading(userId: nextUserId);
    Future.microtask(() {
      if (mounted && _activeUserId == nextUserId) {
        refresh();
      }
    });
  }

  /// Triggers a bounded same-account revalidation when the user revisits theme
  /// settings or after an offline/error state, so server-side grants take effect
  /// without requiring a sign-out.
  Future<void> revalidateIfNeeded({
    Duration minInterval = const Duration(seconds: 30),
  }) async {
    if (_fixedMode) return;
    final userId = _activeUserId;
    if (userId == null || state.isLoading) return;

    final needsRefresh = !state.isLoaded ||
        state.userId != userId ||
        state.isFromOfflineCache ||
        state.errorMessage != null ||
        _lastLiveFetchAt == null ||
        DateTime.now().difference(_lastLiveFetchAt!) >= minInterval;

    if (!needsRefresh) return;
    await refresh();
  }

  /// Refreshes theme entitlements from `GET /me/theme-entitlements`.
  Future<void> refresh() async {
    if (_fixedMode) return;
    final userId = _activeUserId;
    if (userId == null) {
      _requestGeneration++;
      _lastLiveFetchAt = null;
      state = ThemeEntitlementsState.initial();
      return;
    }

    final requestId = ++_requestGeneration;
    final isSameUserRevalidation =
        state.isLoaded && state.userId == userId;
    if (!isSameUserRevalidation) {
      state = ThemeEntitlementsState.loading(userId: userId);
    }

    try {
      final payload = await _fetcher();
      if (!mounted || _activeUserId != userId || requestId != _requestGeneration) {
        return;
      }

      final resolved = ThemeEntitlementsState.fromApiPayload(
        payload,
        userId: userId,
        isFromOfflineCache: false,
      );
      _lastLiveFetchAt = DateTime.now();
      state = resolved;

      try {
        await _hiveStorage.cacheThemeEntitlements(
          cacheKeyForUser(userId),
          resolved.toCacheJson(),
        );
      } catch (_) {
        // Offline cache write failure must never disrupt theme resolution.
      }

      if (!resolved.hasForgedMythic) {
        await _fallbackPreferenceToClassicIfNeeded();
      }
    } catch (err) {
      if (!mounted || _activeUserId != userId || requestId != _requestGeneration) {
        return;
      }

      // Only restore last-valid server response on network/offline errors,
      // and strictly for the exact same `userId`.
      final isConnectivityError = err is OfflineException ||
          (err is DioException &&
              (err.type == DioExceptionType.connectionError ||
                  err.type == DioExceptionType.connectionTimeout ||
                  err.type == DioExceptionType.receiveTimeout ||
                  err.type == DioExceptionType.sendTimeout));

      if (isConnectivityError) {
        final cached = _readCachedForUser(userId);
        if (cached != null) {
          state = cached;
          if (!cached.hasForgedMythic) {
            await _fallbackPreferenceToClassicIfNeeded();
          }
          return;
        }
      }

      // Fail closed to classicArena while unverified, but do NOT overwrite
      // the saved preference so an offline cache miss restores automatically
      // once the server verifies access.
      state = ThemeEntitlementsState(
        userId: userId,
        isLoading: false,
        isLoaded: true,
        hasForgedMythic: false,
        cohort: 'standard',
        errorMessage: err.toString(),
      );
    }
  }

  ThemeEntitlementsState? _readCachedForUser(String userId) {
    try {
      final raw = _hiveStorage.getCachedThemeEntitlements(cacheKeyForUser(userId));
      if (raw is Map) {
        return ThemeEntitlementsState.fromApiPayload(
          Map<String, dynamic>.from(raw),
          userId: userId,
          isFromOfflineCache: true,
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> _fallbackPreferenceToClassicIfNeeded() async {
    try {
      final currentPref = _ref.read(visualThemeProvider);
      if (currentPref == ArmSphereVisualTheme.forgedMythic) {
        await _ref
            .read(visualThemeProvider.notifier)
            .setTheme(ArmSphereVisualTheme.classicArena);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _authSubscription?.close();
    super.dispose();
  }
}

/// Global server-authoritative theme entitlements provider.
final themeEntitlementsProvider =
    StateNotifierProvider<ThemeEntitlementsNotifier, ThemeEntitlementsState>(
  (ref) {
    final hiveStorage = ref.watch(hiveStorageProvider);
    final fetcher = ref.watch(themeEntitlementsFetcherProvider);
    return ThemeEntitlementsNotifier(
      ref: ref,
      hiveStorage: hiveStorage,
      fetcher: fetcher,
    );
  },
);

/// Returns true when the signed-in user holds an authorized System Administrator role.
bool isSystemAdminAuth(AuthState authState) {
  if (authState.status != AuthStatus.authenticated) return false;
  final active = (authState.activeRole ?? '').trim().toUpperCase();
  final profileRole =
      (authState.userProfile?['role'] ?? authState.userProfile?['userRole'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
  if (active == 'SYSTEM_ADMIN' ||
      active == 'ADMIN' ||
      profileRole == 'SYSTEM_ADMIN' ||
      profileRole == 'ADMIN') {
    return true;
  }
  return authState.verifiedRoles.any((r) {
    final upper = r.trim().toUpperCase();
    return upper == 'SYSTEM_ADMIN' || upper == 'ADMIN';
  });
}

/// True when the active signed-in account can render and select `Forged Mythic`
/// (either via server-granted entitlement OR authorized System Administrator role).
final canRenderForgedMythicProvider = Provider<bool>((ref) {
  final entitlements = ref.watch(themeEntitlementsProvider);
  final auth = ref.watch(authProvider);
  return entitlements.canRenderForgedMythic || isSystemAdminAuth(auth);
});

/// Entitlement-enforced active theme used by `MaterialApp.router` and the picker.
///
/// Guarantees `classicArena` is always rendered while unauthenticated, while
/// entitlements are loading, or when the signed-in account lacks `forged_mythic`
/// (unless the user holds an authorized `SYSTEM_ADMIN` / `ADMIN` role).
final effectiveVisualThemeProvider = Provider<ArmSphereVisualTheme>((ref) {
  final preferred = ref.watch(visualThemeProvider);
  final unlocked = ref.watch(canRenderForgedMythicProvider);

  if (preferred == ArmSphereVisualTheme.forgedMythic && !unlocked) {
    return ArmSphereVisualTheme.classicArena;
  }
  return preferred;
});
