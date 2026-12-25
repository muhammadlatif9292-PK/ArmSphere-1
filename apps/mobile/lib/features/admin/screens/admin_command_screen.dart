// lib/features/admin/screens/admin_command_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/security/high_stakes_action_guard.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/providers/auth_provider.dart';
import '../utils/admin_console_helpers.dart';
import '../widgets/admin_crystal_widgets.dart';
import '../widgets/admin_launch_interest_sheet.dart';

/// Tab 1 (`Command` — `/home` in Admin Mode):
/// Executive Federation Command Center, Actionable Backlog Triage Grid,
/// Role Applications & Direct Role Grants, Ecosystem Telemetry Charts,
/// and CSV/JSON Regulatory Report Exporter.
class AdminCommandScreen extends ConsumerStatefulWidget {
  const AdminCommandScreen({super.key});

  @override
  ConsumerState<AdminCommandScreen> createState() => _AdminCommandScreenState();
}

class _AdminCommandScreenState extends ConsumerState<AdminCommandScreen> {
  void _refreshAll() {
    ref.invalidate(adminDashboardStatsProvider);
    ref.invalidate(adminRoleApplicationsProvider);
    ref.invalidate(adminAnalyticsOverviewProvider);
    ref.invalidate(adminEloDistributionProvider);
    ref.invalidate(adminAthletesProvider(const AdminAthleteFilter()));
    ref.invalidate(adminMatchesProvider);
  }

  Future<void> _openGrantRoleSheet(String activeRole) async {
    final athleteSearchCtrl = TextEditingController();
    final userIdCtrl = TextEditingController();
    final jurisdictionCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    String selectedRole = 'REFEREE';
    String selectedAthleteLabel = '';
    bool isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Consumer(
          builder: (cCtx, sheetRef, _) {
            final athletesList = sheetRef
                    .watch(adminAthletesProvider(const AdminAthleteFilter()))
                    .valueOrNull ??
                const <Map<String, dynamic>>[];

            return StatefulBuilder(
              builder: (ctx, setSheetState) {
                final tokens = ArmSphereThemeTokens.of(ctx);
                final needsJurisdiction = selectedRole == 'PROVINCIAL_DIRECTOR';
                final matchedAthletes = filterAthletesForRoleGrant(
                  athletesList,
                  athleteSearchCtrl.text,
                  limit: 5,
                );
            return CrystalModalSheet(
              title: 'DIRECT FEDERATION ROLE GRANT',
              subtitle:
                  'Issue an official verified role credential with immutable audit logging',
              headerIcon: Icons.verified_user_rounded,
              primaryActionLabel: 'Grant Verified Role',
              primaryActionIcon: Icons.shield_rounded,
              isPrimaryLoading: isSubmitting,
              secondaryActionLabel: 'Cancel',
              onPrimaryAction: () async {
                final uid = userIdCtrl.text.trim();
                final reason = reasonCtrl.text.trim();
                final jur = jurisdictionCtrl.text.trim();
                if (uid.isEmpty || reason.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: const Text(
                        'Target User ID and official justification are required.',
                      ),
                      backgroundColor: tokens.combatCrimson,
                    ),
                  );
                  return;
                }
                if (needsJurisdiction && jur.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: const Text(
                        'Provincial Director grants require an assigned province jurisdiction.',
                      ),
                      backgroundColor: tokens.combatCrimson,
                    ),
                  );
                  return;
                }

                final confirmation =
                    await ref.read(highStakesActionGuardProvider).confirm(
                          context: ctx,
                          action: HighStakesActionType.adminRolePermissionChange,
                          summary:
                              'Grant ${AdminPermissions.formatRoleName(selectedRole)} role to $uid',
                        );
                if (!confirmation.confirmed) {
                  if (mounted && confirmation.message != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(content: Text(confirmation.message!)),
                    );
                  }
                  return;
                }

                setSheetState(() => isSubmitting = true);
                try {
                  await ref.read(adminRepositoryProvider).grantFederationRole(
                        userId: uid,
                        role: selectedRole,
                        jurisdiction: jur.isEmpty ? null : jur,
                        reason: reason,
                      );
                  ref.invalidate(adminRoleApplicationsProvider);
                  ref.invalidate(adminDashboardStatsProvider);
                  await AdminCrossAppSync.syncRoleMutations(ref);
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text(
                          'Granted ${AdminPermissions.formatRoleName(selectedRole)} to $uid',
                        ),
                        backgroundColor: tokens.semanticEmerald,
                      ),
                    );
                  }
                } catch (e) {
                  setSheetState(() => isSubmitting = false);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text('Role grant failed: $e'),
                        backgroundColor: tokens.combatCrimson,
                      ),
                    );
                  }
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const ValueKey('admin_grant_athlete_search_field'),
                    controller: athleteSearchCtrl,
                    onChanged: (_) => setSheetState(() {}),
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Search Athlete by Name or Email',
                      hintText: 'Type name, email, or province to select...',
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: tokens.primaryAccent,
                      ),
                      suffixIcon: athleteSearchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                size: 17,
                                color: tokens.textMuted,
                              ),
                              onPressed: () {
                                athleteSearchCtrl.clear();
                                setSheetState(() {});
                              },
                            )
                          : null,
                      tokens: tokens,
                    ),
                  ),
                  if (selectedAthleteLabel.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.semanticEmerald.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: tokens.semanticEmerald.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            size: 14,
                            color: tokens.semanticEmerald,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Selected: $selectedAthleteLabel',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.semanticEmerald,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (matchedAthletes.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: tokens.recessedSurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: tokens.cardBorder),
                      ),
                      child: Column(
                        children: matchedAthletes.asMap().entries.map((entry) {
                          final int idx = entry.key;
                          final athlete = entry.value;
                          final targetUid =
                              (athlete['userId'] ?? athlete['id'] ?? '')
                                  .toString();
                          final aName = (athlete['displayName'] ??
                                  athlete['fullName'] ??
                                  athlete['name'] ??
                                  'Registered Athlete')
                              .toString();
                          final aEmail = (athlete['email'] ?? '').toString().trim();
                          final aProvince =
                              (athlete['province'] ?? 'National').toString();
                          final isSelected =
                              userIdCtrl.text.trim() == targetUid &&
                                  targetUid.isNotEmpty;
                          final shortUid = targetUid.length > 10
                              ? '${targetUid.substring(0, 8)}…'
                              : targetUid;
                          return InkWell(
                            key: ValueKey('grant_picker_item_$targetUid'),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setSheetState(() {
                                userIdCtrl.text = targetUid;
                                selectedAthleteLabel = aName;
                              });
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? tokens.primaryAccent.withValues(alpha: 0.14)
                                    : Colors.transparent,
                                border: idx > 0
                                    ? Border(
                                        top: BorderSide(
                                          color: tokens.cardBorder
                                              .withValues(alpha: 0.65),
                                        ),
                                      )
                                    : null,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isSelected
                                        ? Icons.radio_button_checked_rounded
                                        : Icons.person_outline_rounded,
                                    size: 16,
                                    color: isSelected
                                        ? tokens.primaryAccent
                                        : tokens.textMuted,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          aName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: tokens.textPure,
                                          ),
                                        ),
                                        Text(
                                          aEmail.isNotEmpty
                                              ? '$aEmail • $aProvince'
                                              : aProvince,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    shortUid,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontMono,
                                      fontSize: 10.5,
                                      color: tokens.primaryAccent,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('admin_grant_userid_field'),
                    controller: userIdCtrl,
                    onChanged: (_) => setSheetState(() {
                      selectedAthleteLabel = '';
                    }),
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Target User / Athlete ID',
                      hintText: 'Selected above or paste UUID manually',
                      prefixIcon: Icon(
                        Icons.person_search_rounded,
                        size: 18,
                        color: tokens.primaryAccent,
                      ),
                      tokens: tokens,
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    dropdownColor: tokens.modalSurface,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Federation Role to Grant',
                      prefixIcon: Icon(
                        Icons.military_tech_rounded,
                        size: 18,
                        color: tokens.primaryAccent,
                      ),
                      tokens: tokens,
                    ),
                    items: AdminPermissions.allFederationRoles
                        .where((r) => r != 'ATHLETE')
                        .map(
                          (role) => DropdownMenuItem<String>(
                            value: role,
                            child: Text(AdminPermissions.formatRoleName(role)),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setSheetState(() => selectedRole = val);
                      }
                    },
                  ),
                  if (needsJurisdiction) ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: jurisdictionCtrl,
                      style: TextStyle(
                        color: tokens.textPure,
                        fontSize: 13.5,
                      ),
                      decoration: CrystalModalSheet.inputDecoration(
                        labelText: 'Provincial Jurisdiction',
                        hintText: 'e.g., Punjab, Sindh, KPK, Balochistan',
                        prefixIcon: Icon(
                          Icons.location_city_rounded,
                          size: 18,
                          color: tokens.primaryAccent,
                        ),
                        tokens: tokens,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: reasonCtrl,
                    maxLines: 3,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Official Audit Justification',
                      hintText:
                          'Record certificate verification or executive directive reference...',
                      tokens: tokens,
                    ),
                  ),
                ],
              ),
            );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _openReviewRoleApplicationSheet(
    Map<String, dynamic> appItem,
  ) async {
    final String appId = appItem['id']?.toString() ?? '';
    final String applicantName = appItem['applicantName']?.toString() ??
        appItem['displayName']?.toString() ??
        appItem['email']?.toString() ??
        appItem['userId']?.toString() ??
        'Applicant';
    final String targetRole = appItem['role']?.toString() ?? 'REFEREE';
    final String certNumber =
        appItem['certificationNumber']?.toString() ?? 'None provided';
    final String notes = appItem['notes']?.toString() ??
        appItem['experienceSummary']?.toString() ??
        'Submitted for official federation credential review.';
    final String currentStatus =
        (appItem['status'] ?? 'PENDING').toString().toUpperCase();

    final notesCtrl = TextEditingController();
    String decision = currentStatus == 'APPROVED' ? 'REJECTED' : 'APPROVED';
    bool isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final tokens = ArmSphereThemeTokens.of(ctx);
            final String primaryLabel = currentStatus == 'APPROVED'
                ? 'Revoke & Reject Role'
                : (currentStatus == 'REJECTED'
                    ? 'Re-open & Approve Role'
                    : (decision == 'APPROVED'
                        ? 'Approve & Grant Role'
                        : 'Reject Application'));

            return CrystalModalSheet(
              title: currentStatus == 'APPROVED'
                  ? 'ROLE CREDENTIAL RECORD'
                  : 'REVIEW ROLE APPLICATION',
              subtitle:
                  '$applicantName • ${AdminPermissions.formatRoleName(targetRole)}',
              headerIcon: Icons.assignment_ind_rounded,
              primaryActionLabel: primaryLabel,
              primaryActionIcon: decision == 'APPROVED'
                  ? Icons.check_circle_rounded
                  : Icons.cancel_rounded,
              isPrimaryLoading: isSubmitting,
              secondaryActionLabel: 'Cancel',
              onPrimaryAction: () async {
                final confirmation =
                    await ref.read(highStakesActionGuardProvider).confirm(
                          context: ctx,
                          action: HighStakesActionType.adminRolePermissionChange,
                          summary:
                              '$primaryLabel (${AdminPermissions.formatRoleName(targetRole)}) for $applicantName',
                        );
                if (!confirmation.confirmed) {
                  if (mounted && confirmation.message != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(content: Text(confirmation.message!)),
                    );
                  }
                  return;
                }
                final String targetRoute = (appItem['targetIssuerRouteLabel'] ??
                        'To: ${appItem['targetIssuerShortLabel'] ?? appItem['targetIssuerDisplayName'] ?? 'ArmSphere'}')
                    .toString();
                final bool isOverride = currentStatus != 'PENDING';
                final String enteredNote = notesCtrl.text.trim();
                if ((isOverride || decision == 'REJECTED') && enteredNote.length < 5) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: const Text(
                          'Please provide a concise reason (at least 5 characters).',
                        ),
                        backgroundColor: tokens.combatCrimson,
                      ),
                    );
                  }
                  return;
                }
                setSheetState(() => isSubmitting = true);
                try {
                  if (isOverride) {
                    await ref
                        .read(adminRepositoryProvider)
                        .overrideRoleApplication(
                          applicationId: appId,
                          decision: decision,
                          reason: enteredNote,
                        );
                  } else {
                    await ref
                        .read(adminRepositoryProvider)
                        .reviewRoleApplication(
                          applicationId: appId,
                          status: decision,
                          reviewNotes: enteredNote,
                        );
                  }
                  ref.invalidate(adminRoleApplicationsProvider);
                  ref.invalidate(adminDashboardStatsProvider);
                  ref.invalidate(adminRefereesProvider);
                  await AdminCrossAppSync.syncRoleMutations(ref);
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text(
                          isOverride
                              ? 'Override applied: $applicantName ($targetRoute) → $decision'
                              : 'Application for $applicantName marked $decision',
                        ),
                        backgroundColor: decision == 'APPROVED'
                            ? tokens.semanticEmerald
                            : tokens.semanticAmber,
                      ),
                    );
                  }
                } catch (e) {
                  setSheetState(() => isSubmitting = false);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text('Review failed: $e'),
                        backgroundColor: tokens.combatCrimson,
                      ),
                    );
                  }
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevatedActionCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                AdminPermissions.formatRoleName(targetRole),
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.primaryAccent,
                                ),
                              ),
                            ),
                            if (currentStatus == 'APPROVED')
                              const StatusChip.success(label: 'APPROVED')
                            else if (currentStatus == 'REJECTED')
                              const StatusChip.error(label: 'REJECTED')
                            else
                              const StatusChip.warning(label: 'PENDING'),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          (appItem['targetIssuerRouteLabel'] ??
                                  'To: ${appItem['targetIssuerShortLabel'] ?? appItem['targetIssuerDisplayName'] ?? 'ArmSphere'}')
                              .toString(),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.primaryAccent,
                          ),
                        ),
                        if ((appItem['decidedByLabel'] ?? '').toString().trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Decided by: ${appItem['decidedByLabel']}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                        if ((appItem['adminOverrideReason'] ?? '').toString().trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Override note: ${appItem['adminOverrideReason']}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.semanticAmber,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          'Credential / Cert ID: $certNumber',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.textPure,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          notes,
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (currentStatus == 'PENDING') ...[
                    Row(
                      children: [
                        Expanded(
                          child: CrystalActionButton(
                            label: 'APPROVE',
                            icon: Icons.verified_rounded,
                            isPrimary: decision == 'APPROVED',
                            accentColor: tokens.semanticEmerald,
                            onTap: () =>
                                setSheetState(() => decision = 'APPROVED'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: CrystalActionButton(
                            label: 'REJECT',
                            icon: Icons.block_rounded,
                            isPrimary: decision == 'REJECTED',
                            accentColor: tokens.combatCrimson,
                            onTap: () =>
                                setSheetState(() => decision = 'REJECTED'),
                          ),
                        ),
                      ],
                    ),
                  ] else if (currentStatus == 'APPROVED') ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.semanticEmerald.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.semanticEmerald.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            color: tokens.semanticEmerald,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'This role credential is active and verified. Tap below if you need to revoke or disqualify.',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.textPure,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.combatCrimson.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.combatCrimson.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.cancel_rounded,
                            color: tokens.combatCrimson,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'This application was rejected. Tap below to re-evaluate and grant the role credential.',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.textPure,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 3,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: currentStatus == 'APPROVED'
                          ? 'Revocation / Audit Reason'
                          : 'Official Review Notes',
                      hintText: currentStatus == 'APPROVED'
                          ? 'State mandatory reason to revoke this granted credential...'
                          : 'Add verification notes or reason for rejection...',
                      tokens: tokens,
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openExportReportSheet() async {
    String selectedReport = 'ATHLETES';
    String selectedFormat = 'CSV';
    bool isExporting = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final tokens = ArmSphereThemeTokens.of(ctx);
            return CrystalModalSheet(
              title: 'EXPORT REGULATORY REPORT',
              subtitle:
                  'Generate an official federation snapshot in CSV or JSON format',
              headerIcon: Icons.download_rounded,
              primaryActionLabel: 'Export $selectedFormat',
              primaryActionIcon: Icons.file_download_done_rounded,
              isPrimaryLoading: isExporting,
              secondaryActionLabel: 'Cancel',
              onPrimaryAction: () async {
                setSheetState(() => isExporting = true);
                try {
                  final res =
                      await ref.read(adminRepositoryProvider).exportReport(
                            reportType: selectedReport,
                            format: selectedFormat,
                          );
                  final count = res['recordCount'] ?? res['count'] ?? 'all';
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text(
                          'Exported $selectedReport ($selectedFormat • $count records) to federation archive.',
                        ),
                        backgroundColor: tokens.semanticEmerald,
                      ),
                    );
                  }
                } catch (e) {
                  setSheetState(() => isExporting = false);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text('Export failed: $e'),
                        backgroundColor: tokens.combatCrimson,
                      ),
                    );
                  }
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedReport,
                    dropdownColor: tokens.modalSurface,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Dataset Scope',
                      prefixIcon: Icon(
                        Icons.dataset_rounded,
                        size: 18,
                        color: tokens.primaryAccent,
                      ),
                      tokens: tokens,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'ATHLETES',
                        child: Text('Federation Athletes & ELO Registry'),
                      ),
                      DropdownMenuItem(
                        value: 'MATCHES',
                        child: Text('Official Sanctioned Matches & Results'),
                      ),
                      DropdownMenuItem(
                        value: 'DISPUTES',
                        child: Text('Arbitration Disputes & Rulings'),
                      ),
                      DropdownMenuItem(
                        value: 'AUDIT',
                        child: Text('Cryptographic SHA-256 Audit Ledger'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheetState(() => selectedReport = v);
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: CrystalActionButton(
                          label: 'CSV SPREADSHEET',
                          icon: Icons.table_chart_rounded,
                          isPrimary: selectedFormat == 'CSV',
                          accentColor: tokens.primaryAccent,
                          onTap: () =>
                              setSheetState(() => selectedFormat = 'CSV'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CrystalActionButton(
                          label: 'JSON PAYLOAD',
                          icon: Icons.data_object_rounded,
                          isPrimary: selectedFormat == 'JSON',
                          accentColor: tokens.combatSteelBlue,
                          onTap: () =>
                              setSheetState(() => selectedFormat = 'JSON'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final activeRole = (authState.activeRole ??
            authState.userProfile?['role']?.toString() ??
            'SYSTEM_ADMIN')
        .toUpperCase();
    final jurisdiction =
        AdminPermissions.resolveJurisdiction(authState.userProfile);

    final statsAsync = ref.watch(adminDashboardStatsProvider);
    final roleAppsAsync = ref.watch(adminRoleApplicationsProvider);
    final analyticsAsync = ref.watch(adminAnalyticsOverviewProvider);
    final eloDistAsync = ref.watch(adminEloDistributionProvider);
    final allAthletesAsync =
        ref.watch(adminAthletesProvider(const AdminAthleteFilter()));
    final matchesAsync = ref.watch(adminMatchesProvider);

    final canManageRoles = AdminPermissions.canPerform(
      activeRole,
      AdminAction.manageRoleApplications,
    );
    final canExport = AdminPermissions.canPerform(
      activeRole,
      AdminAction.exportReports,
    );

    final stats = statsAsync.valueOrNull ?? const <String, dynamic>{};
    final kpisMap = stats['kpis'] is Map
        ? Map<String, dynamic>.from(stats['kpis'] as Map)
        : const <String, dynamic>{};
    final disputeMap = stats['disputeStats'] is Map
        ? Map<String, dynamic>.from(stats['disputeStats'] as Map)
        : const <String, dynamic>{};

    final roleApps = roleAppsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final pendingRoleApps = roleApps
        .where(
          (a) =>
              (a['status']?.toString().toUpperCase() ?? 'PENDING') == 'PENDING',
        )
        .toList();

    final allAthletes =
        allAthletesAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final liveUnverifiedCount = allAthletes.where((a) {
      final s = (a['verificationStatus'] ?? a['status'] ?? 'UNVERIFIED')
          .toString()
          .toUpperCase();
      return s == 'PENDING' || s == 'UNVERIFIED';
    }).length;

    final statsPendingVerifications = _readInt(
      stats,
      [
        'pendingVerifications',
        'verificationBacklog',
        'pendingAthletes',
        'unverifiedAthletes',
      ],
      fallback: _readInt(
        kpisMap,
        ['verificationBacklog', 'pendingVerifications'],
        fallback: 0,
      ),
    );
    final int pendingVerifications = statsPendingVerifications > 0
        ? statsPendingVerifications
        : liveUnverifiedCount;

    final int openDisputes = _readInt(
      stats,
      ['openDisputes', 'activeDisputes', 'pendingDisputes'],
      fallback: _readInt(
        kpisMap,
        ['openDisputes'],
        fallback: _readInt(disputeMap, ['open', 'underReview'], fallback: 0),
      ),
    );
    final int totalAthletes = _readInt(
      stats,
      ['totalAthletes', 'verifiedAthletes', 'athleteCount'],
      fallback: _readInt(
        kpisMap,
        ['totalAthletes'],
        fallback: allAthletes.length,
      ),
    );
    final int statsTotalMatches = _readInt(
      stats,
      ['totalMatches', 'matchesCount', 'sanctionedMatches'],
      fallback: _readInt(
        kpisMap,
        ['totalMatches', 'sanctionedMatches'],
        fallback: 0,
      ),
    );
    final int totalMatches = resolveCanonicalSanctionedBoutsCount(
      matchesList: matchesAsync.valueOrNull,
      fallbackStatsTotal: statsTotalMatches,
    );

    final tokens = ArmSphereThemeTokens.of(context);
    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double listBottomPadding = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 20.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.adminCommand,
      backdropMode: MythicBackdropMode.ambient,
      enableEmberVignette: true,
      safeAreaTop: true,
      safeAreaBottom: false,
      resizeToAvoidBottomInset: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Compact Transparent Top Title Row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AdminAuthorityHeader(
              title: 'Executive Command',
              subtitle:
                  'Federation oversight, role credentials, and ecosystem telemetry',
              activeRole: activeRole,
              jurisdiction: jurisdiction,
              onRefresh: _refreshAll,
            ),
          ),
          const SizedBox(height: 4),
          // 2. Expanded Scrollable Body with Top & Bottom 3D Vapor-Dissolve
          Expanded(
            child: CrystalVaporDissolve(
              bottomMargin: bottomDockGap,
              child: RefreshIndicator(
                color: tokens.primaryAccent,
                backgroundColor: tokens.cardSurface,
                onRefresh: () async => _refreshAll(),
                child: ListView(
                  key: const PageStorageKey<String>('admin_tab_command'),
                  controller: MainShellScope.scrollControllerForTab(context, 0),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    10,
                    16,
                    listBottomPadding,
                  ),
                  children: [
                    // Actionable Backlog Triage Grid (2x2)
                    Row(
                      children: [
                        Expanded(
                          child: AdminKpiCrystalCard(
                            key: const ValueKey('admin_kpi_pending_athletes'),
                            label: 'Athlete Reviews',
                            value: '$pendingVerifications',
                            subtitle: 'Review in Roster',
                            icon: Icons.verified_user_rounded,
                            accentColor: tokens.primaryAccent,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ref.read(adminRosterSegmentProvider.notifier).state =
                                  0;
                              ref
                                  .read(adminRosterStatusFilterProvider.notifier)
                                  .state = pendingVerifications > 0 ? 'PENDING' : '';
                              MainShellScope.goToMainTab(context, 1);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: AdminKpiCrystalCard(
                            key: const ValueKey('admin_kpi_open_disputes'),
                            label: 'Open Disputes',
                            value: '$openDisputes',
                            subtitle: 'Arbitrate Rulings',
                            icon: Icons.gavel_rounded,
                            accentColor: tokens.combatCrimson,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ref
                                  .read(adminGovernanceSegmentProvider.notifier)
                                  .state = 0;
                              MainShellScope.goToMainTab(context, 3);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: AdminKpiCrystalCard(
                            key: const ValueKey('admin_kpi_role_apps'),
                            label: 'Role Applications',
                            value: '${pendingRoleApps.length}',
                            subtitle:
                                canManageRoles ? 'Awaiting Grant' : 'Registry Total: $totalAthletes',
                            icon: Icons.badge_rounded,
                            accentColor: tokens.combatSteelBlue,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              MainShellScope.goToMainTab(context, 1);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: AdminKpiCrystalCard(
                            key: const ValueKey('admin_kpi_matches_ops'),
                            label: 'Sanctioned Bouts',
                            value: '$totalMatches',
                            subtitle: 'Open Arena Ops',
                            icon: Icons.emoji_events_rounded,
                            accentColor: tokens.semanticEmerald,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ref
                                  .read(adminArenaOpsSegmentProvider.notifier)
                                  .state = 0;
                              MainShellScope.goToMainTab(context, 2);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),

                    // 3. Federation Role Applications & Direct Role Grants
                    if (canManageRoles) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'FEDERATION ROLE APPLICATIONS',
                              maxLines: 2,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: tokens.primaryAccent,
                                shadows: tokens.adaptiveTextShadows,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          CrystalHeaderActionPill(
                            label: 'GRANT ROLE',
                            icon: Icons.add_moderator_rounded,
                            accentColor: tokens.primaryAccent,
                            onTap: () => _openGrantRoleSheet(activeRole),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (roleApps.isEmpty)
                        ElevatedActionCard(
                          padding: const EdgeInsets.all(16),
                          watermark: ForgedWatermarkType.adminOctagonShield,
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: tokens.recessedSurface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: tokens.semanticEmerald.withValues(alpha: 0.40),
                                    width: 1.0,
                                  ),
                                ),
                                child: Icon(
                                  Icons.verified_rounded,
                                  color: tokens.semanticEmerald,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'No Certification Applications Yet',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPure,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Applications to ArmSphere, Organizations, and eligible Teams will appear here for oversight and override.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        ...roleApps.take(8).map((appItem) {
                          final applicant = appItem['applicantName']?.toString() ??
                              appItem['displayName']?.toString() ??
                              appItem['email']?.toString() ??
                              appItem['userId']?.toString() ??
                              'Applicant';
                          final reqRole =
                              appItem['role']?.toString() ?? 'REFEREE';
                          final appStatus =
                              (appItem['status'] ?? 'PENDING').toString().toUpperCase();
                          final routeLabel = (appItem['targetIssuerRouteLabel'] ??
                                  'To: ${appItem['targetIssuerShortLabel'] ?? appItem['targetIssuerDisplayName'] ?? 'ArmSphere'}')
                              .toString();
                          final decidedBy = (appItem['decidedByLabel'] ?? '').toString().trim();
                          final Widget chip = appStatus == 'APPROVED'
                              ? const StatusChip.success(label: 'APPROVED')
                              : appStatus == 'REJECTED'
                                  ? const StatusChip.error(label: 'REJECTED')
                                  : const StatusChip.warning(label: 'REVIEW');
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: ElevatedActionCard(
                              onTap: () => _openReviewRoleApplicationSheet(appItem),
                              padding: const EdgeInsets.all(14),
                              watermark: ForgedWatermarkType.adminOctagonShield,
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: tokens.recessedSurface,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: tokens.primaryAccent.withValues(alpha: 0.45),
                                        width: 1.0,
                                      ),
                                    ),
                                    child: Icon(
                                      AdminPermissions.roleIcon(reqRole),
                                      color: tokens.primaryAccent,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          applicant,
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: tokens.textPure,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '$routeLabel • ${AdminPermissions.formatRoleName(reqRole)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: tokens.primaryAccent,
                                          ),
                                        ),
                                        if (decidedBy.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            decidedBy,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: tokens.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  chip,
                                ],
                              ),
                            ),
                          );
                        }),
                      const SizedBox(height: 18),
                    ],

                    // 4. Ecosystem Telemetry & ELO Distribution Histogram
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'ECOSYSTEM TELEMETRY',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: tokens.primaryAccent,
                              shadows: tokens.adaptiveTextShadows,
                            ),
                          ),
                        ),
                        if (canExport) ...[
                          const SizedBox(width: 10),
                          CrystalHeaderActionPill(
                            label: 'EXPORT REPORT',
                            icon: Icons.download_rounded,
                            accentColor: tokens.combatSteelBlue,
                            onTap: _openExportReportSheet,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildEloDistributionCard(
                      tokens: tokens,
                      eloDistAsync: eloDistAsync,
                      analyticsAsync: analyticsAsync,
                      stats: stats,
                      allAthletes: allAthletes,
                    ),
                    const SizedBox(height: 18),

                    // 4b. Federation Maintenance & Prestige Sync
                    if (activeRole == 'SYSTEM_ADMIN' ||
                        activeRole == 'SUPER_ADMIN' ||
                        activeRole == 'FEDERATION_ADMIN') ...[
                      ElevatedActionCard(
                        padding: const EdgeInsets.all(14),
                        watermark: ForgedWatermarkType.adminOctagonShield,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.memory_rounded,
                                  size: 16,
                                  color: tokens.primaryAccent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'FEDERATION MAINTENANCE & PRESTIGE SYNC',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.8,
                                      color: tokens.primaryAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                CrystalActionButton(
                                  label: 'Sync Standings',
                                  icon: Icons.sync_rounded,
                                  fullWidth: true,
                                  accentColor: tokens.combatSteelBlue,
                                  onTap: () async {
                                    HapticFeedback.mediumImpact();
                                    try {
                                      await ref
                                          .read(adminRepositoryProvider)
                                          .runScheduledJobs();
                                      _refreshAll();
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          CrystalSnackBar(
                                            content: const Text(
                                              'Scheduled federation jobs executed and telemetry refreshed.',
                                            ),
                                            backgroundColor: tokens.semanticEmerald,
                                          ),
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          CrystalSnackBar(
                                            content: Text(
                                              'Job dispatch queued: $e',
                                            ),
                                            backgroundColor: tokens.semanticAmber,
                                          ),
                                        );
                                      }
                                    }
                                  },
                                ),
                                const SizedBox(height: 10),
                                CrystalActionButton(
                                  label: 'RECOMPUTE ELO',
                                  icon: Icons.workspace_premium_rounded,
                                  fullWidth: true,
                                  accentColor: tokens.primaryAccent,
                                  onTap: () async {
                                    HapticFeedback.mediumImpact();
                                    try {
                                      await ref
                                          .read(adminRepositoryProvider)
                                          .recomputePrestigeScores();
                                      await AdminCrossAppSync
                                          .syncChampionshipMutations(ref);
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          CrystalSnackBar(
                                            content: const Text(
                                              'Pound-for-pound prestige ratings recalculated.',
                                            ),
                                            backgroundColor: tokens.semanticEmerald,
                                          ),
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          CrystalSnackBar(
                                            content: Text(
                                              'Prestige recompute failed: $e',
                                            ),
                                            backgroundColor: tokens.semanticAmber,
                                          ),
                                        );
                                      }
                                    }
                                  },
                                ),
                                if (activeRole == 'SYSTEM_ADMIN') ...[
                                  const SizedBox(height: 10),
                                  CrystalActionButton(
                                    key: const ValueKey(
                                      'admin_open_launch_interest_btn',
                                    ),
                                    label: 'LAUNCH INTEREST',
                                    icon: Icons.mark_email_read_rounded,
                                    fullWidth: true,
                                    accentColor: tokens.primaryAccent,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      showModalBottomSheet<void>(
                                        context: context,
                                        useRootNavigator: true,
                                        isScrollControlled: true,
                                        backgroundColor: Colors.transparent,
                                        builder: (_) =>
                                            const AdminLaunchInterestSheet(),
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // 5. Sanctioning Organizations Directory & Provisioning
                    ElevatedActionCard(
                      onTap: () => context.push('/organizations'),
                      padding: const EdgeInsets.all(14),
                      borderRadius: 16.0,
                      borderColor: tokens.cardBorder,
                      slashVariant: CrystalSlashVariant.sequentialRow(
                        1,
                        1.0,
                        tokens.semanticEmerald,
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: tokens.recessedSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: tokens.semanticEmerald.withValues(alpha: 0.5),
                                width: 1.0,
                              ),
                            ),
                            child: Icon(
                              Icons.account_balance_rounded,
                              color: tokens.semanticEmerald,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Sanctioning Organizations & Federations',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPure,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Directory of approved bodies • Tap to view or provision a new organization & code',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: tokens.semanticEmerald,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 6. Quick Access to Settings Role Switcher
                    ElevatedActionCard(
                      onTap: () => context.push('/settings/roles'),
                      padding: const EdgeInsets.all(14),
                      borderRadius: 16.0,
                      borderColor: tokens.cardBorder,
                      slashVariant: CrystalSlashVariant.sequentialRow(
                        0,
                        1.0,
                        tokens.primaryAccent,
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: tokens.recessedSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: tokens.primaryAccent.withValues(alpha: 0.45),
                                width: 1.0,
                              ),
                            ),
                            child: Icon(
                              Icons.swap_horiz_rounded,
                              color: tokens.primaryAccent,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Workspace Persona & Account Roles',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPure,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Switch between Admin Mode and personal Athlete Mode in Settings',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: tokens.primaryAccent,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEloDistributionCard({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> eloDistAsync,
    required AsyncValue<Map<String, dynamic>> analyticsAsync,
    required Map<String, dynamic> stats,
    required List<Map<String, dynamic>> allAthletes,
  }) {
    final buckets = eloDistAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final overview = analyticsAsync.valueOrNull ?? const <String, dynamic>{};
    final kpisMap = stats['kpis'] is Map
        ? Map<String, dynamic>.from(stats['kpis'] as Map)
        : const <String, dynamic>{};
    final eloHealthMap = stats['eloHealth'] is Map
        ? Map<String, dynamic>.from(stats['eloHealth'] as Map)
        : const <String, dynamic>{};

    List<Map<String, dynamic>> displayBuckets = buckets;
    if (displayBuckets.isEmpty) {
      int r1000 = 0, l1000 = 0;
      int r1200 = 0, l1200 = 0;
      int r1400 = 0, l1400 = 0;
      int r1600 = 0, l1600 = 0;
      int r1800 = 0, l1800 = 0;
      for (final a in allAthletes) {
        final r = _readInt(a, ['rightArmElo', 'rightElo'], fallback: 1000);
        final l = _readInt(a, ['leftArmElo', 'leftElo'], fallback: 1000);
        if (r < 1200) {
          r1000++;
        } else if (r < 1400) {
          r1200++;
        } else if (r < 1600) {
          r1400++;
        } else if (r < 1800) {
          r1600++;
        } else {
          r1800++;
        }
        if (l < 1200) {
          l1000++;
        } else if (l < 1400) {
          l1200++;
        } else if (l < 1600) {
          l1400++;
        } else if (l < 1800) {
          l1600++;
        } else {
          l1800++;
        }
      }
      displayBuckets = <Map<String, dynamic>>[
        {'bucket': '1000-1199', 'rightArmCount': r1000, 'leftArmCount': l1000},
        {'bucket': '1200-1399', 'rightArmCount': r1200, 'leftArmCount': l1200},
        {'bucket': '1400-1599', 'rightArmCount': r1400, 'leftArmCount': l1400},
        {'bucket': '1600-1799', 'rightArmCount': r1600, 'leftArmCount': l1600},
        {'bucket': '1800+', 'rightArmCount': r1800, 'leftArmCount': l1800},
      ];
    }

    int maxCount = 1;
    for (final b in displayBuckets) {
      final r = _readInt(
        b,
        ['rightArmCount', 'rightCount', 'rightArm', 'count'],
        fallback: 0,
      );
      final l = _readInt(
        b,
        ['leftArmCount', 'leftCount', 'leftArm', 'count'],
        fallback: 0,
      );
      if (r > maxCount) maxCount = r;
      if (l > maxCount) maxCount = l;
    }

    final activeTournaments = _readInt(
      overview,
      ['activeTournaments', 'tournamentsCount', 'totalEvents'],
      fallback: _readInt(kpisMap, ['totalEvents', 'activeTournaments'], fallback: 0),
    );
    int computedAvgElo = 1000;
    if (allAthletes.isNotEmpty) {
      int sum = 0;
      for (final a in allAthletes) {
        sum += _readInt(a, ['rightArmElo', 'rightElo'], fallback: 1000);
      }
      computedAvgElo = (sum / allAthletes.length).round();
    }
    final avgElo = _readInt(
      overview,
      ['averageElo', 'avgRightElo'],
      fallback: _readInt(eloHealthMap, ['average'], fallback: computedAvgElo),
    );

    return ElevatedActionCard(
      padding: const EdgeInsets.all(16),
      watermark: ForgedWatermarkType.pinPadAndPeg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Right vs. Left Arm ELO',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPure,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Avg ELO $avgElo • ${formatEventCountLabel(activeTournaments)}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.primaryAccent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...displayBuckets.take(5).map((b) {
            final label = b['bucket']?.toString() ??
                b['range']?.toString() ??
                '1000-1199';
            final rightVal = _readInt(
              b,
              ['rightArmCount', 'rightCount', 'rightArm', 'count'],
              fallback: 0,
            );
            final leftVal = _readInt(
              b,
              ['leftArmCount', 'leftCount', 'leftArm', 'count'],
              fallback: 0,
            );
            final rightRatio = rightVal == 0
                ? 0.04
                : (rightVal / maxCount).clamp(0.08, 1.0);
            final leftRatio = leftVal == 0
                ? 0.04
                : (leftVal / maxCount).clamp(0.08, 1.0);

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tokens.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'R: $rightVal  •  L: $leftVal',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: tokens.textPure,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: tokens.recessedSurface,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: tokens.cardBorder,
                              width: 1.0,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: rightRatio,
                              minHeight: 6,
                              backgroundColor: Colors.transparent,
                              color: tokens.combatCrimson,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: tokens.recessedSurface,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: tokens.cardBorder,
                              width: 1.0,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: leftRatio,
                              minHeight: 6,
                              backgroundColor: Colors.transparent,
                              color: tokens.primaryAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 4),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: tokens.combatCrimson,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'Right Arm Rating',
                style: TextStyle(fontSize: 11, color: tokens.textSecondary),
              ),
              const SizedBox(width: 16),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: tokens.primaryAccent,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'Left Arm Rating',
                style: TextStyle(fontSize: 11, color: tokens.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  int _readInt(
    Map<String, dynamic> map,
    List<String> keys, {
    int fallback = 0,
  }) {
    for (final k in keys) {
      final v = map[k];
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) {
        final parsed = int.tryParse(v);
        if (parsed != null) return parsed;
      }
    }
    return fallback;
  }
}
