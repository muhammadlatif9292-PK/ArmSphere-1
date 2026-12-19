import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../storage/hive_storage.dart';
import '../providers/dependency_providers.dart';
import '../../features/auth/providers/auth_provider.dart';

/// Lifecycle states for Cache-First / Stale-While-Revalidate (SWR) surfaces.
enum SwrStatus {
  /// No usable cached data exists yet; show initial empty-state shimmer.
  initialLoading,

  /// Usable data is displayed from cache or fresh fetch without active network sync.
  cached,

  /// Usable cached data is displayed while a non-blocking background refresh runs.
  refreshing,

  /// A fetch or refresh failed; if [SwrState.data] is non-null, cached data is retained.
  error,
}

/// Immutable SWR snapshot for a cached surface.
@immutable
class SwrState<T> {
  final T? data;
  final SwrStatus status;
  final Object? error;
  final DateTime? updatedAt;
  final String userScope;

  const SwrState({
    this.data,
    this.status = SwrStatus.initialLoading,
    this.error,
    this.updatedAt,
    this.userScope = 'anon',
  });

  factory SwrState.initialLoading({String userScope = 'anon'}) => SwrState<T>(
        status: SwrStatus.initialLoading,
        userScope: userScope,
      );

  factory SwrState.cached(
    T data, {
    required String userScope,
    DateTime? updatedAt,
  }) =>
      SwrState<T>(
        data: data,
        status: SwrStatus.cached,
        updatedAt: updatedAt ?? DateTime.now(),
        userScope: userScope,
      );

  bool get hasData => data != null;

  /// True ONLY when no usable cache exists and an initial load is in flight.
  bool get showInitialShimmer => !hasData && status == SwrStatus.initialLoading;

  /// True when displaying cached data while silently refreshing in the background.
  bool get isRefreshingInBackground =>
      hasData && status == SwrStatus.refreshing;

  /// True when a refresh failed while retaining previously cached data.
  bool get hasNonDestructiveError => hasData && error != null;

  /// True when a load failed and there is no cached fallback to display.
  bool get hasFatalError => !hasData && error != null;

  SwrState<T> copyWith({
    T? data,
    SwrStatus? status,
    Object? error,
    bool clearError = false,
    DateTime? updatedAt,
    String? userScope,
  }) {
    return SwrState<T>(
      data: data ?? this.data,
      status: status ?? this.status,
      error: clearError ? null : (error ?? this.error),
      updatedAt: updatedAt ?? this.updatedAt,
      userScope: userScope ?? this.userScope,
    );
  }
}

/// Lightweight metadata exposed alongside Riverpod `AsyncNotifier` providers so
/// screens can render a subtle stale-refresh bar or non-destructive error banner
/// with explicit retry while preserving cached data.
@immutable
class SwrSurfaceMeta {
  final bool isRefreshing;
  final Object? staleError;
  final DateTime? lastUpdatedAt;

  const SwrSurfaceMeta({
    this.isRefreshing = false,
    this.staleError,
    this.lastUpdatedAt,
  });

  bool get hasStaleError => staleError != null;

  SwrSurfaceMeta copyWith({
    bool? isRefreshing,
    Object? staleError,
    bool clearError = false,
    DateTime? lastUpdatedAt,
  }) {
    return SwrSurfaceMeta(
      isRefreshing: isRefreshing ?? this.isRefreshing,
      staleError: clearError ? null : (staleError ?? this.staleError),
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
    );
  }
}

/// Stored cache envelope with timestamp and owning user scope.
class SwrCacheRecord {
  final dynamic payload;
  final DateTime updatedAt;
  final String userScope;

  const SwrCacheRecord({
    required this.payload,
    required this.updatedAt,
    required this.userScope,
  });
}

/// Canonical Cache-First / SWR Store scoped strictly by authenticated user.
///
/// Guarantees:
/// - Strict user isolation: every key is namespaced by `userScope` (`userId`),
///   preventing cross-account leakage of private athlete data or credentials.
/// - Immediate synchronous memory reads for instant revisits and arm switches
///   (e.g., Leaderboard Right vs Left arm cached independently).
/// - Optional Hive persistence for warm restarts with automatic logout purge.
class MythicSwrStore {
  static const String hivePrefix = 'mythic_swr::';

  static final Map<String, SwrCacheRecord> _sharedMemoryCache =
      <String, SwrCacheRecord>{};

  final HiveStorage? _hiveStorage;
  final Map<String, SwrCacheRecord> _memoryCache;

  MythicSwrStore({
    HiveStorage? hiveStorage,
    Map<String, SwrCacheRecord>? memoryBacking,
  })  : _hiveStorage = hiveStorage,
        _memoryCache = memoryBacking ?? _sharedMemoryCache;

  /// Clears the process-wide in-memory SWR cache (invoked on logout/account switch).
  static void clearGlobalMemoryCache() {
    _sharedMemoryCache.clear();
  }

  static String normalizeScope(String? rawUserId) {
    final trimmed = rawUserId?.trim() ?? '';
    return trimmed.isEmpty ? 'anon' : trimmed;
  }

  static String scopedKey(String userScope, String cacheKey) {
    final scope = normalizeScope(userScope);
    return '$hivePrefix$scope::$cacheKey';
  }

  /// Reads a cached record for [userScope] and [cacheKey], returning `null` if
  /// missing, expired beyond [maxAge], or owned by another user.
  SwrCacheRecord? readRaw(
    String userScope,
    String cacheKey, {
    Duration? maxAge,
  }) {
    final scope = normalizeScope(userScope);
    final key = scopedKey(scope, cacheKey);

    final mem = _memoryCache[key];
    if (mem != null) {
      if (mem.userScope != scope) return null;
      if (maxAge != null && DateTime.now().difference(mem.updatedAt) > maxAge) {
        return null;
      }
      return mem;
    }

    final hive = _hiveStorage;
    if (hive != null) {
      try {
        final raw = hive.getCachedData(key);
        if (raw is Map) {
          final storedScope = raw['userScope']?.toString();
          if (storedScope != scope) return null;
          final tsMs = (raw['updatedAtMs'] as num?)?.toInt();
          final updatedAt = tsMs != null
              ? DateTime.fromMillisecondsSinceEpoch(tsMs)
              : DateTime.now();
          if (maxAge != null && DateTime.now().difference(updatedAt) > maxAge) {
            return null;
          }
          final record = SwrCacheRecord(
            payload: raw['payload'],
            updatedAt: updatedAt,
            userScope: scope,
          );
          _memoryCache[key] = record;
          return record;
        }
      } catch (_) {}
    }

    return null;
  }

  /// Writes a scoped payload into memory and (if available) Hive persistence.
  Future<void> writeRaw(
    String userScope,
    String cacheKey,
    dynamic payload, {
    DateTime? updatedAt,
  }) async {
    final scope = normalizeScope(userScope);
    final key = scopedKey(scope, cacheKey);
    final now = updatedAt ?? DateTime.now();

    _memoryCache[key] = SwrCacheRecord(
      payload: payload,
      updatedAt: now,
      userScope: scope,
    );

    final hive = _hiveStorage;
    if (hive != null) {
      try {
        await hive.cacheData(key, <String, dynamic>{
          'userScope': scope,
          'updatedAtMs': now.millisecondsSinceEpoch,
          'payload': payload,
        });
      } catch (_) {}
    }
  }

  /// Invalidates a single key for [userScope].
  Future<void> invalidateKey(String userScope, String cacheKey) async {
    final scope = normalizeScope(userScope);
    final key = scopedKey(scope, cacheKey);
    _memoryCache.remove(key);
    try {
      await _hiveStorage?.evictCache(key);
    } catch (_) {}
  }

  /// Invalidates all keys matching [keyPrefix] for [userScope].
  Future<void> invalidatePrefix(String userScope, String keyPrefix) async {
    final scope = normalizeScope(userScope);
    final fullPrefix = '$hivePrefix$scope::$keyPrefix';
    _memoryCache.removeWhere((k, _) => k.startsWith(fullPrefix));
    try {
      await _hiveStorage?.evictByPrefix(fullPrefix);
    } catch (_) {}
  }

  /// Evicts all cached entries belonging to [userScope].
  Future<void> clearUser(String userScope) async {
    final scope = normalizeScope(userScope);
    final fullPrefix = '$hivePrefix$scope::';
    _memoryCache.removeWhere((k, _) => k.startsWith(fullPrefix));
    try {
      await _hiveStorage?.evictByPrefix(fullPrefix);
    } catch (_) {}
  }

  /// Evicts all SWR entries across every scope (used on logout / account switch).
  Future<void> clearAll() async {
    _memoryCache.clear();
    try {
      await _hiveStorage?.evictByPrefix(hivePrefix);
    } catch (_) {}
  }
}

/// Standalone, testable Cache-First / SWR controller implementing the full
/// lifecycle:
/// - Empty initial shimmer -> fresh cached state
/// - Immediate cache-first render on revisit -> background refresh preserving data
/// - Non-destructive error retaining cached data -> explicit retry -> fresh data
/// - User isolation & invalidation
class MythicSwrController<T> extends ChangeNotifier {
  final MythicSwrStore store;
  final String userScope;
  final String cacheKey;
  final Future<T> Function() fetcher;
  final T Function(dynamic raw)? decoder;
  final dynamic Function(T value)? encoder;

  SwrState<T> _state;
  bool _inFlight = false;

  MythicSwrController({
    required this.store,
    required String userScope,
    required this.cacheKey,
    required this.fetcher,
    this.decoder,
    this.encoder,
  })  : userScope = MythicSwrStore.normalizeScope(userScope),
        _state = SwrState<T>.initialLoading(
          userScope: MythicSwrStore.normalizeScope(userScope),
        ) {
    _hydrateFromCache();
  }

  SwrState<T> get state => _state;

  void _hydrateFromCache() {
    final existing = store.readRaw(userScope, cacheKey);
    if (existing == null) return;
    try {
      final T value = decoder != null
          ? decoder!(existing.payload)
          : existing.payload as T;
      _state = SwrState<T>.cached(
        value,
        userScope: userScope,
        updatedAt: existing.updatedAt,
      );
    } catch (_) {}
  }

  /// Loads data with cache-first semantics:
  /// - If usable cache exists, emits [SwrStatus.refreshing] immediately while
  ///   keeping cached [SwrState.data] visible.
  /// - If no cache exists, emits [SwrStatus.initialLoading].
  /// - On error, retains cached data when available (non-destructive error).
  Future<void> load({bool forceRefresh = false}) async {
    if (_inFlight) return;
    _inFlight = true;

    if (!_state.hasData) {
      _hydrateFromCache();
    }

    if (_state.hasData) {
      _state = _state.copyWith(
        status: SwrStatus.refreshing,
        clearError: true,
      );
    } else {
      _state = SwrState<T>.initialLoading(userScope: userScope);
    }
    notifyListeners();

    try {
      final fresh = await fetcher();
      final now = DateTime.now();
      final encoded = encoder != null ? encoder!(fresh) : fresh;
      await store.writeRaw(userScope, cacheKey, encoded, updatedAt: now);
      _state = SwrState<T>.cached(
        fresh,
        userScope: userScope,
        updatedAt: now,
      );
    } catch (e) {
      if (_state.hasData) {
        // Non-destructive error: retain cached data and expose error for retry banner.
        _state = _state.copyWith(
          status: SwrStatus.error,
          error: e,
        );
      } else {
        _state = SwrState<T>(
          status: SwrStatus.error,
          error: e,
          userScope: userScope,
        );
      }
    } finally {
      _inFlight = false;
      notifyListeners();
    }
  }

  /// Explicit retry action preserving any cached data while re-fetching.
  Future<void> retry() => load(forceRefresh: true);

  /// Invalidates this entry from the scoped store and clears local cache state.
  Future<void> invalidate() async {
    await store.invalidateKey(userScope, cacheKey);
  }
}

/// Canonical cache keys and prefixes for the five slow athlete surfaces.
class MythicSwrKeys {
  const MythicSwrKeys._();

  static String arenaProfile(String athleteId) => 'arena_profile::$athleteId';
  static const String arenaProfilePrefix = 'arena_profile::';

  static const String discoverFeed = 'discover_feed';

  /// Independently caches Right/Left arm and official/all-scope leaderboards plus active filters.
  static String leaderboard({
    required String arm,
    String rankingScope = 'official',
    String province = '',
    String weightClass = 'ALL',
    String search = '',
  }) {
    final normArm = arm.trim().toUpperCase() == 'LEFT' ? 'LEFT' : 'RIGHT';
    final normScope =
        rankingScope.trim().toLowerCase() == 'all' ? 'all' : 'official';
    final normProv = province.trim().toLowerCase();
    final normWc = weightClass.trim().toUpperCase();
    final normSearch = search.trim().toLowerCase();
    return 'leaderboard::$normArm::$normScope::$normProv::$normWc::$normSearch';
  }

  static const String leaderboardPrefix = 'leaderboard::';

  static String headToHead(String athlete1Id, String athlete2Id) =>
      'h2h::$athlete1Id::$athlete2Id';
  static const String headToHeadPrefix = 'h2h::';

  static String matchDetail(String matchId) => 'match_detail::$matchId';
  static const String matchDetailPrefix = 'match_detail::';

  static const String inboxConversations = 'inbox_conversations';

  static String inboxThread(String conversationId) =>
      'inbox_thread::$conversationId';
  static const String inboxThreadPrefix = 'inbox_thread::';

  static const String competitionsList = 'competitions_list';
}

/// Shared Riverpod provider for the Hive-backed [MythicSwrStore].
final mythicSwrStoreProvider = Provider<MythicSwrStore>((ref) {
  HiveStorage? hive;
  try {
    hive = ref.watch(hiveStorageProvider);
  } catch (_) {}
  return MythicSwrStore(hiveStorage: hive);
});

/// Resolves the active user's strict cache scope (`userId` or `'anon'`).
String resolveSwrUserScope(Ref ref) {
  try {
    final auth = ref.watch(authProvider);
    final profile = auth.userProfile;
    final rawId = (profile?['id'] ?? profile?['userId'])?.toString().trim();
    if (rawId != null && rawId.isNotEmpty) {
      return rawId;
    }
  } catch (_) {}
  return 'anon';
}

/// Per-surface background refresh / non-destructive error metadata providers.
final arenaSwrMetaProvider =
    StateProvider<SwrSurfaceMeta>((ref) => const SwrSurfaceMeta());
final discoverSwrMetaProvider =
    StateProvider<SwrSurfaceMeta>((ref) => const SwrSurfaceMeta());
final leaderboardSwrMetaProvider =
    StateProvider<SwrSurfaceMeta>((ref) => const SwrSurfaceMeta());
final headToHeadSwrMetaProvider =
    StateProvider<SwrSurfaceMeta>((ref) => const SwrSurfaceMeta());
final matchDetailSwrMetaProvider = StateProvider.autoDispose
    .family<SwrSurfaceMeta, String>((ref, matchId) => const SwrSurfaceMeta());
final inboxSwrMetaProvider =
    StateProvider<SwrSurfaceMeta>((ref) => const SwrSurfaceMeta());
final chatThreadSwrMetaProvider = StateProvider.autoDispose
    .family<SwrSurfaceMeta, String>(
        (ref, conversationId) => const SwrSurfaceMeta());
final competitionsSwrMetaProvider =
    StateProvider<SwrSurfaceMeta>((ref) => const SwrSurfaceMeta());

/// Centralized mutation invalidation helpers for registration, PR saves,
/// profile/biometrics updates, and match/notification updates.
class MythicSwrInvalidation {
  const MythicSwrInvalidation._();

  static Future<void> afterRegistrationChange(Ref ref) async {
    final store = ref.read(mythicSwrStoreProvider);
    final scope = resolveSwrUserScope(ref);
    await store.invalidatePrefix(scope, MythicSwrKeys.arenaProfilePrefix);
    await store.invalidateKey(scope, MythicSwrKeys.discoverFeed);
    await store.invalidateKey(scope, MythicSwrKeys.competitionsList);
  }

  static Future<void> afterProfileOrBiometricsUpdate(Ref ref) async {
    final store = ref.read(mythicSwrStoreProvider);
    final scope = resolveSwrUserScope(ref);
    await store.invalidatePrefix(scope, MythicSwrKeys.arenaProfilePrefix);
    await store.invalidatePrefix(scope, MythicSwrKeys.leaderboardPrefix);
    await store.invalidatePrefix(scope, MythicSwrKeys.headToHeadPrefix);
  }

  static Future<void> afterPrSaved(WidgetRef ref) async {
    final store = ref.read(mythicSwrStoreProvider);
    final auth = ref.read(authProvider);
    final rawId =
        (auth.userProfile?['id'] ?? auth.userProfile?['userId'])?.toString();
    final scope = MythicSwrStore.normalizeScope(rawId);
    await store.invalidatePrefix(scope, MythicSwrKeys.arenaProfilePrefix);
  }

  static Future<void> afterMatchOrNotificationUpdate(Ref ref) async {
    final store = ref.read(mythicSwrStoreProvider);
    final scope = resolveSwrUserScope(ref);
    await store.invalidatePrefix(scope, MythicSwrKeys.arenaProfilePrefix);
    await store.invalidateKey(scope, MythicSwrKeys.discoverFeed);
    await store.invalidatePrefix(scope, MythicSwrKeys.leaderboardPrefix);
    await store.invalidatePrefix(scope, MythicSwrKeys.headToHeadPrefix);
    await store.invalidatePrefix(scope, MythicSwrKeys.matchDetailPrefix);
    await store.invalidateKey(scope, MythicSwrKeys.inboxConversations);
    await store.invalidatePrefix(scope, MythicSwrKeys.inboxThreadPrefix);
    await store.invalidateKey(scope, MythicSwrKeys.competitionsList);
  }
}
