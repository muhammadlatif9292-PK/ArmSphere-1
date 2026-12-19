import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../cache/mythic_swr_cache.dart';
import 'state_providers.dart';

/// Leaderboard filter state wired to server-side canonical filtering
/// (arm / rankingScope / province / weightClass / search).
final rankingsArmProvider = StateProvider<String>((ref) => 'RIGHT');
final rankingsScopeProvider = StateProvider<String>((ref) => 'official');
final rankingsProvinceProvider = StateProvider<String>((ref) => '');
final rankingsSearchQueryProvider = StateProvider<String>((ref) => '');
final rankingsWeightClassProvider = StateProvider<String>((ref) => 'ALL');

class RankingsNotifier
    extends AutoDisposeAsyncNotifier<List<Map<String, dynamic>>> {
  bool _disposed = false;
  int _generation = 0;
  final Map<String, List<Map<String, dynamic>>> _memoryByQuery =
      <String, List<Map<String, dynamic>>>{};

  @override
  Future<List<Map<String, dynamic>>> build() async {
    _disposed = false;
    final currentGen = ++_generation;
    ref.keepAlive();
    // Scope cached leaderboard memory to the active user/role session so
    // logout or account switch never retains stale rankings state.
    ref.watch(authSessionScopeProvider);
    ref.onDispose(() {
      _disposed = true;
      _memoryByQuery.clear();
    });

    final arm = ref.watch(rankingsArmProvider);
    final rankingScope = ref.watch(rankingsScopeProvider);
    final province = ref.watch(rankingsProvinceProvider);
    final search = ref.watch(rankingsSearchQueryProvider);
    final weightClass = ref.watch(rankingsWeightClassProvider);
    final scope = resolveSwrUserScope(ref);
    final store = ref.read(mythicSwrStoreProvider);
    final cacheKey = MythicSwrKeys.leaderboard(
      arm: arm,
      rankingScope: rankingScope,
      province: province,
      weightClass: weightClass,
      search: search,
    );
    final memoryKey = '$scope::$cacheKey';

    // Independent Right/Left arm & Official/All scope cache lookup: switching
    // filters renders previously cached rankings immediately without flashing.
    final cached = store.readRaw(scope, cacheKey);
    final List<Map<String, dynamic>>? cachedList =
        (cached != null && cached.payload is List)
            ? (cached.payload as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : _memoryByQuery[memoryKey]
                ?.map((e) => Map<String, dynamic>.from(e))
                .toList();

    if (cachedList != null) {
      _memoryByQuery[memoryKey] = cachedList;
      Future<void>.microtask(
        () => _revalidateInBackground(
          generation: currentGen,
          scope: scope,
          cacheKey: cacheKey,
          arm: arm,
          rankingScope: rankingScope,
          province: province,
          weightClass: weightClass,
          search: search,
        ),
      );
      return cachedList;
    }

    final fresh = await _fetchRankings(
      arm: arm,
      rankingScope: rankingScope,
      province: province,
      weightClass: weightClass,
      search: search,
    );
    _memoryByQuery[memoryKey] = fresh;
    await store.writeRaw(scope, cacheKey, fresh);
    return fresh;
  }

  Future<List<Map<String, dynamic>>> _fetchRankings({
    required String arm,
    required String rankingScope,
    required String province,
    required String weightClass,
    required String search,
  }) async {
    final repo = ref.read(rankingsRepositoryProvider);
    return repo.getLeaderboards(
      arm: arm,
      rankingScope: rankingScope,
      province: province.isEmpty ? null : province,
      weightClass: weightClass == 'ALL' ? null : weightClass,
      search: search.isEmpty ? null : search,
      limit: 100,
    );
  }

  Future<void> _revalidateInBackground({
    required int generation,
    required String scope,
    required String cacheKey,
    required String arm,
    required String rankingScope,
    required String province,
    required String weightClass,
    required String search,
  }) async {
    if (_disposed || generation != _generation) return;
    ref.read(leaderboardSwrMetaProvider.notifier).state = ref
        .read(leaderboardSwrMetaProvider)
        .copyWith(isRefreshing: true, clearError: true);
    try {
      final fresh = await _fetchRankings(
        arm: arm,
        rankingScope: rankingScope,
        province: province,
        weightClass: weightClass,
        search: search,
      );
      if (_disposed || generation != _generation) return;
      _memoryByQuery['$scope::$cacheKey'] = fresh;
      final store = ref.read(mythicSwrStoreProvider);
      await store.writeRaw(scope, cacheKey, fresh);
      state = AsyncValue.data(fresh);
      ref.read(leaderboardSwrMetaProvider.notifier).state = SwrSurfaceMeta(
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed || generation != _generation) return;
      ref.read(leaderboardSwrMetaProvider.notifier).state = ref
          .read(leaderboardSwrMetaProvider)
          .copyWith(isRefreshing: false, staleError: e);
    }
  }

  /// Explicit non-destructive refresh / retry preserving cached rankings rows.
  Future<void> refresh() async {
    final arm = ref.read(rankingsArmProvider);
    final rankingScope = ref.read(rankingsScopeProvider);
    final province = ref.read(rankingsProvinceProvider);
    final search = ref.read(rankingsSearchQueryProvider);
    final weightClass = ref.read(rankingsWeightClassProvider);
    final scope = resolveSwrUserScope(ref);
    final cacheKey = MythicSwrKeys.leaderboard(
      arm: arm,
      rankingScope: rankingScope,
      province: province,
      weightClass: weightClass,
      search: search,
    );

    if (!state.hasValue) {
      ref.invalidateSelf();
      return;
    }

    await _revalidateInBackground(
      generation: _generation,
      scope: scope,
      cacheKey: cacheKey,
      arm: arm,
      rankingScope: rankingScope,
      province: province,
      weightClass: weightClass,
      search: search,
    );
  }
}

final rankingsProvider = AsyncNotifierProvider.autoDispose<RankingsNotifier,
    List<Map<String, dynamic>>>(() {
  return RankingsNotifier();
});
