import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/auth_provider.dart';
import 'state_providers.dart';

/// Leaderboard filter state wired to server-side canonical filtering
/// (arm / province / weightClass / search).
final rankingsArmProvider = StateProvider<String>((ref) => 'RIGHT');
final rankingsProvinceProvider = StateProvider<String>((ref) => '');
final rankingsSearchQueryProvider = StateProvider<String>((ref) => '');
final rankingsWeightClassProvider = StateProvider<String>((ref) => 'ALL');

class RankingsNotifier
    extends AutoDisposeAsyncNotifier<List<Map<String, dynamic>>> {
  @override
  Future<List<Map<String, dynamic>>> build() async {
    ref.keepAlive();
    // Scope cached leaderboard memory to the active user/role session so
    // logout or account switch never retains stale rankings state.
    ref.watch(authSessionScopeProvider);
    final repo = ref.watch(rankingsRepositoryProvider);
    final arm = ref.watch(rankingsArmProvider);
    final province = ref.watch(rankingsProvinceProvider);
    final search = ref.watch(rankingsSearchQueryProvider);
    final weightClass = ref.watch(rankingsWeightClassProvider);
    return await repo.getLeaderboards(
      arm: arm,
      province: province.isEmpty ? null : province,
      weightClass: weightClass == 'ALL' ? null : weightClass,
      search: search.isEmpty ? null : search,
      limit: 100,
    );
  }
}

final rankingsProvider = AsyncNotifierProvider.autoDispose<RankingsNotifier,
    List<Map<String, dynamic>>>(() {
  return RankingsNotifier();
});
