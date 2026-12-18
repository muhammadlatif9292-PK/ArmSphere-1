// lib/features/settings/screens/account_roles_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/providers/auth_provider.dart';

class AccountRolesScreen extends ConsumerStatefulWidget {
  const AccountRolesScreen({super.key});

  @override
  ConsumerState<AccountRolesScreen> createState() => _AccountRolesScreenState();
}

class _AccountRolesScreenState extends ConsumerState<AccountRolesScreen> {
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authProvider.notifier).refreshUserRoles();
    });
  }

  String _formatRoleName(String role) {
    return AdminPermissions.formatRoleName(role);
  }

  IconData _roleIcon(String role) {
    return AdminPermissions.roleIcon(role);
  }

  String _roleCardSubtitle(String role) {
    final upper = role.trim().toUpperCase();
    if (upper == 'ATHLETE') {
      return 'Compete, earn ELO & rank up.';
    }
    if (upper == 'REFEREE') {
      return 'Table-side officiating & scoring.';
    }
    if (AdminPermissions.isAdminWorkspaceRole(upper)) {
      return 'Governance, approvals & compliance.';
    }
    return AdminPermissions.roleContextDescription(role);
  }

  Future<void> _confirmAndSwitchRole(
    String targetRole,
    String currentActiveRole,
  ) async {
    final upperTarget = targetRole.trim().toUpperCase();
    if (upperTarget == 'TOURNAMENT_OPERATOR' ||
        upperTarget == 'ORGANIZATION_LEADER' ||
        upperTarget == 'OPERATOR' ||
        upperTarget == 'ORGANIZATION') {
      return;
    }
    if (upperTarget == currentActiveRole.trim().toUpperCase()) return;
    if (_isLoading) return;

    HapticFeedback.lightImpact();
    final tokens = ArmSphereThemeTokens.of(context);
    final bool isTargetAdmin = AdminPermissions.isAdminWorkspaceRole(targetRole);
    final bool isTargetReferee = upperTarget == 'REFEREE';

    final confirm = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CrystalModalSheet(
        title: 'Switch to ${_formatRoleName(targetRole)}?',
        subtitle: isTargetAdmin
            ? 'Opens the 5-tab Federation Admin workspace.'
            : (isTargetReferee
                ? 'Opens the Certified Referee workspace.'
                : 'Opens the Athlete workspace.'),
        headerIcon: _roleIcon(targetRole),
        accentColor: tokens.primaryAccent,
        primaryActionLabel: 'Switch Role',
        primaryActionIcon: Icons.swap_horiz_rounded,
        secondaryActionLabel: 'Cancel',
        onPrimaryAction: () => Navigator.of(ctx).pop(true),
        onSecondaryAction: () => Navigator.of(ctx).pop(false),
        child: Container(
          padding: const EdgeInsets.all(AppTheme.space12),
          decoration: BoxDecoration(
            color: tokens.recessedSurface,
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            border: Border.all(color: tokens.cardBorder),
          ),
          child: Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: tokens.primaryAccent,
              ),
              const SizedBox(width: AppTheme.space8),
              Expanded(
                child: Text(
                  'Currently active: ${_formatRoleName(currentActiveRole)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirm != true) return;

    final router = GoRouter.maybeOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);

    setState(() => _isLoading = true);
    try {
      await ref.read(authProvider.notifier).switchActiveRole(targetRole);
      if (mounted || router != null) {
        if (router != null) {
          int safety = 0;
          try {
            while (router.canPop() && safety < 24) {
              router.pop();
              safety++;
            }
          } catch (_) {}
          resetAllShellBranchStacks();
          router.go(isTargetReferee ? '/referee/dashboard' : '/home');
        }
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            CrystalSnackBar(
              duration: const Duration(milliseconds: 2200),
              content: Text('Switched persona to ${_formatRoleName(targetRole)}'),
              backgroundColor: tokens.primaryAccent,
            ),
          );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(e.toString()),
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildRoleSelectionCards(
    List<String> verifiedRoles,
    String activeRole,
    ArmSphereThemeTokens tokens,
  ) {
    final filteredRoles = verifiedRoles.where((r) {
      final upper = r.trim().toUpperCase();
      return upper != 'TOURNAMENT_OPERATOR' &&
          upper != 'ORGANIZATION_LEADER' &&
          upper != 'OPERATOR' &&
          upper != 'ORGANIZATION';
    }).toList();

    if (filteredRoles.isEmpty) {
      return ElevatedActionCard(
        padding: const EdgeInsets.all(AppTheme.space16),
        child: Text(
          'No verified roles found.',
          style: TextStyle(color: tokens.textSecondary),
        ),
      );
    }

    return ElevatedActionCard(
      padding: EdgeInsets.zero,
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: filteredRoles.length,
        separatorBuilder: (_, __) =>
            Divider(height: 1, thickness: 1, color: tokens.cardBorder),
        itemBuilder: (context, index) {
          final role = filteredRoles[index];
          final isCurrentActive =
              role.toUpperCase() == activeRole.toUpperCase();

          return Material(
            type: MaterialType.transparency,
            child: ListTile(
              visualDensity: VisualDensity.compact,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppTheme.space16,
                vertical: 0,
              ),
              onTap: (isCurrentActive || _isLoading)
                  ? null
                  : () => _confirmAndSwitchRole(role, activeRole),
              leading: Icon(
                _roleIcon(role),
                color: isCurrentActive
                    ? tokens.primaryAccent
                    : tokens.textSecondary,
              ),
              title: Text(
                _formatRoleName(role),
                style: TextStyle(
                  fontWeight: isCurrentActive
                      ? FontWeight.bold
                      : FontWeight.w600,
                  color: isCurrentActive
                      ? tokens.textPrimary
                      : tokens.textSecondary,
                ),
              ),
              subtitle: Text(
                _roleCardSubtitle(role),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.25,
                  color: tokens.textSecondary,
                ),
              ),
              trailing: isCurrentActive
                  ? Icon(
                      Icons.check_circle,
                      color: tokens.semanticEmerald,
                      size: 22,
                    )
                  : TextButton(
                      onPressed: _isLoading
                          ? null
                          : () => _confirmAndSwitchRole(
                                role,
                                activeRole,
                              ),
                      child: const Text('Switch'),
                    ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final authState = ref.watch(authProvider);
    final rawVerified = authState.verifiedRoles;
    final bool hasAthleteEligibility = rawVerified.contains('ATHLETE') ||
        authState.userProfile?['isOnboarded'] == true ||
        authState.userProfile?['profile'] != null;

    final List<String> rawWithAthlete = rawVerified.isEmpty
        ? (hasAthleteEligibility ? const <String>['ATHLETE'] : const <String>[])
        : (rawVerified.contains('ATHLETE') || !hasAthleteEligibility
            ? rawVerified
            : <String>['ATHLETE', ...rawVerified]);

    final List<String> verifiedRoles = rawWithAthlete.where((r) {
      final upper = r.trim().toUpperCase();
      return upper != 'TOURNAMENT_OPERATOR' &&
          upper != 'ORGANIZATION_LEADER' &&
          upper != 'OPERATOR' &&
          upper != 'ORGANIZATION';
    }).toList();

    final rawActiveRole = authState.activeRole ??
        (verifiedRoles.isNotEmpty ? verifiedRoles.first : 'ATHLETE');
    final activeRole = AdminPermissions.sanitizePersonalRole(rawActiveRole);
    final pendingApplications = authState.pendingRoleApplications.where((app) {
      final r = (app['role'] ?? '').toString().trim().toUpperCase();
      return r != 'TOURNAMENT_OPERATOR' &&
          r != 'ORGANIZATION_LEADER' &&
          r != 'OPERATOR' &&
          r != 'ORGANIZATION';
    }).toList();
    final bool isInAdminMode = AdminPermissions.isAdminWorkspaceRole(activeRole);
    final String? jurisdiction =
        AdminPermissions.resolveJurisdiction(authState.userProfile);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.passportSanctum,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      backdropDimming: 0.24,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(),
        title: 'Account Roles',
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              HapticFeedback.lightImpact();
              await ref.read(authProvider.notifier).refreshUserRoles();
            },
            tooltip: 'Refresh Roles',
          ),
        ],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: MainShellScope.dockTopBoundary(context),
        child: RefreshIndicator(
          color: tokens.primaryAccent,
          backgroundColor: tokens.cardSurface,
          onRefresh: () async {
            await ref.read(authProvider.notifier).refreshUserRoles();
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              AppTheme.space16,
              AppTheme.space8,
              AppTheme.space16,
              MainShellScope.dockedScrollBottomPadding(context),
            ),
            children: [
              // Current Active Persona Callout
              ElevatedActionCard(
                padding: const EdgeInsets.all(AppTheme.space12),
                borderColor: isInAdminMode
                    ? tokens.combatCrimson.withValues(alpha: 0.52)
                    : tokens.primaryAccent.withValues(alpha: 0.45),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Switch Active Persona',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        height: 1.15,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppTheme.space4),
                    Row(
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
                            _roleIcon(activeRole),
                            color: tokens.primaryAccent,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: AppTheme.space12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ACTIVE ROLE',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10.5,
                                  height: 1.1,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.primaryAccent,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _formatRoleName(activeRole),
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 18,
                                  height: 1.15,
                                  fontWeight: FontWeight.bold,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              if (jurisdiction != null &&
                                  activeRole.toUpperCase() ==
                                      'PROVINCIAL_DIRECTOR') ...[
                                const SizedBox(height: 2),
                                Text(
                                  'Province: $jurisdiction',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.primaryAccentLight,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const StatusChip.success(label: 'Active'),
                      ],
                    ),
                    const SizedBox(height: AppTheme.space8),
                    Text(
                      _roleCardSubtitle(activeRole),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.textSecondary,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTheme.space10),

              // Section: Verified Roles
              Text(
                'VERIFIED ROLES (${verifiedRoles.length})',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.1,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: AppTheme.space8),

              _buildRoleSelectionCards(verifiedRoles, activeRole, tokens),

              const SizedBox(height: AppTheme.space12),

              // Section: Pending Role Applications
              Text(
                'PENDING APPLICATIONS (${pendingApplications.length})',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.1,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: AppTheme.space8),

              if (pendingApplications.isEmpty)
                ElevatedActionCard(
                  padding: const EdgeInsets.all(AppTheme.space12),
                  child: Text(
                    'No pending role applications.',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                )
              else
                ElevatedActionCard(
                  padding: EdgeInsets.zero,
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: pendingApplications.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, thickness: 1, color: tokens.cardBorder),
                    itemBuilder: (context, index) {
                      final app = pendingApplications[index];
                      final appRole = app['role']?.toString() ?? 'ROLE';
                      final certNum =
                          app['certificationNumber']?.toString();

                      return Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppTheme.space16,
                            vertical: AppTheme.space4,
                          ),
                          leading: Icon(
                            Icons.pending_actions,
                            color: tokens.semanticAmber,
                          ),
                          title: Text(
                            _formatRoleName(appRole),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: tokens.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            certNum != null && certNum.isNotEmpty
                                ? 'Cert: $certNum'
                                : 'Submitted for review',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                            ),
                          ),
                          trailing: const StatusChip.warning(
                            label: 'PENDING',
                          ),
                        ),
                      );
                    },
                  ),
                ),

              const SizedBox(height: AppTheme.space16),

              // Action: Apply for Role
              CrystalActionButton(
                label: 'Apply for Federation Role',
                icon: Icons.add_moderator_rounded,
                fullWidth: true,
                accentColor: tokens.primaryAccent,
                onTap: () => context.push('/settings/roles/apply'),
              ),
              const SizedBox(height: AppTheme.space16),
            ],
          ),
        ),
      ),
    );
  }
}
