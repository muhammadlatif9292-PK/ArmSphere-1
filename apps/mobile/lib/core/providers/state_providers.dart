import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../api/repositories.dart';
import '../cache/mythic_swr_cache.dart';
import 'dependency_providers.dart';

// Repository Providers
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return AuthRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final athleteRepositoryProvider = Provider<AthleteRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return AthleteRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final matchRepositoryProvider = Provider<MatchRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return MatchRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final tournamentRepositoryProvider = Provider<TournamentRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return TournamentRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final rankingsRepositoryProvider = Provider<RankingsRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return RankingsRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final disputeRepositoryProvider = Provider<DisputeRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return DisputeRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return NotificationRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final championshipRepositoryProvider = Provider<ChampionshipRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return ChampionshipRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final messagingRepositoryProvider = Provider<MessagingRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return MessagingRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final socialRepositoryProvider = Provider<SocialRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return SocialRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final communityRepositoryProvider = Provider<CommunityRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return CommunityRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final venueRepositoryProvider = Provider<VenueRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return VenueRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final nominationRepositoryProvider = Provider<NominationRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return NominationRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final informalEventRepositoryProvider = Provider<InformalEventRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return InformalEventRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final supportRepositoryProvider = Provider<SupportRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return SupportRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final organizationRepositoryProvider = Provider<OrganizationRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return OrganizationRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

final radarRepositoryProvider = Provider<RadarRepository>((ref) {
  final dioClient = ref.watch(dioClientProvider);
  final hiveStorage = ref.watch(hiveStorageProvider);
  return RadarRepository(dioClient: dioClient, hiveStorage: hiveStorage);
});

typedef AthleteComparisonArgs = ({String athlete1Id, String athlete2Id});

class AthleteComparisonNotifier extends AutoDisposeFamilyAsyncNotifier<
    Map<String, dynamic>, AthleteComparisonArgs> {
  bool _disposed = false;

  @override
  Future<Map<String, dynamic>> build(AthleteComparisonArgs arg) async {
    _disposed = false;
    ref.keepAlive();
    ref.watch(authSessionScopeProvider);
    ref.onDispose(() {
      _disposed = true;
    });

    final scope = resolveSwrUserScope(ref);
    final store = ref.read(mythicSwrStoreProvider);
    final cacheKey = MythicSwrKeys.headToHead(arg.athlete1Id, arg.athlete2Id);

    final cached = store.readRaw(scope, cacheKey);
    if (cached != null && cached.payload is Map) {
      final cachedMap = Map<String, dynamic>.from(cached.payload as Map);
      Future<void>.microtask(() => _revalidateInBackground(scope, cacheKey));
      return cachedMap;
    }

    final repo = ref.watch(athleteRepositoryProvider);
    final fresh = await repo.compareAthletes(
      athlete1Id: arg.athlete1Id,
      athlete2Id: arg.athlete2Id,
    );
    await store.writeRaw(scope, cacheKey, fresh);
    return fresh;
  }

  Future<void> _revalidateInBackground(String scope, String cacheKey) async {
    if (_disposed) return;
    ref.read(headToHeadSwrMetaProvider.notifier).state = ref
        .read(headToHeadSwrMetaProvider)
        .copyWith(isRefreshing: true, clearError: true);
    try {
      final repo = ref.read(athleteRepositoryProvider);
      final store = ref.read(mythicSwrStoreProvider);
      final fresh = await repo.compareAthletes(
        athlete1Id: arg.athlete1Id,
        athlete2Id: arg.athlete2Id,
      );
      if (_disposed) return;
      await store.writeRaw(scope, cacheKey, fresh);
      state = AsyncValue.data(fresh);
      ref.read(headToHeadSwrMetaProvider.notifier).state = SwrSurfaceMeta(
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed) return;
      ref.read(headToHeadSwrMetaProvider.notifier).state = ref
          .read(headToHeadSwrMetaProvider)
          .copyWith(isRefreshing: false, staleError: e);
    }
  }

  /// Explicit non-destructive refresh / retry preserving cached Tale of the Tape data.
  Future<void> refresh() async {
    final scope = resolveSwrUserScope(ref);
    final cacheKey = MythicSwrKeys.headToHead(arg.athlete1Id, arg.athlete2Id);
    if (!state.hasValue) {
      ref.invalidateSelf();
      return;
    }
    await _revalidateInBackground(scope, cacheKey);
  }
}

final athleteComparisonProvider = AsyncNotifierProvider.autoDispose.family<
    AthleteComparisonNotifier,
    Map<String, dynamic>,
    AthleteComparisonArgs>(() {
  return AthleteComparisonNotifier();
});


