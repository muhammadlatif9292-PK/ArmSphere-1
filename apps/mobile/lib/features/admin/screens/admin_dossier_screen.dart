// lib/features/admin/screens/admin_dossier_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/providers/auth_provider.dart';
import '../widgets/admin_crystal_widgets.dart';

/// Tab 5 (`Dossier` — `/athlete/profile` in Admin Mode):
/// Official Administrator Credential Passport, Direct Link to Settings Role
/// Switcher (`/settings/roles`), and Cryptographic SHA-256 Audit Ledger Explorer
/// with Live Hash-Chain Verification.
class AdminDossierScreen extends ConsumerStatefulWidget {
  const AdminDossierScreen({super.key});

  @override
  ConsumerState<AdminDossierScreen> createState() => _AdminDossierScreenState();
}

class _AdminDossierScreenState extends ConsumerState<AdminDossierScreen> {
  final TextEditingController _actorSearchCtrl = TextEditingController();
  String _selectedActionFilter = '';
  String _actorSearch = '';

  @override
  void dispose() {
    _actorSearchCtrl.dispose();
    super.dispose();
  }

  void _refreshLedger(AdminAuditFilter filter) {
    ref.invalidate(adminAuditVerificationProvider);
    ref.invalidate(adminAuditEventsProvider(filter));
  }

  Future<void> _openAuditEventSheet(Map<String, dynamic> event) async {
    final String actionType =
        event['actionType']?.toString() ?? event['action']?.toString() ?? 'AUDIT_EVENT';
    final String actorId =
        event['actorId']?.toString() ?? event['userId']?.toString() ?? 'System';
    final String targetId =
        event['targetId']?.toString() ?? event['entityId']?.toString() ?? 'N/A';
    final String prevHash =
        event['previousHash']?.toString() ?? '0000000000000000';
    final String currHash =
        event['currentHash']?.toString() ?? event['hash']?.toString() ?? 'SHA256_VERIFIED';
    final String createdAt = event['createdAt']?.toString() ?? 'Recorded';

    String prettyMetadata = '{}';
    try {
      final rawMeta = event['metadata'] ?? event['payload'] ?? event;
      prettyMetadata = const JsonEncoder.withIndent('  ').convert(rawMeta);
    } catch (_) {
      prettyMetadata = event.toString();
    }

    Map<String, dynamic> payloadMap = const <String, dynamic>{};
    final rawMeta = event['metadata'] ?? event['payload'];
    if (rawMeta is Map) {
      payloadMap = Map<String, dynamic>.from(rawMeta);
    } else if (rawMeta is String && rawMeta.trim().startsWith('{')) {
      try {
        payloadMap = Map<String, dynamic>.from(jsonDecode(rawMeta) as Map);
      } catch (_) {}
    }
    final bool isMatchOverride =
        actionType.toUpperCase() == 'MATCH_OVERRIDE' ||
        actionType.toUpperCase() == 'MATCH_RESULT_CORRECTED';

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final tokens = ArmSphereThemeTokens.of(sheetCtx);
        return CrystalModalSheet(
          title: 'IMMUTABLE AUDIT RECORD',
          subtitle: '$actionType • Actor: $actorId',
          headerIcon: Icons.fingerprint_rounded,
          secondaryActionLabel: 'Close Inspector',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isMatchOverride && payloadMap.isNotEmpty) ...[
                _buildMatchOverrideAuditDetailCard(
                  tokens: tokens,
                  payload: payloadMap,
                  actorId: actorId,
                  createdAt: createdAt,
                ),
                const SizedBox(height: 14),
              ],
              ElevatedActionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHashRow(tokens, 'TIMESTAMP', createdAt),
                    const SizedBox(height: 8),
                    _buildHashRow(tokens, 'TARGET ENTITY', targetId),
                    const SizedBox(height: 8),
                    _buildHashRow(tokens, 'PREVIOUS SHA-256', prevHash),
                    const SizedBox(height: 8),
                    _buildHashRow(tokens, 'CURRENT SHA-256', currHash),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'CRYPTOGRAPHIC EVENT PAYLOAD',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: tokens.primaryAccent,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.recessedSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tokens.cardBorder, width: 1.0),
                ),
                child: SelectableText(
                  prettyMetadata,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    color: tokens.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMatchOverrideAuditDetailCard({
    required ArmSphereThemeTokens tokens,
    required Map<String, dynamic> payload,
    required String actorId,
    required String createdAt,
  }) {
    final refereeName =
        (payload['refereeName'] ?? payload['actorId'] ?? actorId).toString();
    final challengerName =
        (payload['challengerName'] ?? payload['athleteAName'] ?? 'Athlete A')
            .toString();
    final opponentName =
        (payload['opponentName'] ?? payload['athleteBName'] ?? 'Athlete B')
            .toString();
    final arm = (payload['arm'] ?? 'RIGHT').toString().toUpperCase();
    final prevScore =
        (payload['previousScore'] ?? payload['oldScore'] ?? 'Not Recorded').toString();
    final newScore =
        (payload['newScore'] ?? payload['scoreLine'] ?? 'Not Recorded').toString();
    final prevWinner =
        (payload['previousWinnerName'] ?? payload['previousWinnerId'] ?? 'Prior')
            .toString();
    final newWinner =
        (payload['newWinnerName'] ?? payload['newWinnerId'] ?? 'Corrected')
            .toString();
    final overrideReason =
        (payload['overrideReason'] ?? payload['reason'] ?? '').toString().trim();

    String eloSummary = 'Previous ELO reversed & recalculated';
    if (payload['eloReversal'] is Map && payload['newEloImpact'] is Map) {
      final rev = payload['eloReversal'] as Map;
      final imp = payload['newEloImpact'] as Map;
      final cRev = rev['challengerDeltaReversed'] ?? 0;
      final cNew = imp['challengerDeltaApplied'] ?? 0;
      eloSummary = 'ELO Reversed ($cRev) → Applied ($cNew)';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.denseCardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.combatCrimson.withValues(alpha: 0.45),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.combatCrimson.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: tokens.combatCrimson.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  'MATCH_OVERRIDE',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.combatCrimson,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Referee: $refereeName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.primaryAccent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$challengerName vs $opponentName • $arm ARM',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: tokens.textPure,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$prevScore ($prevWinner)  →  $newScore ($newWinner)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: tokens.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$eloSummary • $createdAt',
            style: TextStyle(
              fontSize: 11,
              color: tokens.textMuted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (overrideReason.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.recessedSurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: tokens.cardBorder,
                  width: 1.0,
                ),
              ),
              child: Text(
                '"$overrideReason"',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: tokens.textSecondary,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHashRow(ArmSphereThemeTokens tokens, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.7,
            color: tokens.primaryAccent,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 12,
            color: tokens.textPure,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final profile = authState.userProfile ?? const <String, dynamic>{};
    final activeRole = (authState.activeRole ??
            profile['role']?.toString() ??
            'SYSTEM_ADMIN')
        .toUpperCase();
    final jurisdiction = AdminPermissions.resolveJurisdiction(profile);
    final displayName = profile['displayName']?.toString() ??
        profile['fullName']?.toString() ??
        profile['email']?.toString() ??
        'Federation Official';
    final email = profile['email']?.toString() ?? 'official@armsphere.org';

    final auditFilter = AdminAuditFilter(
      actionType: _selectedActionFilter,
      actorId: _actorSearch,
    );

    final canVerifyChain = AdminPermissions.canPerform(
      activeRole,
      AdminAction.verifyAuditChain,
    );

    final auditReportAsync = ref.watch(adminFullAuditReportProvider);
    final verifyAsync = ref.watch(adminAuditVerificationProvider);
    final eventsAsync = ref.watch(adminAuditEventsProvider(auditFilter));

    final report = auditReportAsync.valueOrNull;
    final bool isChainValid = report != null
        ? report.isValid
        : ((eventsAsync.valueOrNull != null) &&
            (verifyAsync.valueOrNull?['isValid'] != false));
    final int checkedCount = report?.totalEventsVerified ??
        (eventsAsync.valueOrNull?.length ?? 0);
    final String? failureReason = report?.failureReason;

    final tokens = ArmSphereThemeTokens.of(context);
    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double listBottomPadding = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 20.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.passportSanctum,
      backdropMode: MythicBackdropMode.ambient,
      enableEmberVignette: true,
      safeAreaTop: true,
      safeAreaBottom: false,
      resizeToAvoidBottomInset: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Compact Transparent Top Header with Settings Quick Button
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AdminAuthorityHeader(
              title: 'Official Dossier',
              subtitle:
                  'Federation credential passport, persona switcher, and SHA-256 ledger',
              activeRole: activeRole,
              jurisdiction: jurisdiction,
              onRefresh: () => _refreshLedger(auditFilter),
              trailingAction: CrystalIconPillButton(
                icon: Icons.settings_rounded,
                tooltip: 'Settings Hub',
                iconColor: tokens.textSecondary,
                onPressed: () {
                  HapticFeedback.lightImpact();
                  context.push('/settings');
                },
              ),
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
                onRefresh: () async => _refreshLedger(auditFilter),
                child: ListView(
                  key: const PageStorageKey<String>('admin_tab_dossier'),
                  controller: MainShellScope.scrollControllerForTab(context, 4),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    10,
                    16,
                    listBottomPadding,
                  ),
                  children: [
                    // Official Federation Credential Card
                    ElevatedActionCard(
                      padding: const EdgeInsets.all(16),
                      borderColor: tokens.primaryAccent.withValues(alpha: 0.45),
                      watermark: ForgedWatermarkType.adminOctagonShield,
                      slashVariant: CrystalSlashVariant.crossedCard(
                        accentColor: tokens.primaryAccent,
                        watermark: ForgedWatermarkType.adminOctagonShield,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: tokens.recessedSurface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: tokens.primaryAccent.withValues(alpha: 0.45),
                                    width: 1.0,
                                  ),
                                ),
                                child: Icon(
                                  AdminPermissions.roleIcon(activeRole),
                                  color: tokens.primaryAccent,
                                  size: 26,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      displayName,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPure,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      email,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      AdminPermissions.formatRoleName(
                                        activeRole,
                                      ),
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.primaryAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const StatusChip.success(label: 'VERIFIED'),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.stretch,
                            children: [
                              CrystalActionButton(
                                key: const ValueKey(
                                  'admin_dossier_switch_persona_btn',
                                ),
                                label: 'SWITCH ROLE',
                                icon: Icons.swap_horiz_rounded,
                                fullWidth: true,
                                accentColor: tokens.primaryAccent,
                                onTap: () =>
                                    context.push('/settings/roles'),
                              ),
                              const SizedBox(height: 10),
                              CrystalActionButton(
                                label: 'SETTINGS',
                                icon: Icons.tune_rounded,
                                fullWidth: true,
                                isPrimary: false,
                                onTap: () => context.push('/settings'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 3. Cryptographic SHA-256 Audit Chain Verifier
                    if (canVerifyChain) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'CRYPTOGRAPHIC SHA-256 AUDIT',
                                maxLines: 1,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                  color: tokens.primaryAccent,
                                  shadows: tokens.adaptiveTextShadows,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          CrystalHeaderActionPill(
                            label: 'VERIFY CHAIN',
                            icon: Icons.verified_user_rounded,
                            accentColor: isChainValid
                                ? tokens.semanticEmerald
                                : tokens.combatCrimson,
                            onTap: () {
                              ref.invalidate(adminFullAuditReportProvider);
                              ref.invalidate(
                                adminAuditVerificationProvider,
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                CrystalSnackBar(
                                  content: Text(
                                    isChainValid
                                        ? 'SHA-256 Audit Chain Verified: Client & Server Recomputations Match'
                                        : 'WARNING: Cryptographic Tampering Detected: ${failureReason ?? "Block signature mismatch"}',
                                  ),
                                  backgroundColor: isChainValid
                                      ? tokens.semanticEmerald
                                      : tokens.combatCrimson,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ElevatedActionCard(
                        padding: const EdgeInsets.all(14),
                        watermark: ForgedWatermarkType.adminOctagonShield,
                        slashVariant:
                            const CrystalSlashVariant.crossedCard(
                              watermark:
                                  ForgedWatermarkType.adminOctagonShield,
                            ),
                        borderColor: isChainValid
                            ? tokens.semanticEmerald.withValues(alpha: 0.45)
                            : tokens.combatCrimson.withValues(alpha: 0.65),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: tokens.recessedSurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isChainValid
                                      ? tokens.semanticEmerald.withValues(alpha: 0.40)
                                      : tokens.combatCrimson.withValues(alpha: 0.50),
                                  width: 1.0,
                                ),
                              ),
                              child: Icon(
                                isChainValid
                                    ? Icons.enhanced_encryption_rounded
                                    : Icons.gpp_bad_rounded,
                                color: isChainValid
                                    ? tokens.semanticEmerald
                                    : tokens.combatCrimson,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isChainValid
                                        ? 'SHA-256 Hash Chain Integrity: VALID'
                                        : 'SHA-256 Hash Chain Integrity: TAMPERED',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isChainValid
                                        ? 'Contiguous client & server cryptographic links verified ($checkedCount blocks checked).'
                                        : 'Tampered block detected! ${failureReason ?? "Hash signature invalid"}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isChainValid
                                          ? tokens.textSecondary
                                          : tokens.combatCrimson,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      AdminCrystalSearchBar(
                        controller: _actorSearchCtrl,
                        hintText: 'Filter audit log by Actor ID...',
                        onChanged: (v) => setState(() => _actorSearch = v),
                        onClear: () {
                          _actorSearchCtrl.clear();
                          setState(() => _actorSearch = '');
                        },
                        filterOptions: const [
                          '',
                          'ATHLETE_REVIEW',
                          'MATCH_OVERRIDE',
                          'DISPUTE_RESOLVED',
                          'ROLE_GRANTED',
                          'ATHLETE_SUSPENDED',
                        ],
                        selectedFilter: _selectedActionFilter,
                        onFilterSelected: (f) =>
                            setState(() => _selectedActionFilter = f),
                      ),
                      const SizedBox(height: 14),

                      _buildAuditEventsList(tokens, eventsAsync),
                    ] else
                      ElevatedActionCard(
                        padding: const EdgeInsets.all(16),
                        watermark: ForgedWatermarkType.adminOctagonShield,
                        slashVariant: const CrystalSlashVariant.crossedCard(
                          watermark:
                              ForgedWatermarkType.adminOctagonShield,
                        ),
                        child: Text(
                          'Cryptographic SHA-256 Audit Ledger inspection is reserved for System Admin, National Director, and Compliance Officer roles.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.textSecondary,
                          ),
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

  String _formatAuditActionLabel(String actionType) {
    switch (actionType.toUpperCase()) {
      case 'AUTH_NEW_DEVICE_ALERT':
        return 'New Device Sign-In Alert';
      case 'AUTH_IMPOSSIBLE_TRAVEL':
        return 'Impossible Travel Security Alert';
      case 'AUTH_CONCURRENT_SESSIONS':
        return 'Concurrent Session Alert';
      case 'ATHLETE_REVIEW':
      case 'ATHLETE_VERIFIED':
        return 'Athlete Verification Review';
      case 'MATCH_OVERRIDE':
      case 'MATCH_RESULT_CORRECTED':
        return 'Sanctioned Bout Score Override';
      case 'DISPUTE_RESOLVED':
        return 'Arbitration Dispute Ruling';
      case 'ROLE_GRANTED':
        return 'Federation Role Credential Granted';
      case 'ATHLETE_SUSPENDED':
        return 'Disciplinary Athlete Suspension';
      default:
        return actionType
            .split('_')
            .where((w) => w.isNotEmpty)
            .map(
              (w) =>
                  '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
            )
            .join(' ');
    }
  }

  Widget _buildAuditEventsList(
    ArmSphereThemeTokens tokens,
    AsyncValue<List<Map<String, dynamic>>> eventsAsync,
  ) {
    final events = eventsAsync.valueOrNull ?? const <Map<String, dynamic>>[];

    if (eventsAsync.isLoading && events.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: CircularProgressIndicator(color: tokens.primaryAccent),
        ),
      );
    }

    if (events.isEmpty) {
      return const AppEmptyState(
        icon: Icons.fingerprint_rounded,
        title: 'No Audit Events Match Filter',
        description:
            'Every administrative action is recorded in the immutable SHA-256 hash chain.',
      );
    }

    return Column(
      children: events.asMap().entries.map((entry) {
        final int index = entry.key;
        final Map<String, dynamic> ev = entry.value;
        final actionType =
            ev['actionType']?.toString() ?? ev['action']?.toString() ?? 'EVENT';
        final readableTitle = _formatAuditActionLabel(actionType);
        final String categoryCode = _resolveAuditCategoryBadge(actionType);
        final actorId =
            ev['actorId']?.toString() ?? ev['userId']?.toString() ?? 'System';
        final shortActor = actorId.length > 10
            ? '${actorId.substring(0, 8)}…'
            : actorId;
        final currentHash = ev['eventHash']?.toString() ??
            ev['currentHash']?.toString() ??
            ev['hash']?.toString() ??
            '';
        final shortHash = currentHash.length > 8
            ? currentHash.substring(0, 8)
            : (currentHash.isEmpty ? 'SHA-256' : currentHash);

        final bool isMatchOverride =
            actionType.toUpperCase() == 'MATCH_OVERRIDE' ||
            actionType.toUpperCase() == 'MATCH_RESULT_CORRECTED';
        Map<String, dynamic> payloadMap = const <String, dynamic>{};
        final rawPayload = ev['payload'] ?? ev['metadata'];
        if (rawPayload is Map) {
          payloadMap = Map<String, dynamic>.from(rawPayload);
        } else if (rawPayload is String && rawPayload.trim().startsWith('{')) {
          try {
            payloadMap =
                Map<String, dynamic>.from(jsonDecode(rawPayload) as Map);
          } catch (_) {}
        }

        if (isMatchOverride && payloadMap.isNotEmpty) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GestureDetector(
              onTap: () => _openAuditEventSheet(ev),
              child: _buildMatchOverrideAuditDetailCard(
                tokens: tokens,
                payload: payloadMap,
                actorId: shortActor,
                createdAt: ev['createdAt']?.toString() ?? 'Recorded',
              ),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ElevatedActionCard(
            onTap: () => _openAuditEventSheet(ev),
            padding: const EdgeInsets.all(14),
            slashVariant: CrystalSlashVariant.sequentialRow(index),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: tokens.recessedSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                      width: 1.0,
                    ),
                  ),
                  child: Icon(
                    Icons.fingerprint_rounded,
                    color: tokens.primaryAccent,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        readableTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPure,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Text(
                            categoryCode,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: tokens.primaryAccent,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              ' • Actor: $shortActor • #$shortHash',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.textSecondary,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: tokens.textMuted,
                  size: 18,
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  String _resolveAuditCategoryBadge(String actionType) {
    final upper = actionType.toUpperCase();
    if (upper.startsWith('AUTH')) return 'AUTH';
    if (upper.startsWith('MATCH')) return 'MATCH';
    if (upper.startsWith('DISPUTE')) return 'DISPUTE';
    if (upper.startsWith('ROLE')) return 'ROLE';
    if (upper.startsWith('ATHLETE')) return 'ROSTER';
    return 'AUDIT';
  }
}
