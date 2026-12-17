// lib/features/admin/screens/admin_governance_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/security/high_stakes_action_guard.dart';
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
import '../../verification/providers/verification_provider.dart';
import '../widgets/admin_crystal_widgets.dart';
import '../widgets/admin_identity_review_queue.dart';

/// Tab 4 (`Governance` — `/community/feed` in Admin Mode):
/// Arbitration Rulings, Community Video Moderation, Partner Gym Certification,
/// and Member Support Helpdesk with 4 segments:
/// 0. `Disputes` (Arbitration Rulings: Uphold/Overturn + Official Docket Closure)
/// 1. `Moderation` (Community Video Submissions: Approve & Publish / Reject & Remove)
/// 2. `Partner Gyms` (Official Training Venue Verification with Provincial Jurisdiction Lock)
/// 3. `Helpdesk` (Member Support Ticket Queue, Agent Assignment, Internal Notes & Resolution)
class AdminGovernanceScreen extends ConsumerStatefulWidget {
  const AdminGovernanceScreen({super.key});

  @override
  ConsumerState<AdminGovernanceScreen> createState() =>
      _AdminGovernanceScreenState();
}

class _AdminGovernanceScreenState extends ConsumerState<AdminGovernanceScreen> {
  final TextEditingController _disputeSearchCtrl = TextEditingController();
  final TextEditingController _venueSearchCtrl = TextEditingController();

  String _disputeSearch = '';
  String _disputeStatusFilter = '';
  String _venueSearch = '';
  String _venueVerifyFilter = ''; // '' | 'PENDING' | 'VERIFIED'
  String _supportStatusFilter = 'ALL';
  String _supportCategoryFilter = 'ALL';
  bool _myTicketsOnly = false;

  @override
  void dispose() {
    _disputeSearchCtrl.dispose();
    _venueSearchCtrl.dispose();
    super.dispose();
  }

  void _refreshSegment(int segment, AdminSupportFilter supportFilter) {
    if (segment == 0) {
      ref.invalidate(adminDisputesProvider);
    } else if (segment == 1) {
      ref.invalidate(adminPendingCommunityLinksProvider);
    } else if (segment == 2) {
      ref.invalidate(adminVenuesProvider);
    } else if (segment == 3) {
      ref.invalidate(adminSupportTicketsProvider(supportFilter));
    } else {
      ref.invalidate(adminIdentityQueueProvider);
    }
  }

  // ===========================================================================
  // DISPUTE ARBITRATION RULING BOTTOM SHEET
  // ===========================================================================
  Future<void> _openDisputeRulingSheet({
    required Map<String, dynamic> dispute,
    required bool canResolve,
  }) async {
    final String disputeId = dispute['id']?.toString() ?? '';
    final String matchId = dispute['matchId']?.toString() ?? 'Bout Docket';
    final String reason =
        dispute['reason']?.toString() ?? 'Official foul / call protest';
    final String status =
        (dispute['status'] ?? 'OPEN').toString().toUpperCase();
    final String evidenceUrl = dispute['evidenceUrl']?.toString() ?? '';

    final notesCtrl = TextEditingController(
      text: dispute['resolutionNotes']?.toString() ?? '',
    );
    String selectedRuling = 'RESOLVED_UPHELD';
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
            return CrystalModalSheet(
              title: 'DISPUTE ARBITRATION RULING',
              subtitle: 'Case #$disputeId • Match: $matchId • $status',
              headerIcon: Icons.gavel_rounded,
              primaryActionLabel: canResolve
                  ? (selectedRuling == 'RESOLVED_UPHELD'
                      ? 'Uphold Referee Call'
                      : 'Overturn Result & Recalc ELO')
                  : null,
              primaryActionIcon: Icons.verified_rounded,
              isPrimaryLoading: isSubmitting,
              secondaryActionLabel: 'Close',
              onPrimaryAction: !canResolve
                  ? null
                  : () async {
                      if (notesCtrl.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          CrystalSnackBar(
                            content: const Text(
                              'Arbitration resolution notes are mandatory.',
                            ),
                            backgroundColor: tokens.combatCrimson,
                          ),
                        );
                        return;
                      }
                      final confirmation = await ref
                          .read(highStakesActionGuardProvider)
                          .confirm(
                            context: ctx,
                            action: HighStakesActionType.officialDisputeResolution,
                            summary:
                                'Issue official dispute ruling ($selectedRuling) for Case #$disputeId',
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
                        await ref
                            .read(adminRepositoryProvider)
                            .resolveDispute(
                              disputeId: disputeId,
                              status: selectedRuling,
                              resolutionNotes: notesCtrl.text.trim(),
                            );
                        ref.invalidate(adminDisputesProvider);
                        ref.invalidate(adminDashboardStatsProvider);
                        await AdminCrossAppSync.syncDisputeMutations(ref);
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            CrystalSnackBar(
                              content: Text(
                                'Dispute resolved: $selectedRuling',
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
                              content: Text('Ruling failed: $e'),
                              backgroundColor: tokens.combatCrimson,
                            ),
                          );
                        }
                      }
                    },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (dispute['matchOverridden'] == true ||
                      (dispute['matchStatus'] ?? '')
                              .toString()
                              .toUpperCase() ==
                          'OVERRIDDEN') ...[
                    _buildDisputeOverrideNoticeBox(tokens, dispute),
                    const SizedBox(height: 14),
                  ],
                  ElevatedActionCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PROTEST STATEMENT & EVIDENCE',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: tokens.primaryAccent,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          reason,
                          style: TextStyle(
                            fontSize: 13,
                            color: tokens.textPure,
                            height: 1.4,
                          ),
                        ),
                        if (evidenceUrl.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          CrystalHeaderActionPill(
                            label: 'OPEN VIDEO EVIDENCE',
                            icon: Icons.play_circle_fill_rounded,
                            accentColor: tokens.combatSteelBlue,
                            onTap: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                CrystalSnackBar(
                                  content: Text(
                                    'Evidence URL: $evidenceUrl',
                                  ),
                                  backgroundColor: tokens.combatSteelBlue,
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (canResolve) ...[
                    Row(
                      children: [
                        Expanded(
                          child: CrystalActionButton(
                            label: 'UPHOLD CALL',
                            icon: Icons.gavel_rounded,
                            isPrimary: selectedRuling == 'RESOLVED_UPHELD',
                            accentColor: tokens.semanticEmerald,
                            onTap: () => setSheetState(
                              () => selectedRuling = 'RESOLVED_UPHELD',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: CrystalActionButton(
                            label: 'OVERTURN',
                            icon: Icons.swap_calls_rounded,
                            isPrimary: selectedRuling == 'RESOLVED_OVERTURNED',
                            accentColor: tokens.combatCrimson,
                            onTap: () => setSheetState(
                              () => selectedRuling = 'RESOLVED_OVERTURNED',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 3,
                      style: TextStyle(
                        color: tokens.textPure,
                        fontSize: 13.5,
                      ),
                      decoration: CrystalModalSheet.inputDecoration(
                        labelText: 'Official Arbitration Ruling Notes',
                        hintText:
                            'Document frame-by-frame evidence and competition rule citation...',
                        tokens: tokens,
                      ),
                    ),
                    if (status.startsWith('RESOLVED')) ...[
                      const SizedBox(height: 14),
                      CrystalActionButton(
                        label: 'CLOSE & ARCHIVE DISPUTE DOCKET',
                        icon: Icons.lock_outline_rounded,
                        fullWidth: true,
                        accentColor: tokens.combatSteelBlue,
                        isLoading: isSubmitting,
                        onTap: () async {
                          setSheetState(() => isSubmitting = true);
                          try {
                            await ref
                                .read(adminRepositoryProvider)
                                .closeDispute(disputeId);
                            ref.invalidate(adminDisputesProvider);
                            await AdminCrossAppSync.syncDisputeMutations(ref);
                            if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                CrystalSnackBar(
                                  content: const Text(
                                    'Dispute docket closed and archived.',
                                  ),
                                  backgroundColor: tokens.semanticEmerald,
                                ),
                              );
                            }
                          } catch (e) {
                            setSheetState(() => isSubmitting = false);
                          }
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
  }

  // ===========================================================================
  // SUPPORT HELPDESK TICKET CONVERSATION & RESOLUTION SHEET
  // ===========================================================================
  Future<void> _openSupportTicketSheet({
    required Map<String, dynamic> ticketSummary,
    required String? currentUserId,
    required AdminSupportFilter currentFilter,
  }) async {
    final String ticketId = ticketSummary['id']?.toString() ?? '';
    final String subject =
        ticketSummary['subject']?.toString() ?? 'Member Support Request';
    final replyCtrl = TextEditingController();
    final resolutionCtrl = TextEditingController();
    bool isInternalNote = false;
    bool isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Consumer(
          builder: (ctx, sheetRef, _) {
            final detailAsync =
                sheetRef.watch(adminSupportTicketDetailProvider(ticketId));
            final detail = detailAsync.valueOrNull ?? ticketSummary;
            final String status =
                (detail['status'] ?? 'OPEN').toString().toUpperCase();
            final String? assignedId = detail['assignedAgentId']?.toString();
            final messages = (detail['messages'] is List)
                ? (detail['messages'] as List)
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList()
                : const <Map<String, dynamic>>[];

            return StatefulBuilder(
              builder: (sCtx, setSheetState) {
                final tokens = ArmSphereThemeTokens.of(sCtx);
                Future<void> performTicketAction(
                  Future<void> Function() action,
                  String toastMsg,
                ) async {
                  setSheetState(() => isSubmitting = true);
                  try {
                    await action();
                    ref.invalidate(adminSupportTicketDetailProvider(ticketId));
                    ref.invalidate(adminSupportTicketsProvider(currentFilter));
                    await AdminCrossAppSync.syncSupportMutations(ref);
                    setSheetState(() => isSubmitting = false);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        CrystalSnackBar(
                          content: Text(toastMsg),
                          backgroundColor: tokens.semanticEmerald,
                        ),
                      );
                    }
                  } catch (e) {
                    setSheetState(() => isSubmitting = false);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        CrystalSnackBar(
                          content: Text('Ticket update failed: $e'),
                          backgroundColor: tokens.combatCrimson,
                        ),
                      );
                    }
                  }
                }

                return CrystalModalSheet(
                  title: 'SUPPORT TICKET CONSOLE',
                  subtitle: '$subject • Status: $status',
                  headerIcon: Icons.support_agent_rounded,
                  primaryActionLabel: isInternalNote
                      ? 'Save Internal Staff Note'
                      : 'Send Official Reply',
                  primaryActionIcon: isInternalNote
                      ? Icons.lock_rounded
                      : Icons.send_rounded,
                  isPrimaryLoading: isSubmitting,
                  secondaryActionLabel: 'Close',
                  onPrimaryAction: () async {
                    if (replyCtrl.text.trim().isEmpty) return;
                    final text = replyCtrl.text.trim();
                    replyCtrl.clear();
                    await performTicketAction(
                      () => ref
                          .read(adminRepositoryProvider)
                          .addSupportTicketMessage(
                            ticketId: ticketId,
                            message: text,
                            isInternal: isInternalNote,
                          ),
                      isInternalNote
                          ? 'Internal staff note recorded'
                          : 'Reply sent to member',
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Quick Assignment & Lifecycle Controls
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (currentUserId != null &&
                              assignedId != currentUserId)
                            CrystalHeaderActionPill(
                              label: 'ASSIGN TO ME',
                              icon: Icons.person_add_alt_1_rounded,
                              accentColor: tokens.primaryAccent,
                              onTap: () => performTicketAction(
                                () => ref
                                    .read(adminRepositoryProvider)
                                    .assignSupportTicket(
                                      ticketId: ticketId,
                                      agentId: currentUserId,
                                    ),
                                'Assigned ticket to you',
                              ),
                            ),
                          if (assignedId != null && assignedId.isNotEmpty)
                            CrystalHeaderActionPill(
                              label: 'UNASSIGN',
                              icon: Icons.person_remove_rounded,
                              accentColor: tokens.semanticAmber,
                              onTap: () => performTicketAction(
                                () => ref
                                    .read(adminRepositoryProvider)
                                    .assignSupportTicket(
                                      ticketId: ticketId,
                                      agentId: null,
                                    ),
                                'Unassigned ticket',
                              ),
                            ),
                          if (status != 'RESOLVED')
                            CrystalHeaderActionPill(
                              label: 'MARK RESOLVED',
                              icon: Icons.check_circle_rounded,
                              accentColor: tokens.semanticEmerald,
                              onTap: () => performTicketAction(
                                () => ref
                                    .read(adminRepositoryProvider)
                                    .updateSupportTicketStatus(
                                      ticketId: ticketId,
                                      status: 'RESOLVED',
                                      resolutionNotes:
                                          resolutionCtrl.text.trim().isEmpty
                                              ? 'Resolved by Federation Support'
                                              : resolutionCtrl.text.trim(),
                                    ),
                                'Ticket marked RESOLVED',
                              ),
                            ),
                          if (status != 'CLOSED')
                            CrystalHeaderActionPill(
                              label: 'CLOSE TICKET',
                              icon: Icons.archive_rounded,
                              accentColor: tokens.combatCrimson,
                              onTap: () => performTicketAction(
                                () => ref
                                    .read(adminRepositoryProvider)
                                    .updateSupportTicketStatus(
                                      ticketId: ticketId,
                                      status: 'CLOSED',
                                    ),
                                'Ticket closed',
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Thread Messages
                      Text(
                        'CONVERSATION & INTERNAL AUDIT THREAD',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: tokens.primaryAccent,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (messages.isEmpty)
                        ElevatedActionCard(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            detail['description']?.toString() ??
                                'No messages posted yet.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.textSecondary,
                            ),
                          ),
                        )
                      else
                        ...messages.map((m) {
                          final internal = m['isInternal'] == true;
                          final body = m['message']?.toString() ??
                              m['content']?.toString() ??
                              '';
                          final sender = m['senderName']?.toString() ??
                              (internal ? 'Staff Internal Note' : 'Member');
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ElevatedActionCard(
                              padding: const EdgeInsets.all(12),
                              borderColor: internal
                                  ? tokens.primaryAccent.withValues(alpha: 0.5)
                                  : null,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        sender,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: internal
                                              ? tokens.primaryAccent
                                              : tokens.textPure,
                                        ),
                                      ),
                                      if (internal)
                                        const StatusChip.warning(
                                          label: 'INTERNAL NOTE',
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    body,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      const SizedBox(height: 12),

                      // Reply Mode Toggle (Public vs Internal Staff Note)
                      Row(
                        children: [
                          Expanded(
                            child: CrystalActionButton(
                              label: 'PUBLIC REPLY',
                              icon: Icons.reply_rounded,
                              isPrimary: !isInternalNote,
                              accentColor: tokens.combatSteelBlue,
                              onTap: () =>
                                  setSheetState(() => isInternalNote = false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: CrystalActionButton(
                              label: 'INTERNAL STAFF NOTE',
                              icon: Icons.lock_rounded,
                              isPrimary: isInternalNote,
                              accentColor: tokens.primaryAccent,
                              onTap: () =>
                                  setSheetState(() => isInternalNote = true),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: replyCtrl,
                        maxLines: 3,
                        style: TextStyle(
                          color: tokens.textPure,
                          fontSize: 13.5,
                        ),
                        decoration: CrystalModalSheet.inputDecoration(
                          labelText: isInternalNote
                              ? 'Internal Staff Note (Hidden from Member)'
                              : 'Official Support Response',
                          hintText: 'Write message...',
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

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final activeRole = (authState.activeRole ??
            authState.userProfile?['role']?.toString() ??
            'SYSTEM_ADMIN')
        .toUpperCase();
    final jurisdiction =
        AdminPermissions.resolveJurisdiction(authState.userProfile);
    final currentUserId = authState.userProfile?['id']?.toString();

    final selectedSegment = ref.watch(adminGovernanceSegmentProvider);

    final supportFilter = AdminSupportFilter(
      status: _supportStatusFilter,
      category: _supportCategoryFilter,
      myTicketsOnly: _myTicketsOnly,
      currentUserId: currentUserId,
    );

    final disputesAsync = ref.watch(adminDisputesProvider);
    final pendingLinksAsync = ref.watch(adminPendingCommunityLinksProvider);
    final venuesAsync = ref.watch(adminVenuesProvider);
    final ticketsAsync = ref.watch(adminSupportTicketsProvider(supportFilter));
    final pendingIdentityAsync = ref.watch(
      adminIdentityQueueProvider(const AdminIdentityQueueFilter(status: 'PENDING_REVIEW')),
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AdminAuthorityHeader(
              title: 'Governance',
              subtitle:
                  'Arbitration dockets, video moderation, partner gyms, and member helpdesk',
              activeRole: activeRole,
              jurisdiction: jurisdiction,
              onRefresh: () =>
                  _refreshSegment(selectedSegment, supportFilter),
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
                    _refreshSegment(selectedSegment, supportFilter),
                child: ListView(
                  key: const PageStorageKey<String>('admin_tab_governance'),
                  controller: MainShellScope.scrollControllerForTab(context, 3),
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
                          .read(adminGovernanceSegmentProvider.notifier)
                          .state = idx,
                      segments: [
                        AdminSegmentItem(
                          label: 'Disputes',
                          icon: Icons.gavel_rounded,
                          count: disputesAsync.valueOrNull?.length,
                        ),
                        AdminSegmentItem(
                          label: 'Moderation',
                          icon: Icons.ondemand_video_rounded,
                          count: pendingLinksAsync.valueOrNull?.length,
                        ),
                        AdminSegmentItem(
                          label: 'Gyms',
                          icon: Icons.fitness_center_rounded,
                          count: venuesAsync.valueOrNull?.length,
                        ),
                        AdminSegmentItem(
                          label: 'Helpdesk',
                          icon: Icons.support_agent_rounded,
                          count: ticketsAsync.valueOrNull?.length,
                        ),
                        AdminSegmentItem(
                          label: 'Identity',
                          icon: Icons.verified_user_rounded,
                          count: pendingIdentityAsync.valueOrNull?.length,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    if (selectedSegment == 0)
                      _buildDisputesSegment(
                        tokens: tokens,
                        disputesAsync: disputesAsync,
                        activeRole: activeRole,
                      )
                    else if (selectedSegment == 1)
                      _buildModerationSegment(
                        tokens: tokens,
                        pendingLinksAsync: pendingLinksAsync,
                        activeRole: activeRole,
                      )
                    else if (selectedSegment == 2)
                      _buildPartnerGymsSegment(
                        tokens: tokens,
                        venuesAsync: venuesAsync,
                        activeRole: activeRole,
                        jurisdiction: jurisdiction,
                      )
                    else if (selectedSegment == 3)
                      _buildHelpdeskSegment(
                        tokens: tokens,
                        ticketsAsync: ticketsAsync,
                        currentUserId: currentUserId,
                        supportFilter: supportFilter,
                      )
                    else
                      const AdminIdentityReviewQueue(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDisputesSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> disputesAsync,
    required String activeRole,
  }) {
    final allDisputes =
        disputesAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final filtered = allDisputes.where((d) {
      final reason = (d['reason'] ?? '').toString().toLowerCase();
      final status = (d['status'] ?? 'OPEN').toString().toUpperCase();
      final matchesSearch =
          _disputeSearch.isEmpty || reason.contains(_disputeSearch.toLowerCase());
      final matchesStatus =
          _disputeStatusFilter.isEmpty || status == _disputeStatusFilter;
      return matchesSearch && matchesStatus;
    }).toList();

    final canResolve = AdminPermissions.canPerform(
      activeRole,
      AdminAction.resolveDispute,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminCrystalSearchBar(
          controller: _disputeSearchCtrl,
          hintText: 'Search arbitration dockets by protest reason...',
          onChanged: (v) => setState(() => _disputeSearch = v),
          onClear: () {
            _disputeSearchCtrl.clear();
            setState(() => _disputeSearch = '');
          },
          filterOptions: const [
            '',
            'OPEN',
            'UNDER_REVIEW',
            'RESOLVED_UPHELD',
            'RESOLVED_OVERTURNED',
            'CLOSED',
          ],
          selectedFilter: _disputeStatusFilter,
          onFilterSelected: (f) => setState(() => _disputeStatusFilter = f),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          const AppEmptyState(
            icon: Icons.gavel_rounded,
            title: 'No Match Disputes in Docket',
            description:
                'Official bout protests and video challenges appear here for arbitration rulings.',
          )
        else
          ...filtered.map((dispute) {
            final id = dispute['id']?.toString() ?? '';
            final reason =
                dispute['reason']?.toString() ?? 'Bout protest submitted';
            final status =
                (dispute['status'] ?? 'OPEN').toString().toUpperCase();
            final bool isMatchOverridden =
                dispute['matchOverridden'] == true ||
                (dispute['matchStatus'] ?? '').toString().toUpperCase() ==
                    'OVERRIDDEN';

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ElevatedActionCard(
                onTap: () => _openDisputeRulingSheet(
                  dispute: dispute,
                  canResolve: canResolve,
                ),
                padding: const EdgeInsets.all(14),
                borderColor: isMatchOverridden
                    ? tokens.combatCrimson.withValues(alpha: 0.45)
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'CASE #${id.length > 8 ? id.substring(0, 8) : id}',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: tokens.primaryAccent,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isMatchOverridden) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.combatCrimson
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: tokens.combatCrimson
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  'MATCH OVERRIDDEN BY REFEREE',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.combatCrimson,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            status == 'OPEN'
                                ? const StatusChip.warning(label: 'OPEN')
                                : StatusChip.info(label: status),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      reason,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.textPure,
                      ),
                    ),
                    if (isMatchOverridden) ...[
                      const SizedBox(height: 10),
                      _buildDisputeOverrideNoticeBox(tokens, dispute),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildDisputeOverrideNoticeBox(
    ArmSphereThemeTokens tokens,
    Map<String, dynamic> dispute,
  ) {
    final prevScore =
        (dispute['previousScore'] ?? 'Original').toString();
    final newScore =
        (dispute['newScore'] ?? 'Corrected').toString();
    final refName =
        (dispute['overriddenByRefereeName'] ?? 'Assigned Referee').toString();
    final overrideReason =
        (dispute['overrideReason'] ?? '').toString().trim();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.denseCardSurface,
        borderRadius: BorderRadius.circular(12),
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
              Icon(
                Icons.gavel_rounded,
                size: 15,
                color: tokens.combatCrimson,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Referee Override: $prevScore → $newScore • Ref: $refName',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPure,
                  ),
                ),
              ),
            ],
          ),
          if (overrideReason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: tokens.recessedSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: tokens.cardBorder,
                  width: 1.0,
                ),
              ),
              child: Text(
                '"$overrideReason"',
                style: TextStyle(
                  fontSize: 11.5,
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

  Widget _buildModerationSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> pendingLinksAsync,
    required String activeRole,
  }) {
    final links =
        pendingLinksAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final canModerate = AdminPermissions.canPerform(
      activeRole,
      AdminAction.moderateCommunity,
    );

    if (links.isEmpty) {
      return const AppEmptyState(
        icon: Icons.verified_rounded,
        title: 'Community Video Queue Clear',
        description:
            'All athlete external video clips (YouTube, Instagram, TikTok) have been reviewed.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...links.map((post) {
          final postId = post['id']?.toString() ?? '';
          final author = post['authorName']?.toString() ??
              (post['author'] is Map
                  ? post['author']['displayName']?.toString()
                  : null) ??
              'Community Athlete';
          final caption = post['content']?.toString() ??
              post['caption']?.toString() ??
              'Submitted training / match clip';
          final videoUrl = post['externalVideoUrl']?.toString() ??
              post['videoUrl']?.toString() ??
              '';
          final platform =
              (post['videoPlatform'] ?? 'VIDEO').toString().toUpperCase();

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ElevatedActionCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        author,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPure,
                        ),
                      ),
                      StatusChip.info(label: platform),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    caption,
                    style: TextStyle(
                      fontSize: 13,
                      color: tokens.textSecondary,
                    ),
                  ),
                  if (videoUrl.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      videoUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.combatSteelBlue,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (videoUrl.isNotEmpty)
                        CrystalHeaderActionPill(
                          label: 'OPEN SOURCE CLIP',
                          icon: Icons.open_in_new_rounded,
                          accentColor: tokens.combatSteelBlue,
                          onTap: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              CrystalSnackBar(
                                content: Text(
                                  'Source clip URL: $videoUrl',
                                ),
                                backgroundColor: tokens.combatSteelBlue,
                              ),
                            );
                          },
                        ),
                      if (canModerate && postId.isNotEmpty) ...[
                        CrystalHeaderActionPill(
                          label: 'APPROVE & PUBLISH',
                          icon: Icons.check_circle_rounded,
                          accentColor: tokens.semanticEmerald,
                          onTap: () async {
                            await ref
                                .read(adminRepositoryProvider)
                                .moderateCommunityLink(
                                  postId: postId,
                                  decision: 'APPROVED',
                                );
                            ref.invalidate(adminPendingCommunityLinksProvider);
                            await AdminCrossAppSync.syncCommunityMutations(ref);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                CrystalSnackBar(
                                  content: const Text(
                                    'Video clip approved and published to Community Feed.',
                                  ),
                                  backgroundColor: tokens.semanticEmerald,
                                ),
                              );
                            }
                          },
                        ),
                        CrystalHeaderActionPill(
                          label: 'REJECT',
                          icon: Icons.cancel_rounded,
                          accentColor: tokens.combatCrimson,
                          onTap: () async {
                            await ref
                                .read(adminRepositoryProvider)
                                .moderateCommunityLink(
                                  postId: postId,
                                  decision: 'REJECTED',
                                );
                            ref.invalidate(adminPendingCommunityLinksProvider);
                            await AdminCrossAppSync.syncCommunityMutations(ref);
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPartnerGymsSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> venuesAsync,
    required String activeRole,
    required String? jurisdiction,
  }) {
    final allVenues = venuesAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final filtered = allVenues.where((v) {
      final name = (v['name'] ?? '').toString().toLowerCase();
      final city = (v['city'] ?? v['province'] ?? '').toString().toLowerCase();
      final isVerified = v['isVerified'] == true;
      final matchesSearch = _venueSearch.isEmpty ||
          name.contains(_venueSearch.toLowerCase()) ||
          city.contains(_venueSearch.toLowerCase());
      final matchesFilter = _venueVerifyFilter.isEmpty ||
          (_venueVerifyFilter == 'VERIFIED' && isVerified) ||
          (_venueVerifyFilter == 'PENDING' && !isVerified);
      return matchesSearch && matchesFilter;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminCrystalSearchBar(
          controller: _venueSearchCtrl,
          hintText: 'Search arm-wrestling gyms...',
          onChanged: (v) => setState(() => _venueSearch = v),
          onClear: () {
            _venueSearchCtrl.clear();
            setState(() => _venueSearch = '');
          },
          filterOptions: const ['', 'PENDING', 'VERIFIED'],
          selectedFilter: _venueVerifyFilter,
          onFilterSelected: (f) => setState(() => _venueVerifyFilter = f),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          const AppEmptyState(
            icon: Icons.fitness_center_rounded,
            title: 'No Partner Gyms Match Filter',
            description:
                'Submitted training gyms and clubs appear here for official federation verification.',
          )
        else
          ...filtered.map((venue) {
            final venueId = venue['id']?.toString() ?? '';
            final name = venue['name']?.toString() ?? 'Partner Gym';
            final city = venue['city']?.toString() ?? '';
            final province = venue['province']?.toString() ?? '';
            final tablesCount =
                venue['tableCount'] ?? venue['tablesCount'] ?? 1;
            final isVerified = venue['isVerified'] == true;

            final canVerify = AdminPermissions.canPerform(
              activeRole,
              AdminAction.verifyVenue,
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
                            name,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                        isVerified
                            ? const StatusChip.success(label: 'OFFICIAL GYM')
                            : const StatusChip.warning(label: 'UNVERIFIED'),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      () {
                        final loc = ArmSphereFormatters.formatCleanAddress([city, province]);
                        final tablesLabel = ArmSphereFormatters.formatProTables(
                          int.tryParse(tablesCount.toString()) ?? 0,
                        );
                        return loc.isNotEmpty ? '$loc • $tablesLabel' : tablesLabel;
                      }(),
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.textSecondary,
                      ),
                    ),
                    if (!isVerified && canVerify && venueId.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      CrystalHeaderActionPill(
                        label: 'APPROVE OFFICIAL PARTNER GYM',
                        icon: Icons.verified_rounded,
                        accentColor: tokens.primaryAccent,
                        onTap: () async {
                          await ref
                              .read(adminRepositoryProvider)
                              .verifyVenue(venueId);
                          ref.invalidate(adminVenuesProvider);
                          await AdminCrossAppSync.syncVenueMutations(ref);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              CrystalSnackBar(
                                content: Text('Verified partner gym "$name"'),
                                backgroundColor: tokens.semanticEmerald,
                              ),
                            );
                          }
                        },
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

  Widget _buildHelpdeskSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> ticketsAsync,
    required String? currentUserId,
    required AdminSupportFilter supportFilter,
  }) {
    final tickets =
        ticketsAsync.valueOrNull ?? const <Map<String, dynamic>>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final st in const [
                'ALL',
                'OPEN',
                'IN_PROGRESS',
                'RESOLVED',
                'CLOSED',
              ]) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: CrystalHeaderActionPill(
                    label: st.replaceAll('_', ' '),
                    accentColor: _supportStatusFilter == st
                        ? tokens.primaryAccent
                        : tokens.textMuted,
                    onTap: () => setState(() => _supportStatusFilter = st),
                  ),
                ),
              ],
              CrystalHeaderActionPill(
                label: _myTicketsOnly ? 'MY ASSIGNED ONLY ✓' : 'MY ASSIGNED',
                icon: Icons.person_pin_rounded,
                accentColor: _myTicketsOnly
                    ? tokens.combatCrimson
                    : tokens.combatSteelBlue,
                onTap: () => setState(() => _myTicketsOnly = !_myTicketsOnly),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (tickets.isEmpty)
          const AppEmptyState(
            icon: Icons.support_agent_rounded,
            title: 'No Support Tickets in Queue',
            description:
                'Member inquiries, account recovery requests, and event support tickets appear here.',
          )
        else
          ...tickets.map((t) {
            final subject =
                t['subject']?.toString() ?? 'Member Support Ticket';
            final category = t['category']?.toString() ?? 'GENERAL';
            final status = (t['status'] ?? 'OPEN').toString().toUpperCase();
            final priority =
                (t['priority'] ?? 'NORMAL').toString().toUpperCase();

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ElevatedActionCard(
                onTap: () => _openSupportTicketSheet(
                  ticketSummary: t,
                  currentUserId: currentUserId,
                  currentFilter: supportFilter,
                ),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '$category • $priority PRIORITY',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tokens.primaryAccent,
                          ),
                        ),
                        status == 'RESOLVED' || status == 'CLOSED'
                            ? StatusChip.success(label: status)
                            : StatusChip.warning(label: status),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subject,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPure,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
