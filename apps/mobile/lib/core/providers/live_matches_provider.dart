import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../cache/mythic_swr_cache.dart';
import 'state_providers.dart';
import 'athlete_provider.dart';

// AsyncNotifier with optimistic update capabilities
class LiveMatchesNotifier extends AutoDisposeAsyncNotifier<List<Map<String, dynamic>>> {
  @override
  Future<List<Map<String, dynamic>>> build() async {
    ref.keepAlive();
    ref.watch(authSessionScopeProvider);
    // Match rows are keyed by athlete PROFILE ids (athlete_profiles.id), which
    // differ from auth user ids — resolve through the profile provider first.
    final profile = await ref.watch(athleteProfileProvider.future);
    final athleteId = profile['id']?.toString();
    if (athleteId == null || athleteId.isEmpty) return [];
    final repo = ref.watch(matchRepositoryProvider);
    return repo.getMatchHistory(athleteId);
  }

  /// Submits match with optimistic update pattern for high UI responsiveness
  Future<void> submitMatchOptimistic(Map<String, dynamic> matchPayload) async {
    final originalState = state;

    // 1. Construct temporary optimistic record
    final optimisticRecord = {
      'id': 'temp_${DateTime.now().millisecondsSinceEpoch}',
      'opponentName': matchPayload['opponentName'] ?? 'Unknown Opponent',
      'divisionName': matchPayload['divisionName'] ?? 'Middleweight',
      'score': matchPayload['score'] ?? '0-0',
      'isPendingSync': true,
      'createdAt': DateTime.now().toIso8601String(),
    };

    // 2. Optimistically update local Riverpod state immediately
    state = AsyncData([optimisticRecord, ...?state.value]);

    try {
      final repo = ref.read(matchRepositoryProvider);
      await repo.submitMatchResult(matchPayload);

      // Refresh database to overwrite with real server state
      ref.invalidateSelf();
    } catch (e) {
      // Rollback to original valid server state on total network exception,
      // then rethrow so callers can surface the real backend error.
      state = originalState;
      rethrow;
    }
  }
}

final liveMatchesProvider = AsyncNotifierProvider.autoDispose<LiveMatchesNotifier, List<Map<String, dynamic>>>(() {
  return LiveMatchesNotifier();
});

class MatchDetailNotifier
    extends AutoDisposeFamilyAsyncNotifier<Map<String, dynamic>, String> {
  bool _disposed = false;

  @override
  Future<Map<String, dynamic>> build(String arg) async {
    _disposed = false;
    ref.keepAlive();
    ref.watch(authSessionScopeProvider);
    ref.onDispose(() => _disposed = true);

    if (arg.trim().isEmpty) return <String, dynamic>{};

    final scope = resolveSwrUserScope(ref);
    final store = ref.read(mythicSwrStoreProvider);
    final cacheKey = MythicSwrKeys.matchDetail(arg);

    final cached = store.readRaw(scope, cacheKey);
    if (cached != null && cached.payload is Map) {
      final cachedMap = Map<String, dynamic>.from(cached.payload as Map);
      Future<void>.microtask(() => _revalidateInBackground(scope, cacheKey));
      return cachedMap;
    }

    final repo = ref.watch(matchRepositoryProvider);
    final fresh = await repo.getMatchById(arg);
    await store.writeRaw(scope, cacheKey, fresh);
    return fresh;
  }

  Future<void> _revalidateInBackground(
    String scope,
    String cacheKey, {
    bool forceRefresh = false,
  }) async {
    if (_disposed || arg.trim().isEmpty) return;
    ref.read(matchDetailSwrMetaProvider(arg).notifier).state = ref
        .read(matchDetailSwrMetaProvider(arg))
        .copyWith(isRefreshing: true, clearError: true);
    try {
      final repo = ref.read(matchRepositoryProvider);
      final store = ref.read(mythicSwrStoreProvider);
      final fresh = await repo.getMatchById(arg, forceRefresh: forceRefresh);
      if (_disposed) return;
      await store.writeRaw(scope, cacheKey, fresh);
      state = AsyncValue.data(fresh);
      ref.read(matchDetailSwrMetaProvider(arg).notifier).state = SwrSurfaceMeta(
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed) return;
      ref.read(matchDetailSwrMetaProvider(arg).notifier).state = ref
          .read(matchDetailSwrMetaProvider(arg))
          .copyWith(isRefreshing: false, staleError: e);
    }
  }

  /// Explicit non-destructive refresh / retry keeping cached dossier visible.
  Future<void> refresh({bool forceRefresh = true}) async {
    if (arg.trim().isEmpty) return;
    final scope = resolveSwrUserScope(ref);
    final cacheKey = MythicSwrKeys.matchDetail(arg);
    if (!state.hasValue) {
      ref.invalidateSelf();
      return;
    }
    await _revalidateInBackground(scope, cacheKey, forceRefresh: forceRefresh);
  }
}

final matchDetailProvider = AsyncNotifierProvider.autoDispose
    .family<MatchDetailNotifier, Map<String, dynamic>, String>(() {
  return MatchDetailNotifier();
});
