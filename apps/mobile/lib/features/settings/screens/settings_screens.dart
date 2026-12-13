import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/providers/social_provider.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../../core/theme/app_theme.dart';

/// Blocked Users Screen
class BlockedUsersScreen extends ConsumerWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blockedAsync = ref.watch(blockedUsersProvider);
    final tokens = ArmSphereThemeTokens.of(context);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stagePassportVault9x16,
      enableEmberVignette: true,
      extendBodyBehindAppBar: true,
      topScrimOpacity: tokens.isForgedMythic ? 0.50 : 0.40,
      midScrimOpacity: tokens.isForgedMythic ? 0.78 : 0.70,
      bottomScrimOpacity: 0.94,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Blocked Users',
        actions: [CrystalHomeButton()],
      ),
      body: RefreshIndicator(
        color: tokens.primaryAccent,
        backgroundColor: tokens.cardSurface,
        onRefresh: () async => ref.invalidate(blockedUsersProvider),
        child: blockedAsync.when(
          loading: () => const CrystalScreenLoadingView(
            itemCount: 4,
            cardHeight: 74,
          ),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(AppTheme.space20),
            children: [
              const SizedBox(height: 80),
              Icon(Icons.error_outline, size: 48, color: tokens.combatCrimson),
              const SizedBox(height: 12),
              Text(
                'Could not load blocked users',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 16),
              Center(
                child: ElevatedButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    ref.invalidate(blockedUsersProvider);
                  },
                  child: const Text('Retry'),
                ),
              ),
            ],
          ),
          data: (blocked) {
            if (blocked.isEmpty) {
              return ListView(
                children: const [
                  SizedBox(height: 120),
                  AppEmptyState(
                    icon: Icons.block_outlined,
                    title: 'No blocked users',
                    subtitle: 'People you block will no longer be able to message you or view your private activity.',
                  ),
                ],
              );
            }
            return ListView.separated(
              padding: EdgeInsets.fromLTRB(
                AppTheme.space16,
                MediaQuery.paddingOf(context).top + kToolbarHeight + AppTheme.space16,
                AppTheme.space16,
                MainShellScope.bottomClearance(context, additionalPadding: 24),
              ),
              itemCount: blocked.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space10),
              itemBuilder: (context, index) {
                final user = blocked[index];
                final name = user['displayName']?.toString() ?? 'User';
                final location = [
                  user['city']?.toString(),
                  user['province']?.toString(),
                ].where((v) => v != null && v.isNotEmpty).join(', ');
                final id = user['id']?.toString() ?? '';

                return RepaintBoundary(
                  child: ElevatedActionCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTheme.space16,
                      vertical: AppTheme.space12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: tokens.combatCrimson.withValues(alpha: 0.5),
                              width: 1.0,
                            ),
                          ),
                          child: Icon(
                            Icons.block,
                            size: 20,
                            color: tokens.combatCrimson,
                          ),
                        ),
                        const SizedBox(width: AppTheme.space14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              StaticSafeNameText(
                                name,
                                maxLines: 2,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              const SizedBox(height: AppTheme.space4),
                              Text(
                                location.isEmpty ? 'Blocked User' : location,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTheme.space8),
                        OutlinedButton(
                          onPressed: id.isEmpty
                              ? null
                              : () {
                                  HapticFeedback.lightImpact();
                                  ref.read(blockedUsersProvider.notifier).unblockUser(id);
                                },
                          child: const Text('Unblock', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// My Tickets Screen
class MyTicketsScreen extends ConsumerWidget {
  const MyTicketsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticketsAsync = ref.watch(myTicketsProvider);
    final tokens = ArmSphereThemeTokens.of(context);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stagePassportVault9x16,
      enableEmberVignette: true,
      extendBodyBehindAppBar: true,
      topScrimOpacity: tokens.isForgedMythic ? 0.50 : 0.40,
      midScrimOpacity: tokens.isForgedMythic ? 0.78 : 0.70,
      bottomScrimOpacity: 0.94,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'My Tickets & Passes',
        actions: [CrystalHomeButton()],
      ),
      body: RefreshIndicator(
        color: tokens.primaryAccent,
        backgroundColor: tokens.cardSurface,
        onRefresh: () async => ref.invalidate(myTicketsProvider),
        child: ticketsAsync.when(
          loading: () => const CrystalScreenLoadingView(
            itemCount: 3,
            cardHeight: 132,
          ),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(AppTheme.space20),
            children: [
              const SizedBox(height: 80),
              Icon(Icons.error_outline, size: 48, color: tokens.combatCrimson),
              const SizedBox(height: 12),
              Text(
                'Could not load tickets',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 16),
              Center(
                child: ElevatedButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    ref.invalidate(myTicketsProvider);
                  },
                  child: const Text('Retry'),
                ),
              ),
            ],
          ),
          data: (tickets) {
            if (tickets.isEmpty) {
              return ListView(
                children: const [
                  SizedBox(height: 120),
                  AppEmptyState(
                    icon: Icons.confirmation_number_outlined,
                    title: 'No purchased tickets',
                    subtitle: 'Passes and registration tickets you purchase for tournaments and seminars will appear here.',
                  ),
                ],
              );
            }
            return ListView.separated(
              padding: EdgeInsets.fromLTRB(
                AppTheme.space16,
                MediaQuery.paddingOf(context).top + kToolbarHeight + AppTheme.space16,
                AppTheme.space16,
                MainShellScope.bottomClearance(context, additionalPadding: 24),
              ),
              itemCount: tickets.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppTheme.space12),
              itemBuilder: (context, index) {
                final ticket = tickets[index];
                final event = ticket['event'] as Map<String, dynamic>?;
                final tier = ticket['ticketType'] as Map<String, dynamic>?;
                final eventName = event?['name']?.toString() ?? 'Official ArmSphere Event';
                final accessSpec = tier?['name']?.toString() ?? 'GENERAL PASS';
                final startDate = event?['startDate']?.toString() ?? '';
                final location = [
                  event?['city']?.toString(),
                  event?['province']?.toString(),
                ].where((v) => v != null && v.isNotEmpty).join(', ');

                return RepaintBoundary(
                  child: ElevatedActionCard(
                    padding: const EdgeInsets.all(AppTheme.space16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(AppTheme.space8),
                                    decoration: BoxDecoration(
                                      color: Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: tokens.primaryAccent.withValues(alpha: 0.45),
                                        width: 1.0,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.confirmation_number,
                                      size: 20,
                                      color: tokens.primaryAccent,
                                    ),
                                  ),
                                  const SizedBox(width: AppTheme.space10),
                                  Flexible(
                                    child: Text(
                                      'OFFICIAL PASS',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: tokens.primaryAccent,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppTheme.space8),
                            Flexible(
                              child: StatusChip(
                                label: accessSpec.toUpperCase(),
                                type: StatusType.info,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppTheme.space14),
                        StaticSafeNameText(
                          eventName,
                          maxLines: 2,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: tokens.textPrimary,
                          ),
                        ),
                        if (location.isNotEmpty) ...[
                          const SizedBox(height: AppTheme.space6),
                          Row(
                            children: [
                              Icon(
                                Icons.location_on_outlined,
                                size: 14,
                                color: tokens.textMuted,
                              ),
                              const SizedBox(width: AppTheme.space4),
                              Expanded(
                                child: Text(
                                  location,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: AppTheme.space14),
                        Divider(
                          color: tokens.cardBorder,
                          height: 1,
                          thickness: 1,
                        ),
                        const SizedBox(height: AppTheme.space10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'VERIFIED ENTRY',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: tokens.semanticEmerald,
                              ),
                            ),
                            TabularMetricText(
                              startDate.length >= 10
                                  ? startDate.substring(0, 10)
                                  : startDate,
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
