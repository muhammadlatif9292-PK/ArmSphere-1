import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../cache/mythic_swr_cache.dart';
import 'state_providers.dart';

class DiscoverFeed {
  final List<Map<String, dynamic>> recentMatches;
  final List<Map<String, dynamic>> topRankings;
  final List<Map<String, dynamic>> latestAnnouncements;
  final List<Map<String, dynamic>> liveMatches;
  final List<Map<String, dynamic>> upcomingTournaments;

  DiscoverFeed({
    this.recentMatches = const [],
    this.topRankings = const [],
    this.latestAnnouncements = const [],
    this.liveMatches = const [],
    this.upcomingTournaments = const [],
  });

  factory DiscoverFeed.fromMap(Map<String, dynamic> map) {
    List<Map<String, dynamic>> parseList(dynamic raw) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    return DiscoverFeed(
      recentMatches: parseList(
        map['recentCompletedMatches'] ?? map['recentMatches'],
      ),
      topRankings: parseList(
        map['topAthletes'] ?? map['topRankings'],
      ),
      latestAnnouncements: parseList(
        map['announcements'] ?? map['latestAnnouncements'],
      ),
      liveMatches: parseList(map['liveMatches']),
      upcomingTournaments: parseList(map['upcomingTournaments']),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'recentMatches': recentMatches,
        'topRankings': topRankings,
        'latestAnnouncements': latestAnnouncements,
        'liveMatches': liveMatches,
        'upcomingTournaments': upcomingTournaments,
      };

  dynamic operator [](String key) {
    switch (key) {
      case 'recentMatches':
      case 'recentCompletedMatches':
        return recentMatches;
      case 'topRankings':
      case 'topAthletes':
        return topRankings;
      case 'latestAnnouncements':
      case 'announcements':
        return latestAnnouncements;
      case 'liveMatches':
        return liveMatches;
      case 'upcomingTournaments':
        return upcomingTournaments;
      default:
        return null;
    }
  }
}

class DiscoverFeedNotifier extends AutoDisposeAsyncNotifier<DiscoverFeed> {
  bool _disposed = false;

  @override
  Future<DiscoverFeed> build() async {
    _disposed = false;
    ref.keepAlive();
    ref.watch(authSessionScopeProvider);
    ref.onDispose(() {
      _disposed = true;
    });

    final scope = resolveSwrUserScope(ref);
    final store = ref.read(mythicSwrStoreProvider);
    final cached = store.readRaw(scope, MythicSwrKeys.discoverFeed);

    if (cached != null && cached.payload is Map) {
      final cachedFeed = DiscoverFeed.fromMap(
        Map<String, dynamic>.from(cached.payload as Map),
      );
      Future<void>.microtask(() => _revalidateInBackground(scope));
      return cachedFeed;
    }

    final fresh = await _fetchFeed();
    await store.writeRaw(scope, MythicSwrKeys.discoverFeed, fresh.toMap());
    return fresh;
  }

  Future<DiscoverFeed> _fetchFeed() async {
    final matchRepo = ref.read(matchRepositoryProvider);
    final rankingsRepo = ref.read(rankingsRepositoryProvider);
    final messagingRepo = ref.read(messagingRepositoryProvider);

    final results = await Future.wait([
      matchRepo.getRecentMatches(limit: 10, offset: 0),
      rankingsRepo.getLeaderboards(),
      messagingRepo.getAnnouncements(limit: 3),
    ]);

    final recentMatches = List<Map<String, dynamic>>.from(results[0]);
    final allRankings = List<Map<String, dynamic>>.from(results[1]);
    final topRankings = allRankings.take(5).toList();
    final latestAnnouncements = List<Map<String, dynamic>>.from(results[2]);

    return DiscoverFeed(
      recentMatches: recentMatches,
      topRankings: topRankings,
      latestAnnouncements: latestAnnouncements,
    );
  }

  Future<void> _revalidateInBackground(String scope) async {
    if (_disposed) return;
    ref.read(discoverSwrMetaProvider.notifier).state = ref
        .read(discoverSwrMetaProvider)
        .copyWith(isRefreshing: true, clearError: true);
    try {
      final fresh = await _fetchFeed();
      if (_disposed) return;
      final store = ref.read(mythicSwrStoreProvider);
      await store.writeRaw(scope, MythicSwrKeys.discoverFeed, fresh.toMap());
      state = AsyncValue.data(fresh);
      ref.read(discoverSwrMetaProvider.notifier).state = SwrSurfaceMeta(
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed) return;
      // Non-destructive error: retain cached feed and expose retry action.
      ref.read(discoverSwrMetaProvider.notifier).state = ref
          .read(discoverSwrMetaProvider)
          .copyWith(isRefreshing: false, staleError: e);
    }
  }

  Future<void> refresh() async {
    final scope = resolveSwrUserScope(ref);
    if (!state.hasValue) {
      state = const AsyncLoading();
      try {
        final fresh = await _fetchFeed();
        if (_disposed) return;
        final store = ref.read(mythicSwrStoreProvider);
        await store.writeRaw(scope, MythicSwrKeys.discoverFeed, fresh.toMap());
        state = AsyncValue.data(fresh);
        ref.read(discoverSwrMetaProvider.notifier).state = SwrSurfaceMeta(
          isRefreshing: false,
          lastUpdatedAt: DateTime.now(),
        );
      } catch (e, st) {
        if (!_disposed) {
          state = AsyncValue.error(e, st);
        }
      }
      return;
    }

    await _revalidateInBackground(scope);
  }
}

final discoverFeedProvider =
    AsyncNotifierProvider.autoDispose<DiscoverFeedNotifier, DiscoverFeed>(() {
  return DiscoverFeedNotifier();
});
