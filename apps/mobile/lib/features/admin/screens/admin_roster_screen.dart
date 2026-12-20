// lib/features/admin/screens/admin_roster_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/admin_provider.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/security/high_stakes_action_guard.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/app_empty_state.dart';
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

/// Tab 2 (`Roster` — `/discover` in Admin Mode):
/// Unified Federation Personnel & Talent Registry with 3 segments:
/// 0. `Athletes` (Identity Verification, Manual ELO/Profile Override, Referee Certifications, Suspend/Blacklist/Recover)
/// 1. `Referees` (License Level Upgrade/Downgrade, Regional Coverage Assignment, Referee Suspension)
/// 2. `Scouting` (Talent Nominations Pipeline: Pending -> Contacted -> Registered / Declined)
class AdminRosterScreen extends ConsumerStatefulWidget {
  const AdminRosterScreen({super.key});

  @override
  ConsumerState<AdminRosterScreen> createState() => _AdminRosterScreenState();
}

class _AdminRosterScreenState extends ConsumerState<AdminRosterScreen> {
  final TextEditingController _athleteSearchCtrl = TextEditingController();
  final TextEditingController _refereeSearchCtrl = TextEditingController();
  final TextEditingController _nominationSearchCtrl = TextEditingController();

  String _athleteSearch = '';
  String _refereeSearch = '';
  String _refereeLicenseFilter = '';
  String _nominationSearch = '';
  String _nominationStatusFilter = '';

  @override
  void dispose() {
    _athleteSearchCtrl.dispose();
    _refereeSearchCtrl.dispose();
    _nominationSearchCtrl.dispose();
    super.dispose();
  }

  void _refreshCurrentSegment(int segment, AdminAthleteFilter athleteFilter) {
    if (segment == 0) {
      ref.invalidate(adminAthletesProvider(athleteFilter));
    } else if (segment == 1) {
      ref.invalidate(adminRefereesProvider);
    } else {
      ref.invalidate(adminNominationsProvider);
    }
  }

  // ===========================================================================
  // ATHLETE REGULATORY DOSSIER BOTTOM SHEET
  // ===========================================================================
  Future<void> _openAthleteDossierSheet({
    required Map<String, dynamic> athlete,
    required String activeRole,
    required String? jurisdiction,
    required AdminAthleteFilter currentFilter,
  }) async {
    final String athleteId = athlete['id']?.toString() ?? '';
    final String displayName = athlete['displayName']?.toString() ??
        athlete['fullName']?.toString() ??
        athlete['name']?.toString() ??
        'Athlete';
    final String athleteProvince = athlete['province']?.toString() ?? '';
    final String currentStatus =
        (athlete['verificationStatus'] ?? athlete['status'] ?? 'PENDING')
            .toString()
            .toUpperCase();

    final bool canReview = AdminPermissions.canPerform(
      activeRole,
      AdminAction.reviewAthlete,
      jurisdiction: jurisdiction,
      targetProvince: athleteProvince,
    );
    final bool canCorrect = AdminPermissions.canPerform(
      activeRole,
      AdminAction.correctAthlete,
    );
    final bool canDiscipline = AdminPermissions.canPerform(
      activeRole,
      AdminAction.suspendAthlete,
    );
    final bool canManageCerts = AdminPermissions.canPerform(
      activeRole,
      AdminAction.manageReferees,
      jurisdiction: jurisdiction,
      targetProvince: athleteProvince,
    );

    final nameCtrl = TextEditingController(text: displayName);
    final weightCtrl = TextEditingController(
      text: athlete['weightClass']?.toString() ?? '85kg',
    );
    final provCtrl = TextEditingController(text: athleteProvince);
    final cityCtrl = TextEditingController(
      text: athlete['city']?.toString() ?? '',
    );
    final rightEloCtrl = TextEditingController(
      text: (athlete['rightArmElo'] ?? athlete['rightElo'] ?? 1200).toString(),
    );
    final leftEloCtrl = TextEditingController(
      text: (athlete['leftArmElo'] ?? athlete['leftElo'] ?? 1200).toString(),
    );
    final reasonCtrl = TextEditingController();
    final suspendDaysCtrl = TextEditingController(text: '30');

    final certAuthorityCtrl = TextEditingController();
    final certExpiryCtrl = TextEditingController(text: '2027-12-31');
    final certNotesCtrl = TextEditingController();
    String selectedCertLevel = 'Official Referee';

    int activeActionTab = 0; // 0: Review, 1: Override, 2: Certs, 3: Discipline
    bool isSubmitting = false;
    String? sanctionReasonError;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Consumer(
          builder: (ctx, sheetRef, _) {
            final certsAsync =
                sheetRef.watch(adminAthleteCertificationsProvider(athleteId));
            final certs =
                certsAsync.valueOrNull ?? const <Map<String, dynamic>>[];

            return StatefulBuilder(
              builder: (sCtx, setSheetState) {
                final tokens = ArmSphereThemeTokens.of(sCtx);
                Future<void> runMutation(
                  Future<void> Function() call,
                  String successMsg, {
                  HighStakesActionType? highStakesAction,
                  String? highStakesSummary,
                }) async {
                  if (highStakesAction != null) {
                    final confirmation = await ref
                        .read(highStakesActionGuardProvider)
                        .confirm(
                          context: sCtx,
                          action: highStakesAction,
                          summary: highStakesSummary ?? successMsg,
                        );
                    if (!confirmation.confirmed) {
                      if (mounted && confirmation.message != null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          CrystalSnackBar(content: Text(confirmation.message!)),
                        );
                      }
                      return;
                    }
                  }
                  setSheetState(() => isSubmitting = true);
                  try {
                    await call();
                    await AdminCrossAppSync.syncAthleteMutations(ref);
                    ref.invalidate(adminAthletesProvider(currentFilter));
                    ref.invalidate(adminDashboardStatsProvider);
                    ref.invalidate(
                      adminAthleteCertificationsProvider(athleteId),
                    );
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        CrystalSnackBar(
                          content: Text(successMsg),
                          backgroundColor: tokens.semanticEmerald,
                        ),
                      );
                    }
                  } catch (e) {
                    setSheetState(() => isSubmitting = false);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        CrystalSnackBar(
                          content: Text('Action failed: $e'),
                          backgroundColor: tokens.combatCrimson,
                        ),
                      );
                    }
                  }
                }

                return CrystalModalSheet(
                  title: 'ATHLETE REGULATORY DOSSIER',
                  subtitle:
                      '$displayName • ${athleteProvince.isEmpty ? "National" : athleteProvince} • $currentStatus',
                  headerIcon: Icons.badge_rounded,
                  secondaryActionLabel: 'Close Dossier',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Sub-navigation inside dossier sheet
                      AdminSegmentedDeck(
                        selectedIndex: activeActionTab,
                        onChanged: (idx) =>
                            setSheetState(() => activeActionTab = idx),
                        segments: const [
                          AdminSegmentItem(
                            label: 'Verify',
                            icon: Icons.verified_user_rounded,
                          ),
                          AdminSegmentItem(
                            label: 'Override',
                            icon: Icons.tune_rounded,
                          ),
                          AdminSegmentItem(
                            label: 'Certs',
                            icon: Icons.workspace_premium_rounded,
                          ),
                          AdminSegmentItem(
                            label: 'Sanction',
                            icon: Icons.gavel_rounded,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // TAB 0: IDENTITY VERIFICATION & FEDERATION STANDING
                      if (activeActionTab == 0) ...[
                        if (currentStatus == 'VERIFIED') ...[
                          // Authoritative Verified Status Card (WO-02 Tier 1 vs Tier 2)
                          Builder(
                            builder: (context) {
                              final verif = classifyAthleteVerification(athlete);
                              final accent = verif.isFullyVerified
                                  ? tokens.semanticEmerald
                                  : tokens.combatSteelBlue;
                              return ElevatedActionCard(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: accent.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: accent.withValues(alpha: 0.4),
                                            ),
                                          ),
                                          child: Icon(
                                            verif.isFullyVerified
                                                ? Icons.verified_rounded
                                                : Icons.badge_rounded,
                                            color: accent,
                                            size: 22,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                verif.isFullyVerified
                                                    ? 'FULL VERIFIED (TIER 1 + TIER 2)'
                                                    : 'TIER 2 IDENTITY APPROVED',
                                                style: TextStyle(
                                                  fontFamily: AppTheme.fontDisplay,
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: accent,
                                                  letterSpacing: 0.5,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                verif.isFullyVerified
                                                    ? 'Tier 1 Phone + Tier 2 Identity verified • Authorized to compete & officiate'
                                                    : 'Tier 2 Identity approved • Tier 1 WhatsApp phone verification still pending',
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
                                    const SizedBox(height: 14),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: tokens.recessedSurface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: tokens.cardBorder),
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                                        children: [
                                          Column(
                                            children: [
                                              Text(
                                                'WEIGHT CLASS',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: tokens.textMuted,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                weightCtrl.text,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                  color: tokens.textPure,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Container(width: 1, height: 24, color: tokens.cardBorder),
                                          Column(
                                            children: [
                                              Text(
                                                'RIGHT ARM ELO',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: tokens.textMuted,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                rightEloCtrl.text,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                  color: tokens.primaryAccent,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Container(width: 1, height: 24, color: tokens.cardBorder),
                                          Column(
                                            children: [
                                              Text(
                                                'LEFT ARM ELO',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: tokens.textMuted,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                leftEloCtrl.text,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                  color: tokens.primaryAccent,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 14),

                          // Quick Administrative Navigation
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(color: tokens.primaryAccent.withValues(alpha: 0.5)),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                  ),
                                  onPressed: () => setSheetState(() => activeActionTab = 1),
                                  icon: Icon(Icons.tune_rounded, size: 16, color: tokens.primaryAccent),
                                  label: Text(
                                    'Tune ELO / Profile',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(color: tokens.combatCrimson.withValues(alpha: 0.5)),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                  ),
                                  onPressed: () => setSheetState(() => activeActionTab = 3),
                                  icon: Icon(Icons.gavel_rounded, size: 16, color: tokens.combatCrimson),
                                  label: Text(
                                    'Sanction / Suspend',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Status Revocation / Rejection Section (only if permitted)
                          if (canReview) ...[
                            TextField(
                              controller: reasonCtrl,
                              maxLines: 2,
                              style: TextStyle(
                                color: tokens.textPure,
                                fontSize: 13.5,
                              ),
                              decoration: CrystalModalSheet.inputDecoration(
                                labelText: 'Revocation / Corrective Note',
                                hintText: 'State reason to revoke verification or reject credentials...',
                                tokens: tokens,
                              ),
                            ),
                            const SizedBox(height: 12),
                            CrystalActionButton(
                              label: 'REVOKE VERIFICATION & REJECT',
                              icon: Icons.cancel_outlined,
                              accentColor: tokens.combatCrimson,
                              isLoading: isSubmitting,
                              onTap: () {
                                if (reasonCtrl.text.trim().isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    CrystalSnackBar(
                                      content: const Text('An audit reason is required to revoke athlete verification.'),
                                      backgroundColor: tokens.combatCrimson,
                                    ),
                                  );
                                  return;
                                }
                                runMutation(
                                  () => ref.read(adminRepositoryProvider).reviewAthlete(
                                        athleteId: athleteId,
                                        status: 'REJECTED',
                                        reason: reasonCtrl.text.trim(),
                                      ),
                                  'Revoked verification for $displayName',
                                  highStakesAction:
                                      HighStakesActionType.adminAthleteVerification,
                                  highStakesSummary:
                                      'Revoke official verification for $displayName',
                                );
                              },
                            ),
                          ],
                        ] else if (currentStatus == 'REJECTED') ...[
                          // Rejected Status Card
                          ElevatedActionCard(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: tokens.combatCrimson.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: tokens.combatCrimson.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.cancel_rounded,
                                    color: tokens.combatCrimson,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'REGISTRATION REJECTED',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w900,
                                          color: tokens.combatCrimson,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Athlete is currently disqualified from sanctioned events.',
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
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: reasonCtrl,
                            maxLines: 2,
                            style: TextStyle(
                              color: tokens.textPure,
                              fontSize: 13.5,
                            ),
                            decoration: CrystalModalSheet.inputDecoration(
                              labelText: 'Re-evaluation / Justification Note',
                              hintText: 'Record updated identity document check or appeal note...',
                              tokens: tokens,
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (!canReview)
                            Text(
                              'Your role or provincial jurisdiction does not permit reviewing this athlete.',
                              style: TextStyle(fontSize: 12, color: tokens.semanticAmber),
                            )
                          else
                            Row(
                              children: [
                                Expanded(
                                  child: CrystalActionButton(
                                    label: 'RE-EVALUATE & APPROVE',
                                    icon: Icons.verified_rounded,
                                    accentColor: tokens.semanticEmerald,
                                    isLoading: isSubmitting,
                                    onTap: () => runMutation(
                                      () => ref.read(adminRepositoryProvider).reviewAthlete(
                                            athleteId: athleteId,
                                            status: 'VERIFIED',
                                            reason: reasonCtrl.text.trim().isEmpty
                                                ? 'Re-evaluated and approved by Federation Administrator'
                                                : reasonCtrl.text.trim(),
                                          ),
                                      'Approved athlete $displayName after re-evaluation',
                                      highStakesAction: HighStakesActionType
                                          .adminAthleteVerification,
                                      highStakesSummary:
                                          'Re-evaluate and verify athlete $displayName',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ] else if (currentStatus == 'SUSPENDED' || currentStatus == 'BLACKLISTED') ...[
                          // Disciplinary Status Card
                          ElevatedActionCard(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: tokens.combatCrimson.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: tokens.combatCrimson.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.gavel_rounded,
                                    color: tokens.combatCrimson,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        currentStatus == 'BLACKLISTED' ? 'PERMANENTLY BLACKLISTED' : 'DISCIPLINARY SUSPENSION',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w900,
                                          color: tokens.combatCrimson,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Athlete is serving an active federation sanction.',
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
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: reasonCtrl,
                            maxLines: 2,
                            style: TextStyle(
                              color: tokens.textPure,
                              fontSize: 13.5,
                            ),
                            decoration: CrystalModalSheet.inputDecoration(
                              labelText: 'Reinstatement Audit Reason',
                              hintText: 'Record executive ruling or completed suspension period...',
                              tokens: tokens,
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (!canDiscipline)
                            Text(
                              'Reinstating sanctioned athletes requires National Director or System Admin authority.',
                              style: TextStyle(fontSize: 12, color: tokens.semanticAmber),
                            )
                          else
                            Row(
                              children: [
                                Expanded(
                                  child: CrystalActionButton(
                                    label: 'LIFT SANCTION & REINSTATE',
                                    icon: Icons.restore_rounded,
                                    accentColor: tokens.semanticEmerald,
                                    isLoading: isSubmitting,
                                    onTap: () {
                                      if (reasonCtrl.text.trim().isEmpty) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          CrystalSnackBar(
                                            content: const Text('An audit reason is required to reinstate a sanctioned athlete.'),
                                            backgroundColor: tokens.combatCrimson,
                                          ),
                                        );
                                        return;
                                      }
                                      runMutation(
                                        () => ref.read(adminRepositoryProvider).recoverAthlete(
                                              athleteId: athleteId,
                                              reason: reasonCtrl.text.trim(),
                                            ),
                                        'Reinstated $displayName to good standing',
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      side: BorderSide(color: tokens.primaryAccent.withValues(alpha: 0.5)),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                    ),
                                    onPressed: () => setSheetState(() => activeActionTab = 3),
                                    icon: Icon(Icons.gavel_rounded, size: 16, color: tokens.primaryAccent),
                                    label: Text(
                                      'Sanction Log',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: tokens.textPure,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ] else ...[
                          // PENDING Review Status Card
                          ElevatedActionCard(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: tokens.primaryAccent.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: tokens.primaryAccent.withValues(alpha: 0.4),
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.pending_actions_rounded,
                                        color: tokens.primaryAccent,
                                        size: 22,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'PENDING FEDERATION REVIEW',
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w900,
                                              color: tokens.primaryAccent,
                                              letterSpacing: 0.5,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Awaiting official verification to compete',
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
                                const SizedBox(height: 12),
                                Text(
                                  'Weight Class: ${weightCtrl.text} • Right ELO: ${rightEloCtrl.text} • Left ELO: ${leftEloCtrl.text}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: reasonCtrl,
                            maxLines: 2,
                            style: TextStyle(
                              color: tokens.textPure,
                              fontSize: 13.5,
                            ),
                            decoration: CrystalModalSheet.inputDecoration(
                              labelText: 'Verification / Review Note',
                              hintText: 'CNIC / passport verified or reason for rejection...',
                              tokens: tokens,
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (!canReview)
                            Text(
                              'Your role or provincial jurisdiction does not permit reviewing this athlete.',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.semanticAmber,
                              ),
                            )
                          else
                            Row(
                              children: [
                                Expanded(
                                  child: CrystalActionButton(
                                    label: 'APPROVE (VERIFY)',
                                    icon: Icons.verified_rounded,
                                    accentColor: tokens.semanticEmerald,
                                    isLoading: isSubmitting,
                                    onTap: () => runMutation(
                                      () => ref.read(adminRepositoryProvider).reviewAthlete(
                                            athleteId: athleteId,
                                            status: 'VERIFIED',
                                            reason: reasonCtrl.text.trim(),
                                          ),
                                      'Verified athlete $displayName',
                                      highStakesAction: HighStakesActionType
                                          .adminAthleteVerification,
                                      highStakesSummary:
                                          'Approve official verification for $displayName',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: CrystalActionButton(
                                    label: 'REJECT',
                                    icon: Icons.cancel_rounded,
                                    accentColor: tokens.combatCrimson,
                                    isLoading: isSubmitting,
                                    onTap: () => runMutation(
                                      () => ref.read(adminRepositoryProvider).reviewAthlete(
                                            athleteId: athleteId,
                                            status: 'REJECTED',
                                            reason: reasonCtrl.text.trim().isEmpty
                                                ? 'Identity documents incomplete'
                                                : reasonCtrl.text.trim(),
                                          ),
                                      'Rejected athlete $displayName',
                                      highStakesAction: HighStakesActionType
                                          .adminAthleteVerification,
                                      highStakesSummary:
                                          'Reject verification application for $displayName',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ],

                      // TAB 1: PROFILE & ELO MANUAL OVERRIDE
                      if (activeActionTab == 1) ...[
                        TextField(
                          controller: nameCtrl,
                          style: TextStyle(
                            color: tokens.textPure,
                            fontSize: 13.5,
                          ),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'Official Display Name',
                            tokens: tokens,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: weightCtrl,
                                style: TextStyle(
                                  color: tokens.textPure,
                                  fontSize: 13.5,
                                ),
                                decoration: CrystalModalSheet.inputDecoration(
                                  labelText: 'Weight Class',
                                  tokens: tokens,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: provCtrl,
                                style: TextStyle(
                                  color: tokens.textPure,
                                  fontSize: 13.5,
                                ),
                                decoration: CrystalModalSheet.inputDecoration(
                                  labelText: 'Province',
                                  tokens: tokens,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: rightEloCtrl,
                                keyboardType: TextInputType.number,
                                style: TextStyle(
                                  color: tokens.textPure,
                                  fontSize: 13.5,
                                ),
                                decoration: CrystalModalSheet.inputDecoration(
                                  labelText: 'Right Arm ELO',
                                  tokens: tokens,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: leftEloCtrl,
                                keyboardType: TextInputType.number,
                                style: TextStyle(
                                  color: tokens.textPure,
                                  fontSize: 13.5,
                                ),
                                decoration: CrystalModalSheet.inputDecoration(
                                  labelText: 'Left Arm ELO',
                                  tokens: tokens,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: reasonCtrl,
                          maxLines: 2,
                          style: TextStyle(
                            color: tokens.textPure,
                            fontSize: 13.5,
                          ),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'Mandatory Audit Reason for Correction',
                            hintText:
                                'State official weigh-in or rating audit reason...',
                            tokens: tokens,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (!canCorrect)
                          Text(
                            'Only System Admin and National Director can manually override ELO ratings and biometric profiles.',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.semanticAmber,
                            ),
                          )
                        else
                          CrystalActionButton(
                            label: 'SAVE PROFILE & ELO OVERRIDE',
                            icon: Icons.save_rounded,
                            fullWidth: true,
                            isLoading: isSubmitting,
                            accentColor: tokens.primaryAccent,
                            onTap: () {
                              if (reasonCtrl.text.trim().isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  CrystalSnackBar(
                                    content: const Text(
                                      'An audit reason is required to override athlete records.',
                                    ),
                                    backgroundColor: tokens.combatCrimson,
                                  ),
                                );
                                return;
                              }
                              runMutation(
                                () => ref
                                    .read(adminRepositoryProvider)
                                    .correctAthleteProfile(
                                      athleteId: athleteId,
                                      displayName: nameCtrl.text.trim(),
                                      weightClass: weightCtrl.text.trim(),
                                      province: provCtrl.text.trim(),
                                      city: cityCtrl.text.trim(),
                                      rightArmElo:
                                          int.tryParse(rightEloCtrl.text.trim()),
                                      leftArmElo:
                                          int.tryParse(leftEloCtrl.text.trim()),
                                      reason: reasonCtrl.text.trim(),
                                    ),
                                'Updated profile & ELO for $displayName',
                              );
                            },
                          ),
                      ],

                      // TAB 2: REFEREE CERTIFICATIONS
                      if (activeActionTab == 2) ...[
                        Text(
                          'ACTIVE REFEREE CERTIFICATIONS',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: tokens.primaryAccent,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (certs.isEmpty)
                          ElevatedActionCard(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              'No referee certifications issued for this athlete yet.',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.textSecondary,
                              ),
                            ),
                          )
                        else
                          ...certs.map((c) {
                            final certId = c['id']?.toString() ?? '';
                            final level =
                                (c['certificationLevel'] ??
                                        c['level'] ??
                                        'Official Referee')
                                    .toString();
                            final rawBadge = (c['badgeLabel'] ?? '').toString().trim();
                            final rawAuthority = (c['issuerDisplayName'] ??
                                    c['issuingOrganizationName'] ??
                                    c['issuingAuthority'] ??
                                    c['issuingBody'])
                                ?.toString();
                            final authority = ArmSphereFormatters.formatOrganizationName(
                              rawAuthority,
                              fallback: 'ArmSphere',
                            );
                            final issuerLine = rawBadge.isNotEmpty
                                ? rawBadge
                                : 'Certified by $authority';
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: ElevatedActionCard(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.workspace_premium_rounded,
                                      color: tokens.primaryAccent,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '$level REFEREE LICENSE',
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: tokens.textPure,
                                            ),
                                          ),
                                          Text(
                                            issuerLine,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: tokens.primaryAccent,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (canManageCerts && certId.isNotEmpty)
                                      IconButton(
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          color: tokens.combatCrimson,
                                          size: 19,
                                        ),
                                        tooltip: 'Revoke Certification',
                                        onPressed: () => runMutation(
                                          () => ref
                                              .read(adminRepositoryProvider)
                                              .revokeRefereeCertification(
                                                certId,
                                              ),
                                          'Revoked certification $level',
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        const SizedBox(height: 14),
                        if (canManageCerts) ...[
                          Text(
                            'ISSUE NEW CERTIFICATION',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: tokens.primaryAccent,
                            ),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            initialValue: selectedCertLevel,
                            dropdownColor: tokens.modalSurface,
                            style: TextStyle(
                              color: tokens.textPure,
                              fontSize: 13.5,
                            ),
                            decoration: CrystalModalSheet.inputDecoration(
                              labelText: 'Certification Grade',
                              tokens: tokens,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'Official Referee',
                                child: Text('Official Referee'),
                              ),
                              DropdownMenuItem(
                                value: 'Senior Referee',
                                child: Text('Senior Referee'),
                              ),
                              DropdownMenuItem(
                                value: 'Head Table Official',
                                child: Text('Head Table Official'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setSheetState(() => selectedCertLevel = v);
                              }
                            },
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: certAuthorityCtrl,
                            style: TextStyle(
                              color: tokens.textPure,
                              fontSize: 13.5,
                            ),
                            decoration: CrystalModalSheet.inputDecoration(
                              labelText: 'Issuing Authority',
                              tokens: tokens,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: certExpiryCtrl,
                            style: TextStyle(
                              color: tokens.textPure,
                              fontSize: 13.5,
                            ),
                            decoration: CrystalModalSheet.inputDecoration(
                              labelText: 'Expiration Date (YYYY-MM-DD)',
                              tokens: tokens,
                            ),
                          ),
                          const SizedBox(height: 12),
                          CrystalActionButton(
                            label: 'ISSUE REFEREE CERTIFICATION',
                            icon: Icons.verified_rounded,
                            fullWidth: true,
                            isLoading: isSubmitting,
                            accentColor: tokens.primaryAccent,
                            onTap: () => runMutation(
                              () => ref
                                  .read(adminRepositoryProvider)
                                  .issueRefereeCertification(
                                    athleteUserId: athleteId,
                                    certificationLevel: selectedCertLevel,
                                    issuingAuthority:
                                        certAuthorityCtrl.text.trim().isEmpty
                                            ? 'ArmSphere Verified Organization'
                                            : certAuthorityCtrl.text.trim(),
                                    issuedAt: DateTime.now().toUtc().toIso8601String(),
                                    expiresAt: certExpiryCtrl.text.trim().isEmpty
                                        ? null
                                        : certExpiryCtrl.text.trim(),
                                  ),
                              'Issued $selectedCertLevel certification to $displayName',
                            ),
                          ),
                        ],
                      ],

                      // TAB 3: DISCIPLINARY SANCTIONS (SUSPEND / BLACKLIST / RECOVER)
                      if (activeActionTab == 3) ...[
                        TextField(
                          controller: suspendDaysCtrl,
                          keyboardType: TextInputType.number,
                          style: TextStyle(
                            color: tokens.textPure,
                            fontSize: 13.5,
                          ),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'Suspension Duration (Days)',
                            hintText: 'e.g., 30, 90, 365',
                            tokens: tokens,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: reasonCtrl,
                          maxLines: 3,
                          onChanged: (_) {
                            if (sanctionReasonError != null) {
                              setSheetState(() => sanctionReasonError = null);
                            }
                          },
                          style: TextStyle(
                            color: tokens.textPure,
                            fontSize: 13.5,
                          ),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText:
                                'Disciplinary Reason (Required for Suspension)',
                            hintText:
                                'Cite rulebook article or executive ruling...',
                            tokens: tokens,
                          ),
                        ),
                        if (sanctionReasonError != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            sanctionReasonError!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.combatCrimson,
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        if (!canDiscipline)
                          Text(
                            'Disciplinary suspensions and blacklisting require National Director or System Admin authority.',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.semanticAmber,
                            ),
                          )
                        else ...[
                          Row(
                            children: [
                              Expanded(
                                child: CrystalActionButton(
                                  label: 'SUSPEND',
                                  icon: Icons.pause_circle_filled_rounded,
                                  accentColor: tokens.semanticAmber,
                                  isLoading: isSubmitting,
                                  onTap: () {
                                    if (reasonCtrl.text.trim().isEmpty) {
                                      setSheetState(() {
                                        sanctionReasonError =
                                            'Please enter a disciplinary reason before suspending this athlete.';
                                      });
                                      return;
                                    }
                                    runMutation(
                                      () => ref
                                          .read(adminRepositoryProvider)
                                          .suspendAthlete(
                                            athleteId: athleteId,
                                            reason: reasonCtrl.text.trim(),
                                            durationDays: int.tryParse(
                                              suspendDaysCtrl.text.trim(),
                                            ),
                                          ),
                                      'Suspended $displayName',
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: CrystalActionButton(
                                  label: 'BLACKLIST',
                                  icon: Icons.gavel_rounded,
                                  accentColor: tokens.combatCrimson,
                                  isLoading: isSubmitting,
                                  onTap: () {
                                    if (reasonCtrl.text.trim().isEmpty) {
                                      setSheetState(() {
                                        sanctionReasonError =
                                            'Please enter a disciplinary reason before blacklisting this athlete.';
                                      });
                                      return;
                                    }
                                    runMutation(
                                      () => ref
                                          .read(adminRepositoryProvider)
                                          .blacklistAthlete(
                                            athleteId: athleteId,
                                            reason: reasonCtrl.text.trim(),
                                          ),
                                      'Blacklisted $displayName',
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          CrystalActionButton(
                            label: 'REINSTATE / RECOVER STANDING',
                            icon: Icons.restore_rounded,
                            fullWidth: true,
                            accentColor: tokens.semanticEmerald,
                            isLoading: isSubmitting,
                            onTap: () {
                              if (reasonCtrl.text.trim().isEmpty) {
                                setSheetState(() {
                                  sanctionReasonError =
                                      'Please enter a reinstatement note before updating standing.';
                                });
                                return;
                              }
                              runMutation(
                                () => ref
                                    .read(adminRepositoryProvider)
                                    .recoverAthlete(
                                      athleteId: athleteId,
                                      reason: reasonCtrl.text.trim(),
                                    ),
                                'Reinstated $displayName to good standing',
                              );
                            },
                          ),
                        ],
                      ],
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

  // ===========================================================================
  // REFEREE LICENSE & REGION BOTTOM SHEET
  // ===========================================================================
  Future<void> _openRefereeSheet({
    required Map<String, dynamic> referee,
    required String activeRole,
    required String? jurisdiction,
  }) async {
    final String refereeId = referee['id']?.toString() ?? '';
    final String name = (referee['fullName'] ??
            referee['displayName'] ??
            referee['name'] ??
            'Certified Official')
        .toString();
    final String primaryIssuer = resolveRefereePrimaryTier(referee);
    final String issuerBadge = resolveRefereeIssuerBadge(referee);
    final String tierSummaryLabel = primaryIssuer == 'NONE'
        ? 'Uncertified'
        : (primaryIssuer == 'REVOKED' ? 'Revoked' : issuerBadge);
    String selectedLevel = (referee['licenseClass'] ?? 'Official Referee').toString().trim();
    if (!const {'Official Referee', 'Senior Referee', 'Head Table Official'}
        .contains(selectedLevel)) {
      selectedLevel = 'Official Referee';
    }
    final regionCtrl = TextEditingController(
      text: resolveRefereeCoverage(
        referee,
        fallback: jurisdiction ?? 'National',
      ),
    );
    final suspendReasonCtrl = TextEditingController();
    bool isSubmitting = false;

    final String issuingOrg = resolveRefereeIssuingOrg(referee);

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
              title: 'REFEREE CREDENTIAL & JURISDICTION',
              subtitle: '$name • $tierSummaryLabel',
              headerIcon: Icons.sports_rounded,
              primaryActionLabel: 'Save Credential & Region',
              primaryActionIcon: Icons.verified_rounded,
              isPrimaryLoading: isSubmitting,
              secondaryActionLabel: 'Cancel',
              onPrimaryAction: () async {
                setSheetState(() => isSubmitting = true);
                try {
                  await ref.read(adminRepositoryProvider).updateRefereeLicense(
                        refereeId: refereeId,
                        certification: selectedLevel,
                        status: 'ACTIVE',
                      );
                  if (regionCtrl.text.trim().isNotEmpty) {
                    await ref.read(adminRepositoryProvider).updateRefereeRegion(
                          refereeId: refereeId,
                          regionalCoverage: regionCtrl.text.trim(),
                        );
                  }
                  await AdminCrossAppSync.syncRefereeMutations(ref);
                  ref.invalidate(adminRefereesProvider);
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text(
                          'Updated $name to $selectedLevel (${regionCtrl.text.trim()})',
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
                        content: Text('Failed to update referee: $e'),
                        backgroundColor: tokens.combatCrimson,
                      ),
                    );
                  }
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (issuingOrg.isNotEmpty) ...[
                    Text(
                      issuerBadge,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.primaryAccent,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  DropdownButtonFormField<String>(
                    initialValue: selectedLevel,
                    dropdownColor: tokens.modalSurface,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Officiating Credential Role',
                      tokens: tokens,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'Official Referee',
                        child: Text('Official Referee'),
                      ),
                      DropdownMenuItem(
                        value: 'Senior Referee',
                        child: Text('Senior Referee'),
                      ),
                      DropdownMenuItem(
                        value: 'Head Table Official',
                        child: Text('Head Table Official'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheetState(() => selectedLevel = v);
                    },
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: regionCtrl,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Regional Officiating Coverage',
                      hintText: 'e.g., Punjab, Sindh, National',
                      tokens: tokens,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Divider(color: tokens.cardBorder),
                  const SizedBox(height: 10),
                  TextField(
                    controller: suspendReasonCtrl,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Disciplinary Suspension Reason (Optional)',
                      hintText: 'Enter reason to suspend officiating license...',
                      tokens: tokens,
                    ),
                  ),
                  const SizedBox(height: 10),
                  CrystalActionButton(
                    label: 'SUSPEND REFEREE LICENSE',
                    icon: Icons.gavel_rounded,
                    accentColor: tokens.combatCrimson,
                    isLoading: isSubmitting,
                    onTap: () async {
                      if (suspendReasonCtrl.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          CrystalSnackBar(
                            content: const Text(
                              'Enter a disciplinary reason before suspending a referee.',
                            ),
                            backgroundColor: tokens.combatCrimson,
                          ),
                        );
                        return;
                      }
                      setSheetState(() => isSubmitting = true);
                      try {
                        await ref.read(adminRepositoryProvider).suspendReferee(
                              refereeId: refereeId,
                              reason: suspendReasonCtrl.text.trim(),
                            );
                        await AdminCrossAppSync.syncRefereeMutations(ref);
                        ref.invalidate(adminRefereesProvider);
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            CrystalSnackBar(
                              content: Text('Suspended referee $name'),
                              backgroundColor: tokens.semanticAmber,
                            ),
                          );
                        }
                      } catch (e) {
                        setSheetState(() => isSubmitting = false);
                      }
                    },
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
    final bool isProvincial = activeRole == 'PROVINCIAL_DIRECTOR';

    final selectedSegment = ref.watch(adminRosterSegmentProvider);
    final statusFilter = ref.watch(adminRosterStatusFilterProvider);

    final effectiveProvince =
        isProvincial && jurisdiction != null ? jurisdiction : '';

    final athleteFilter = AdminAthleteFilter(
      search: _athleteSearch,
      status: statusFilter,
      province: effectiveProvince,
    );

    final athletesAsync = ref.watch(adminAthletesProvider(athleteFilter));
    final refereesAsync = ref.watch(adminRefereesProvider);
    final nominationsAsync = ref.watch(adminNominationsProvider);

    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double listBottomPadding = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 20.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);
    final tokens = ArmSphereThemeTokens.of(context);
    final scrollController = MainShellScope.scrollControllerForTab(context, 1);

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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AdminAuthorityHeader(
              title: 'Roster',
              subtitle:
                  'Athlete verification, referee licensing, and talent scouting',
              activeRole: activeRole,
              jurisdiction: jurisdiction,
              onRefresh: () =>
                  _refreshCurrentSegment(selectedSegment, athleteFilter),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: CrystalVaporDissolve(
              bottomMargin: bottomDockGap,
              child: RefreshIndicator(
                color: tokens.primaryAccent,
                backgroundColor: tokens.cardSurface,
                onRefresh: () async =>
                    _refreshCurrentSegment(selectedSegment, athleteFilter),
                child: ListView(
                  key: const PageStorageKey<String>('admin_tab_roster'),
                  controller: scrollController,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    10,
                    16,
                    listBottomPadding,
                  ),
                  children: [
                    AdminSegmentedDeck(
                      selectedIndex: selectedSegment,
                      onChanged: (idx) => ref
                          .read(adminRosterSegmentProvider.notifier)
                          .state = idx,
                      segments: [
                        AdminSegmentItem(
                          label: 'Athletes',
                          icon: Icons.people_alt_rounded,
                          count: athletesAsync.valueOrNull?.length,
                        ),
                        AdminSegmentItem(
                          label: 'Referees',
                          icon: Icons.sports_rounded,
                          count: refereesAsync.valueOrNull?.length,
                        ),
                        AdminSegmentItem(
                          label: 'Scouting',
                          icon: Icons.auto_awesome_rounded,
                          count: nominationsAsync.valueOrNull?.length,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    if (selectedSegment == 0)
                      _buildAthletesSegment(
                        tokens: tokens,
                        athletesAsync: athletesAsync,
                        activeRole: activeRole,
                        jurisdiction: jurisdiction,
                        statusFilter: statusFilter,
                        athleteFilter: athleteFilter,
                      )
                    else if (selectedSegment == 1)
                      _buildRefereesSegment(
                        tokens: tokens,
                        refereesAsync: refereesAsync,
                        activeRole: activeRole,
                        jurisdiction: jurisdiction,
                      )
                    else
                      _buildScoutingSegment(
                        tokens: tokens,
                        nominationsAsync: nominationsAsync,
                        activeRole: activeRole,
                        jurisdiction: jurisdiction,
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

  Widget _buildAthletesSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> athletesAsync,
    required String activeRole,
    required String? jurisdiction,
    required String statusFilter,
    required AdminAthleteFilter athleteFilter,
  }) {
    final list = athletesAsync.valueOrNull ?? const <Map<String, dynamic>>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminCrystalSearchBar(
          controller: _athleteSearchCtrl,
          hintText: 'Search by name, city, or weight...',
          onChanged: (v) => setState(() => _athleteSearch = v),
          onClear: () {
            _athleteSearchCtrl.clear();
            setState(() => _athleteSearch = '');
          },
          filterOptions: const [
            '',
            'PENDING',
            'VERIFIED',
            'REJECTED',
            'SUSPENDED',
            'BLACKLISTED',
          ],
          selectedFilter: statusFilter,
          onFilterSelected: (f) =>
              ref.read(adminRosterStatusFilterProvider.notifier).state = f,
        ),
        const SizedBox(height: 14),
        if (athletesAsync.isLoading && list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 42),
            child: Center(
              child: CircularProgressIndicator(color: tokens.primaryAccent),
            ),
          )
        else if (list.isEmpty)
          const AppEmptyState(
            icon: Icons.person_search_rounded,
            title: 'No Athletes Match Filter',
            description:
                'Clear your search query or switch verification status chips to inspect all registered athletes.',
          )
        else
          ...list.asMap().entries.map((entry) {
            final idx = entry.key;
            final athlete = entry.value;
            final name = athlete['displayName']?.toString() ??
                athlete['fullName']?.toString() ??
                athlete['name']?.toString() ??
                'Registered Athlete';
            final province = athlete['province']?.toString() ?? 'National';
            final weight = athlete['weightClass']?.toString() ?? 'Open';
            final rightElo =
                athlete['rightArmElo'] ?? athlete['rightElo'] ?? 1200;
            final leftElo = athlete['leftArmElo'] ?? athlete['leftElo'] ?? 1200;
            final verifDisplay = classifyAthleteVerification(athlete);
            final status = verifDisplay.rawStatus;

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ElevatedActionCard(
                slashVariant: CrystalSlashVariant.sequentialRow(idx),
                onTap: () => _openAthleteDossierSheet(
                  athlete: athlete,
                  activeRole: activeRole,
                  jurisdiction: jurisdiction,
                  currentFilter: athleteFilter,
                ),
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.45),
                          width: 1.0,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : 'A',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: tokens.primaryAccent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '$province • $weight • R:$rightElo / L:$leftElo',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (status == 'VERIFIED')
                      (verifDisplay.isFullyVerified
                          ? StatusChip.success(label: verifDisplay.badgeLabel)
                          : StatusChip.info(label: verifDisplay.badgeLabel))
                    else
                      _buildStatusChip(status),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: tokens.textMuted,
                      size: 18,
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildRefereesSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> refereesAsync,
    required String activeRole,
    required String? jurisdiction,
  }) {
    final allReferees =
        refereesAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final filtered = allReferees.where((r) {
      final name = (r['fullName'] ?? r['displayName'] ?? r['name'] ?? '')
          .toString()
          .toLowerCase();
      final region = resolveRefereeCoverage(r, fallback: '').toLowerCase();
      final issuingOrg = resolveRefereeIssuingOrg(r).toLowerCase();
      final q = _refereeSearch.trim().toLowerCase();
      final matchesSearch = q.isEmpty ||
          name.contains(q) ||
          region.contains(q) ||
          issuingOrg.contains(q);
      final matchesLevel =
          matchesRefereeIssuerFilter(r, _refereeLicenseFilter);
      return matchesSearch && matchesLevel;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminCrystalSearchBar(
          controller: _refereeSearchCtrl,
          hintText: 'Search referees by name, issuer, or coverage...',
          onChanged: (v) => setState(() => _refereeSearch = v),
          onClear: () {
            _refereeSearchCtrl.clear();
            setState(() => _refereeSearch = '');
          },
          filterOptions: kAdminRefereeIssuerFilters,
          selectedFilter: _refereeLicenseFilter,
          filterLabelBuilder: formatRefereeFilterLabel,
          onFilterSelected: (f) => setState(() => _refereeLicenseFilter = f),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          const AppEmptyState(
            icon: Icons.sports_rounded,
            title: 'No Certified Referees Found',
            description:
                'No referees match this issuer filter or search query.',
          )
        else
          ...filtered.map((referee) {
            final name = (referee['fullName'] ??
                    referee['displayName'] ??
                    referee['name'] ??
                    'Certified Official')
                .toString();
            final primaryIssuer = resolveRefereePrimaryTier(referee);
            final region =
                resolveRefereeCoverage(referee, fallback: 'Unassigned');
            final issuerBadge = resolveRefereeIssuerBadge(referee);

            final Widget tierBadge = primaryIssuer == 'REVOKED'
                ? const StatusChip.error(label: 'REVOKED')
                : primaryIssuer == 'NONE'
                    ? const StatusChip.warning(label: 'UNCERTIFIED')
                    : primaryIssuer == 'ARMSPHERE'
                        ? const StatusChip.success(label: 'ARMSPHERE')
                        : StatusChip.info(label: primaryIssuer);

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ElevatedActionCard(
                onTap: () => _openRefereeSheet(
                  referee: referee,
                  activeRole: activeRole,
                  jurisdiction: jurisdiction,
                ),
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.45),
                          width: 1.0,
                        ),
                      ),
                      child: Icon(
                        Icons.sports_rounded,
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
                            name,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            primaryIssuer == 'NONE'
                                ? 'No active certification issued'
                                : issuerBadge,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: primaryIssuer == 'REVOKED'
                                  ? tokens.combatCrimson
                                  : primaryIssuer != 'NONE'
                                      ? tokens.primaryAccent
                                      : tokens.textMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Coverage: $region',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    tierBadge,
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: tokens.textMuted,
                      size: 18,
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildScoutingSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> nominationsAsync,
    required String activeRole,
    required String? jurisdiction,
  }) {
    final allNominations =
        nominationsAsync.valueOrNull ?? const <Map<String, dynamic>>[];

    final filtered = allNominations.where((n) {
      final nominee =
          (n['nomineeName'] ?? n['athleteName'] ?? '').toString().toLowerCase();
      final city = (n['city'] ?? n['province'] ?? '').toString().toLowerCase();
      final status = (n['status'] ?? 'PENDING').toString().toUpperCase();
      final matchesSearch = _nominationSearch.isEmpty ||
          nominee.contains(_nominationSearch.toLowerCase()) ||
          city.contains(_nominationSearch.toLowerCase());
      final matchesStatus =
          _nominationStatusFilter.isEmpty || status == _nominationStatusFilter;
      return matchesSearch && matchesStatus;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminCrystalSearchBar(
          controller: _nominationSearchCtrl,
          hintText: 'Search scouted talent by nominee name or city...',
          onChanged: (v) => setState(() => _nominationSearch = v),
          onClear: () {
            _nominationSearchCtrl.clear();
            setState(() => _nominationSearch = '');
          },
          filterOptions: const [
            '',
            'PENDING',
            'CONTACTED',
            'REGISTERED',
            'DECLINED',
          ],
          selectedFilter: _nominationStatusFilter,
          onFilterSelected: (f) => setState(() => _nominationStatusFilter = f),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          const AppEmptyState(
            icon: Icons.person_add_alt_1_rounded,
            title: 'No Talent Nominations in Queue',
            description:
                'Community talent scouting nominations will appear here for outreach progression.',
          )
        else
          ...filtered.map((nom) {
            final nomId = nom['id']?.toString() ?? '';
            final nominee = nom['nomineeName']?.toString() ??
                nom['athleteName']?.toString() ??
                'Prospect';
            final province = nom['province']?.toString() ?? '';
            final city = nom['city']?.toString() ?? 'Unknown City';
            final status =
                (nom['status'] ?? 'PENDING').toString().toUpperCase();
            final reason = nom['reason']?.toString() ??
                nom['notes']?.toString() ??
                'Scouted regional arm-wrestling prospect.';

            final canUpdate = AdminPermissions.canPerform(
              activeRole,
              AdminAction.updateNomination,
              jurisdiction: jurisdiction,
              targetProvince: province,
            );

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ElevatedActionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            nominee,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                        _buildStatusChip(status),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$city${province.isNotEmpty ? ", $province" : ""}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.primaryAccent,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      reason,
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.textSecondary,
                      ),
                    ),
                    if (canUpdate && nomId.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (status == 'PENDING')
                            CrystalHeaderActionPill(
                              label: 'MARK CONTACTED',
                              icon: Icons.phone_in_talk_rounded,
                              accentColor: tokens.combatSteelBlue,
                              onTap: () =>
                                  _updateNomination(nomId, 'CONTACTED'),
                            ),
                          if (status == 'PENDING' || status == 'CONTACTED')
                            CrystalHeaderActionPill(
                              label: 'MARK REGISTERED',
                              icon: Icons.how_to_reg_rounded,
                              accentColor: tokens.semanticEmerald,
                              onTap: () =>
                                  _updateNomination(nomId, 'REGISTERED'),
                            ),
                          if (status != 'DECLINED')
                            CrystalHeaderActionPill(
                              label: 'DECLINE',
                              icon: Icons.close_rounded,
                              accentColor: tokens.combatCrimson,
                              onTap: () => _updateNomination(nomId, 'DECLINED'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Future<void> _updateNomination(String nominationId, String nextStatus) async {
    final tokens = ArmSphereThemeTokens.of(context);
    try {
      await ref.read(adminRepositoryProvider).updateNominationStatus(
            nominationId: nominationId,
            status: nextStatus,
          );
      ref.invalidate(adminNominationsProvider);
      await AdminCrossAppSync.syncNominationMutations(ref);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Nomination updated to $nextStatus'),
            backgroundColor: tokens.semanticEmerald,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Failed to update nomination: $e'),
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    }
  }

  Widget _buildStatusChip(String status) {
    switch (status) {
      case 'VERIFIED':
      case 'REGISTERED':
      case 'ACTIVE':
        return StatusChip.success(label: status);
      case 'PENDING':
      case 'UNVERIFIED':
      case 'CONTACTED':
        return StatusChip.warning(label: status);
      case 'REJECTED':
      case 'SUSPENDED':
      case 'BLACKLISTED':
      case 'DECLINED':
        return StatusChip.error(label: status);
      default:
        return StatusChip.info(label: status);
    }
  }
}
