import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/auth_provider.dart';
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
    return DiscoverFeed(
      recentMatches: List<Map<String, dynamic>>.from(
        (map['recentCompletedMatches'] ?? map['recentMatches'] as List?) ?? const [],
      ),
      topRankings: List<Map<String, dynamic>>.from(
        (map['topAthletes'] ?? map['topRankings'] as List?) ?? const [],
      ),
      latestAnnouncements: List<Map<String, dynamic>>.from(
        (map['announcements'] ?? map['latestAnnouncements'] as List?) ?? const [],
      ),
      liveMatches: List<Map<String, dynamic>>.from(
        (map['liveMatches'] as List?) ?? const [],
      ),
      upcomingTournaments: List<Map<String, dynamic>>.from(
        (map['upcomingTournaments'] as List?) ?? const [],
      ),
    );
  }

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
  @override
  Future<DiscoverFeed> build() async {
    ref.keepAlive();
    ref.watch(authSessionScopeProvider);
    return _fetchFeed();
  }

  Future<DiscoverFeed> _fetchFeed() async {
    final matchRepo = ref.watch(matchRepositoryProvider);
    final rankingsRepo = ref.watch(rankingsRepositoryProvider);
    final messagingRepo = ref.watch(messagingRepositoryProvider);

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

  Future<void> refresh() async {
    if (!state.hasValue) {
      state = const AsyncLoading();
    }
    try {
      final fresh = await _fetchFeed();
      state = AsyncValue.data(fresh);
    } catch (e, st) {
      if (!state.hasValue) {
        state = AsyncValue.error(e, st);
      }
    }
  }
}

final discoverFeedProvider = AsyncNotifierProvider.autoDispose<DiscoverFeedNotifier, DiscoverFeed>(() {
  return DiscoverFeedNotifier();
});
